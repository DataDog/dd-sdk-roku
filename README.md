# Datadog SDK for Roku

> A client-side Roku library to interact with Datadog.

## Getting Started

### Setup with ROPM (recommended)

`ROPM` is a package manager for the Roku platform (based on NPM). If you're not already using `ROPM` in your Roku project, read their [Getting started guide][1]. Once your project is set up to use `ROPM`, you can use the following command to install the Datadog dependency:

```shell
ropm install datadog-roku
```

### Setup manually

If your project does not use `ROPM`, install the library manually by downloading the [Roku SDK][5] zip archive, 
and unzipping it in your project's root folder.

Make sure you have a `roku_modules/datadogroku` subfolder in both the `components` and `source` folders of your project.

### Configure Datadog

To configure the Datadog SDK, copy the following code snippet into the `RunUserInterface()` method of your `main.brs` file. Make sure that you call `datadogroku_initialize` after the `show` method of your screen.

```brightscript
sub RunUserInterface(args as dynamic)

    screen = CreateObject("roSGScreen")
    scene = screen.CreateScene("MyScene")
    screen.show()
    globalNode = screen.getGlobalNode()

    ' Setup Datadog
    datadogroku_initialize({
        clientToken: "pub00000000000000000000000000000000", ' replace with your client token
        applicationId: "00000000-0000-0000-0000-000000000000", ' replace with your RUM application ID
        site: "us1", ' replace with the site you're targeting, see the table below
        env: "prod", ' replace with the environment you're targeting, for example: prod, staging, …
        sessionSampleRate: 100, ' the percentage (integer) of sessions to track
        launchArgs: args
    }, globalNode)

    ' complete your channel setup here
end sub
```

The `configuration` object passed to `datadogroku_initialize` supports the following fields:

