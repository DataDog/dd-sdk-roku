# Feature Flags

The feature flags client gets the flag values for a user from Datadog, and evaluates the flags locally. RUM is optional: without RUM, the flags client works the same way.

To install the SDK, see the [main README](../../README.md).

## Initialize the flags client

Call `datadogroku_initializeFlags` in your `main.brs`, after `datadogroku_initialize` if you use RUM. The client is available as `m.global.datadogFlagsClient`.

```brightscript
    datadogroku_initializeFlags({
        clientToken: "pub00000000000000000000000000000000", ' replace with your client token
        site: "us1", ' replace with the site you're targeting
        env: "prod" ' replace with the environment of your flags
    }, globalNode)
```

The `configuration` object passed to `datadogroku_initializeFlags` supports the following fields:

| Field                    | Type    | Required | Description                                                                                                                                 |
| ------------------------ | ------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| clientToken              | String  | Yes      | The token used to get flags and to upload data to Datadog.                                                                                  |
| site                     | String  | Yes      | The site to use: `"us1"`, `"us3"`, `"us5"`, `"eu1"`, `"ap1"`, `"ap2"`, `"uk1"`, or `"staging"`. Government sites are not supported.        |
| env                      | String  | Yes      | The environment of your flags.                                                                                                              |
| service                  | String  | No       | The name of the service (defaults to the channel's title from the manifest).                                                                |
| version                  | String  | No       | The version of the channel (defaults to the channel's version from the manifest).                                                           |
| initializationTimeout    | Integer | No       | The time in milliseconds that the first `setEvaluationContext` waits before it fails with `initializationTimedOut` (default is 5000).       |
| trackExposures           | Boolean | No       | Send exposure events for experiments (default is `true`).                                                                                   |
| trackEvaluations         | Boolean | No       | Send aggregated evaluation events (default is `true`).                                                                                      |
| rumIntegrationEnabled    | Boolean | No       | Add the evaluated flags to the active RUM view (default is `true`).                                                                         |
| evaluationFlushInterval  | Double  | No       | The time in seconds between two uploads of evaluation events, from 1 to 60 (default is 10).                                                 |
| flagSelection            | Object  | No       | `{ tags: [...], keyPatterns: [...] }`: get only the flags with one of the tags, or with a key that matches a pattern (`*` matches any text). |
| staleAfter               | Double  | No       | The age in seconds after which the client serves the flags with the reason `STALE`.                                                        |
| expireAfter              | Double  | No       | The age in seconds after which the client returns the default values.                                                                       |
| customFlagsEndpoint      | String  | No       | The full URL used to get the flags, for example a proxy.                                                                                    |
| customFlagsHeaders       | Object  | No       | Headers sent only to `customFlagsEndpoint`.                                                                                                 |
| customExposureEndpoint   | String  | No       | The full URL used to upload exposure events.                                                                                                |
| customEvaluationEndpoint | String  | No       | The full URL used to upload evaluation events.                                                                                              |

## Set the evaluation context

Set the user and the attributes that targeting uses. The client then gets the flag values for this context. Attribute values must be strings, numbers, or booleans.

```brightscript
    m.global.datadogFlagsClient@.setEvaluationContext({
        targetingKey: "user-123",
        attributes: { plan: "premium", beta_tester: true }
    })
```

The function returns a request identifier. To know when the flags are ready, observe the `contextResult` field:

```brightscript
    m.global.datadogFlagsClient.observeField("contextResult", "onFlagsContextResult")

sub onFlagsContextResult(event as object)
    result = event.getData() ' { requestId, success, error }
end sub
```

While the client gets the flags for a new context, it continues to serve the previous flags.

## Evaluate flags

Each getter takes the flag key and a default value. On error, the getter returns the default value.

```brightscript
    client = m.global.datadogFlagsClient
    enabled = client@.getBooleanValue("new-player", false)
    title = client@.getStringValue("home-title", "Welcome")
    limit = client@.getIntegerValue("max-items", 10)
    ratio = client@.getDoubleValue("bitrate-ratio", 1.0)
    config = client@.getObjectValue("player-config", {})
```

The `get...Details` functions (`getBooleanDetails`, `getStringDetails`, `getIntegerDetails`, `getDoubleDetails`, `getObjectDetails`) return `{ value, variant, reason, errorCode, errorMessage, flagMetadata }`. The `errorCode` is one of `PROVIDER_NOT_READY`, `FLAG_NOT_FOUND`, `TYPE_MISMATCH`, `PARSE_ERROR`, `INVALID_CONTEXT`, or `GENERAL`.

The client converts between integer and double values only when the conversion is exact.

## Client state

The `state` field of the client is one of `notReady`, `reconciling`, `ready`, `stale`, or `error`. To receive the provider events (`ready`, `stale`, `error`, `reconciling`, `contextChanged`, `configurationChanged`), observe the `providerEvent` field.

The client saves the last flags on the device. At the next start, it serves them with the reason `CACHED` until it gets new flags.