| Field                    | Type              | Required | Description                                                                                                                                                                                                                                                            |
| ------------------------ | ----------------- | -------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| clientToken              | String            | Yes      | The token used to upload data to Datadog.                                                                                                                                                                                                                              |
| applicationId            | String            | Yes      | The application ID used in RUM events.                                                                                                                                                                                                                           |
| site                     | String            | Yes      | The site to send data to: `"us1"`, `"us3"`, `"us5"`, `"eu1"`, `"ap1"`, `"ap2"`, `"uk1"`, or `"staging"`.                                                                                                                                                                |
| env                      | String            | Yes      | The name of the environment to report in logs and RUM events.                                                                                                                                                                                                          |
| sessionSampleRate        | Integer           | No       | The percentage of sessions to keep and send to Datadog, as an integer between 0 and 100 (default is 100).                                                                                                                                                             |
| service                  | String            | No       | The name of the service to report in logs and RUM events (defaults to the channel's title from the manifest).                                                                                                                                                        |
| version                  | String            | No       | The version of the channel to report in logs and RUM events (defaults to the channel's version from the manifest).                                                                                                                                                    |
| traceSampleRate          | Double            | No       | The rate of traces to keep when instrumenting network requests, as a number between 0 and 100 (default is 100).                                                                                                                                                       |
| tracingHeaderTypes       | Array             | No       | An array of associative arrays, each with a `host` (string) and a `header` (a single tracing header type, or an array of them: `"b3"`, `"b3multi"`, `"tracecontext"`, or `"datadog"`), used to enable distributed tracing for requests to matching hosts. See [Track RUM Resources](#track-rum-resources). |
| traceContextInjection    | String            | No       | Whether the trace context should be injected into all requests or only sampled ones: `"all"` or `"sampled"` (default is `"sampled"`).                                                                                                                                 |
| ignoredExitEvents        | Array             | No       | An array of exit status strings to ignore when detecting crashes. Any exit status **not** in this list is reported as a crash. Defaults to `["EXIT_UNKNOWN", "EXIT_POWER_MODE", "EXIT_IDLE_AUTO_EXIT", "EXIT_DIAL_DELETE", "EXIT_USER_KILL", "EXIT_USER_NAV"]`.      |
| launchArgs               | Object            | No       | The `args` object passed to your `RunUserInterface()` method.                                                                                                                                                                                                          |

### Track RUM events manually

#### Track RUM Views

To split [user sessions][4] into logical steps, manually start a View using the following code. Every navigation to a new screen within your channel should correspond to a new RUM View.

```brightscript
    viewName = "VideoDetails"
    viewUrl = "components/screens/VideoDetails.xml"
    m.global.datadogRumAgent.callfunc("startView", viewName, viewUrl)

    ' optionally you can also attach a context with custom properties
    context = { myProperty: 42 }
    m.global.datadogRumAgent.callfunc("startView", viewName, viewUrl, context)
```

#### Track RUM Actions

RUM Actions represent the interactions your users have with your channel. You can forward actions to Datadog as follows:

```brightscript
    targetName = "playButton" ' the name of the SG Node the user interacted with
    actionType = "click" ' the type of interaction, should be one of "click", "back", or "custom" 
    customAction = { target: targetName, type: actionType}
    m.global.datadogRumAgent.callfunc("addAction", customAction)

    ' optionally you can also attach a context with custom properties
    context = { myProperty: 42 }
    m.global.datadogRumAgent.callfunc("addAction", customAction, context)
```

#### Track RUM Operations

RUM Operations let you track the lifecycle of a specific feature or user flow (for example, login, checkout, content load) as a named span, independent of Views. Start an operation, then report whether it succeeded or failed:

```brightscript
    m.global.datadogRumAgent.callfunc("startOperation", "login")

    ' ... perform the login flow ...

    m.global.datadogRumAgent.callfunc("succeedOperation", "login")
    ' or, if it failed:
    m.global.datadogRumAgent.callfunc("failOperation", "login", "error") ' failureReason: "error", "abandoned", or "other"
```

If several instances of the same operation can run concurrently, pass an `operationKey` to tell them apart, and optionally attach a context with custom properties:

```brightscript
    opKey = "content-42"
    context = { content_type: "movie" }
    m.global.datadogRumAgent.callfunc("startOperation", "contentLoad", opKey, context)

    ' ... later, on the matching operationKey ...
    m.global.datadogRumAgent.callfunc("succeedOperation", "contentLoad", opKey)
```

#### Track RUM Errors

Whenever you perform an operation that might throw an exception, you can forward the error to Datadog as follows:

```brightscript
    try
        doSomethingThatMightThrowAnException()
    catch error
        m.global.datadogRumAgent.callfunc("addError", error)
    end try
```

You can also track errors manually without using a `try-catch` block, as follows:

```brightscript
    customError = {
        type: "MyError",
        message: "An unexpected situation occurred"
    }
    m.global.datadogRumAgent.callfunc("addError", customError)

    ' optionally you can also attach a context with custom properties
    context = { myProperty: 42 }
    m.global.datadogRumAgent.callfunc("addError", customError, context)
```

#### Track feature flag evaluations

To add the value of an evaluated feature flag to the active RUM view, call `addFeatureFlagEvaluation` with the flag key and the value. RUM adds the flags to the `feature_flags` attribute of the view, and sends a view update only when the value of a flag changes.

```brightscript
    m.global.datadogRumAgent.callfunc("addFeatureFlagEvaluation", "new-player", true)
```

#### Track RUM Resources

##### `roUrlTransfer`

Network requests made directly with a `roUrlTransfer` node must be tracked. 

For **synchronous requests**, you can use our wrapper to track the resource automatically, by using our `datadogroku_DdUrlTransfer` wrapper, 
which supports most features of the `roUrlTransfer` component (except anything related to async network calls).

For example, here's how to do a `GetToString` call:

```brightscript
    ddUrlTransfer = datadogroku_DdUrlTransfer(m.global)
    ddUrlTransfer.SetUrl(url)
    ddUrlTransfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
    result = ddUrlTransfer.GetToString()
```

`datadogroku_DdUrlTransfer` only takes the `global` node. It uses the `tracingHeaderTypes` and `traceSampleRate` set on the SDK's configuration (see [Configure Datadog](#configure-datadog)) to decide which requests get distributed tracing headers injected, and at which rate. If you need to override those values for a specific instance, use its `SetTracingHeaderTypes(tracingHeaderTypes as object)` and `SetTraceSampleRate(traceSampleRate as double)` setters before making the request:

```brightscript
    ddUrlTransfer = datadogroku_DdUrlTransfer(m.global)
    ddUrlTransfer.SetTracingHeaderTypes([
        ' add tracing for requests to "example.com" URLs using W3C's tracecontext headers
        { host: "example.com", header: "tracecontext" }
        ' a host can be associated with several header types (like the Browser SDK's
        ' allowedTracingUrls). All of them are injected sharing the same trace/span id:
        { host: "api.example.com", header: ["datadog", "tracecontext"] }
    ])
    ddUrlTransfer.SetTraceSampleRate(50.0) ' only trace 50% of requests
    ddUrlTransfer.SetUrl(url)
    result = ddUrlTransfer.GetToString()
```

> **Note:** `InitClientCertificates()` on `datadogroku_DdUrlTransfer` is deprecated following Roku OS 16.0's deprecation of `roHttpAgent.InitClientCertificates()`. It is now a no-op that logs a warning and always returns `false`. For device attestation, use Roku's `ChannelStore` node `getDeviceAttestationToken` command instead.

For **asynchronous requests**, there's no automatic instrumentation yet, so you need to track each resource manually. The following code snippet shows how to report the request as a RUM Resource:

```brightscript
sub performRequest()

    m.port = CreateObject("roMessagePort")
    request = CreateObject("roUrlTransfer")
    request.SetMessagePort(m.port)
    requestUrl = "https://example.com/api" ' replace with your URL
    request.SetUrl(requestUrl)
    request.SetCertificatesFile("common:/certs/ca-bundle.crt")
    ' setup the request headers, …

    timer = CreateObject("roTimespan")
    timer.Mark()
    request.AsyncGetToString()
    
    while (true)
        msg = wait(1000, m.port)
        if (msg <> invalid)
            msgType = type(msg)
            if (msgType = "roUrlEvent")
                if (msg.GetInt() = 1) ' transfer complete
                    durationMs& = timer.TotalMilliseconds()
                    transferTime# = datadogroku_millisToSec(durationMs&)
                    httpCode = msg.GetResponseCode()
                    status = "ok"
                    if (httpCode < 0)
                        status = msg.GetFailureReason()
                    end if
                    resource = {
                        url: requestUrl
                        method: "GET"
                        transferTime: transferTime#
                        httpCode: httpCode
                        status: status
                    }
                    m.global.datadogRumAgent.callfunc("addResource", resource)
                    
                    ' optionally you can also attach a context with custom properties
                    context = { myProperty: 42 }
                    m.global.datadogRumAgent.callfunc("addResource", resource, context)
                end if
            end if
        end if
    end while
end sub
```

##### Streaming resources

Whenever you use a `Video` or an `Audio` node to stream media, you can forward all `roSystemLogEvent` you receive to Datadog as follows: 

```brightscript 
    sysLog = CreateObject("roSystemLog")
    sysLog.setMessagePort(m.port)
    sysLog.enableType("http.error")
    sysLog.enableType("http.complete")

    while(true)
        msg = wait(0, m.port)
        if (type(msg) = "roSystemLogEvent")
            m.global.datadogRumAgent.callfunc("addResource", msg.getInfo())
        end if
    end while
```

#### Refresh session activity

If your channel already has a natural signal that proves the user is actively engaged — a video playback position tick, a GPS fix, a sensor reading — you can use that signal to keep the RUM session alive:

```brightscript
    m.global.datadogRumAgent.callfunc("reportUserActivity")
```

This is equivalent to a real user action for session-duration purposes. It refreshes the session's inactivity clock, renewing the session if it has already expired. When a view is active, it also emits a view update, extending the session and view duration in Datadog. Use this when users may not touch the remote for long periods while remaining actively engaged, such as when watching a movie.

You can safely call `reportUserActivity` from a high-frequency signal, such as a video position tick that fires once per second. Calls are throttled internally, so no more than one view update is emitted during each `keepAliveDelayMs` window, which defaults to 60000 ms (1 minute). Reports received within the same window are ignored, keeping RUM event volume bounded. To use finer or coarser granularity, configure the RUM agent's `keepAliveDelayMs` field.

### Identifying your users

Adding user information to your RUM sessions makes it easy to:
* Follow the journey of a given user.
* Know which users are the most impacted by errors.
* Monitor performance for your most important users.

The following attributes are **optional**, but you should provide **at least one** of them:

| Attribute | Type   | Description                                                                                              |
| --------- | ------ | -------------------------------------------------------------------------------------------------------- |
| id        | String | Unique user identifier.                                                                                  |
| name      | String | User friendly name, displayed by default in the RUM UI.                                                  |
| email     | String | User email, displayed in the RUM UI if the user name is not present. It is also used to fetch Gravatars. |

To identify user sessions, use the `datadogUserInfo` global field, after initializing the SDK, for example:

```brightscript
    m.global.setField("datadogUserInfo", { id: "42", name: "Abcd Efg", email: "abcd.efg@example.com"})
```

### Track custom global attributes

In addition to the default attributes captured by the SDK automatically, you can choose to add additional contextual information, such as custom attributes, to your Logs and RUM events to enrich your observability within Datadog. Custom attributes allow you to filter and group information about observed user behavior (for example by cart value, merchant tier, or ad campaign) with code-level information (such as backend services, session timeline, error logs, and network health).

```brightscript
    m.global.setField("datadogContext", { foo: "Some value", bar: 123})
```

### Send logs

In addition to standard RUM events, you can send individual logs to track any event or state of your channel, with a log message, and optionally additional custom attributes. 

- `logOk`: Sends a log with status "ok".
- `logDebug`: Sends a log with status "debug", for messages that contain information that is useful for debugging a program.
- `logInfo`: Sends a log with status "info", for confirmation that the program is working as expected.
- `logNotice`: Sends a log with status "notice", for conditions that are not error conditions, but that may require special handling.
- `logWarn`: Sends a log with status "warning", for warning situations.
- `logError`: Sends a log with status "error", for errors.
- `logCritical`: Sends a log with status "critical", for situations when the application is in a critical state.
- `logAlert`: Sends a log with status "alert", for conditions that should be corrected immediately, such as a corrupted system database.
- `logEmergency`: Sends a log with status "emergency", for a panic condition.

The following code snippet illustrates the `logInfo` function, but all functions on the LogsAgent use the same signature:
```brightscript
    msg = "Switching screen to video details"
    attributes = { video_id : 42 }
    m.global.datadogLogsAgent.callfunc("logInfo", msg, attributes)
```

### Feature Flags

The feature flags client gets the flag values for a user from Datadog, and evaluates the flags locally. RUM is optional: without RUM, the flags client works the same way.

#### Initialize the flags client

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

#### Set the evaluation context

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

#### Evaluate flags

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

#### Client state

The `state` field of the client is one of `notReady`, `reconciling`, `ready`, `stale`, or `error`. To receive the provider events (`ready`, `stale`, `error`, `reconciling`, `contextChanged`, `configurationChanged`), observe the `providerEvent` field.

The client saves the last flags on the device. At the next start, it serves them with the reason `CACHED` until it gets new flags.

### Troubleshooting

To see internal messages and warnings about how the SDK is behaving,  enable the SDK verbosity to see debug information when you connect to your device with telnet on port `8085`.

```brightscript
    m.global.addFields({
        datadogVerbosity: 3 ' 0 = none; 1 = error; 2 = warning; 3 = info; 4 = verbose; 5 = internals
    })
```

## Looking up your RUM events

Navigate to the [RUM Explorer][2]. In the side bar, select your application and explore Sessions, Views, Actions, Errors, and Resources.

## Looking up your Logs

Navigate to the [Log Explorer][3] to search and filter the logs sent by your channel.

## Contributing

Pull requests are welcome. First, open an issue to discuss what you would like to change. For more information, read the [Contributing Guide](CONTRIBUTING.md).

## License

[Apache License, v2.0](LICENSE)

[1]: https://github.com/rokucommunity/ropm
[2]: https://app.datadoghq.com/rum/explorer?query=%40type%3Asession%20source%3Aroku
[3]: https://app.datadoghq.com/logs?query=source%3Aroku
[4]: https://docs.datadoghq.com/real_user_monitoring/
[5]: https://github.com/DataDog/dd-sdk-roku/releases/latest