# Next release: 1.9.0

# 1.8.0 / 2026-12-21
* [BUGFIX] Fix a race when registering uploader tracks by merging registrations through a `registerTrack` field. See [#240](https://github.com/DataDog/dd-sdk-roku/pull/240)
* [BUGFIX] Fix ignored exit events being lost by publishing `datadogIgnoredExitEvents` before starting `RumAgent`. See [#249](https://github.com/DataDog/dd-sdk-roku/pull/249)
* [IMPROVEMENT] Set `view.is_active` on RUM view updates and close persisted active views on ignored channel exits. See [#247](https://github.com/DataDog/dd-sdk-roku/pull/247)
* [IMPROVEMENT] Deprecate `DdUrlTransfer.InitClientCertificates()`. See [#244](https://github.com/DataDog/dd-sdk-roku/pull/244)
* [MAINTENANCE] Pin BrighterScript to 0.69.13 and validate the ropm-installed SDK during lint. See [#242](https://github.com/DataDog/dd-sdk-roku/pull/242)
* [MAINTENANCE] Add `AGENTS.md` and refresh README/CONTRIBUTING. See [#239](https://github.com/DataDog/dd-sdk-roku/pull/239)
* [MAINTENANCE] Add Rooibos unit tests running in brs-node (CI, shared test infrastructure, flags wiring). See [#252](https://github.com/DataDog/dd-sdk-roku/pull/252), [#263](https://github.com/DataDog/dd-sdk-roku/pull/263), [#265](https://github.com/DataDog/dd-sdk-roku/pull/265), [#266](https://github.com/DataDog/dd-sdk-roku/pull/266)
* [MAINTENANCE] Update dev dependencies, CI pipeline cancellation, release archive packaging and vulnerable dependency bumps. See [#213](https://github.com/DataDog/dd-sdk-roku/pull/213), [#215](https://github.com/DataDog/dd-sdk-roku/pull/215), [#236](https://github.com/DataDog/dd-sdk-roku/pull/236), [#214](https://github.com/DataDog/dd-sdk-roku/pull/214), [#216](https://github.com/DataDog/dd-sdk-roku/pull/216), [#234](https://github.com/DataDog/dd-sdk-roku/pull/234), [#238](https://github.com/DataDog/dd-sdk-roku/pull/238)

# 1.7.0 / 2026-08-05
* [FEATURE] Add `addResources`/`reportOperations` batch APIs to `RumAgent`. See [#193](https://github.com/DataDog/dd-sdk-roku/pull/193)
* [FEATURE] Add `reportUserActivity()` manual activity-report API. See [#200](https://github.com/DataDog/dd-sdk-roku/pull/200)
* [FEATURE] Add support for the `uk1` Datadog site. See [#205](https://github.com/DataDog/dd-sdk-roku/pull/205)
* [BUGFIX] Fix duplicate SDK singletons (uploader / RUM / Logs) under concurrent `initialize()`. See [#202](https://github.com/DataDog/dd-sdk-roku/pull/202)
* [BUGFIX] Enforce schema character set on `vital.name` in Operation APIs. See [#144](https://github.com/DataDog/dd-sdk-roku/pull/144)
* [IMPROVEMENT] Allow caller-provided timestamp on `LogsAgent` logging APIs. See [#199](https://github.com/DataDog/dd-sdk-roku/pull/199)
* [MAINTENANCE] Fix and complete `README` configuration documentation. See [#206](https://github.com/DataDog/dd-sdk-roku/pull/206)
* [MAINTENANCE] Bump `CI_IMAGE_VERSION` to `7`. See [#204](https://github.com/DataDog/dd-sdk-roku/pull/204)
* [MAINTENANCE] Remove `analysis:woke` CI job. See [#203](https://github.com/DataDog/dd-sdk-roku/pull/203)
* [MAINTENANCE] Sign the CI image with `ddsign`. See [#208](https://github.com/DataDog/dd-sdk-roku/pull/208)
* [MAINTENANCE] Pin Node/npm via multi-stage COPY in CI image. See [#209](https://github.com/DataDog/dd-sdk-roku/pull/209)
* [MAINTENANCE] Vuln minor upgrades — 5 packages (minor: 2 · patch: 3). See [#207](https://github.com/DataDog/dd-sdk-roku/pull/207)

# 1.6.0 / 2026-06-25
* [FEATURE] Support multiple tracing header types in `DdUrlTransfer`. See [#181](https://github.com/DataDog/dd-sdk-roku/pull/181)
* [BUGFIX] Fix race condition: seed RUM `instanceId` on the render thread. See [#192](https://github.com/DataDog/dd-sdk-roku/pull/192)
* [BUGFIX] Emit decimal `span_id` and zero-padded 32-char hex `trace_id` in RUM resource events. See [#185](https://github.com/DataDog/dd-sdk-roku/pull/185)
* [IMPROVEMENT] Add device and OS information to RUM crash events. See [#187](https://github.com/DataDog/dd-sdk-roku/pull/187)
* [IMPROVEMENT] Add crash count `0` to RUM view event. See [#183](https://github.com/DataDog/dd-sdk-roku/pull/183)
* [IMPROVEMENT] Use request dispatch time as RUM resource start date. See [#180](https://github.com/DataDog/dd-sdk-roku/pull/180)
* [MAINTENANCE] Unify BrighterScript build tooling across all targets. See [#184](https://github.com/DataDog/dd-sdk-roku/pull/184)
* [MAINTENANCE] Add `cspell` and fix typos across the codebase. See [#188](https://github.com/DataDog/dd-sdk-roku/pull/188)
* [MAINTENANCE] Clean up RUM TODOs and tests. See [#190](https://github.com/DataDog/dd-sdk-roku/pull/190)
* [MAINTENANCE] Clean up GitLab CI and build setup. See [#191](https://github.com/DataDog/dd-sdk-roku/pull/191)

# 1.5.0 / 2026-06-03
* [FEATURE] Support trace sampling based on Session Id. See [#169](https://github.com/DataDog/dd-sdk-roku/pull/169)
* [BUGFIX] Fix race condition where `MultiTrackUploaderTask` could be created multiple times. See [#156](https://github.com/DataDog/dd-sdk-roku/pull/156)
* [BUGFIX] Fix `sendCrash` gate in `RumAgent`. See [#165](https://github.com/DataDog/dd-sdk-roku/pull/165)
* [BUGFIX] Fix `decToHex` function. See [#167](https://github.com/DataDog/dd-sdk-roku/pull/167)
* [IMPROVEMENT] Cache fields in `MultiTrackUploaderTask` to reduce rendezvous. See [#146](https://github.com/DataDog/dd-sdk-roku/pull/146)
* [IMPROVEMENT] Snapshot `datadogRumContext` in `sendLog` for atomic reads. See [#149](https://github.com/DataDog/dd-sdk-roku/pull/149)
* [IMPROVEMENT] Cache `site` and batch `sendCrash` writes in `RumAgent`. See [#150](https://github.com/DataDog/dd-sdk-roku/pull/150)
* [IMPROVEMENT] Cache `lastExitConsoleLog` and `datadogContext` in `RumCrashReporterTask`. See [#153](https://github.com/DataDog/dd-sdk-roku/pull/153)
* [IMPROVEMENT] Refactor `RumAgent` setup. See [#161](https://github.com/DataDog/dd-sdk-roku/pull/161)
* [IMPROVEMENT] Refactor `LogsAgent` setup. See [#162](https://github.com/DataDog/dd-sdk-roku/pull/162)
* [IMPROVEMENT] Refactor `RumApplicationScope`. See [#163](https://github.com/DataDog/dd-sdk-roku/pull/163)
* [IMPROVEMENT] Set operation timestamp at event creation. See [#164](https://github.com/DataDog/dd-sdk-roku/pull/164)
* [IMPROVEMENT] Cache global fields in `LogsAgent`. See [#166](https://github.com/DataDog/dd-sdk-roku/pull/166)
* [MAINTENANCE] Migrate npm publish to trusted publishing (OIDC). See [#142](https://github.com/DataDog/dd-sdk-roku/pull/142)
* [MAINTENANCE] Cleanup code and lint warnings. See [#168](https://github.com/DataDog/dd-sdk-roku/pull/168)

# 1.4.0 / 2026-03-16
* [FEATURE] Add RUM Operations tracking (start, stop, update, cancel operations with custom attributes). See [#133](https://github.com/DataDog/dd-sdk-roku/pull/133)
* [FEATURE] Add `ignoredExitEvents` in configuration. See [#126](https://github.com/DataDog/dd-sdk-roku/pull/126)
* [BUGFIX] Fix crash in `RumViewScope`. See [#116](https://github.com/DataDog/dd-sdk-roku/pull/116)
* [IMPROVEMENT] Reduce rendezvous events in `RumAgent`. See [#121](https://github.com/DataDog/dd-sdk-roku/pull/121)
* [IMPROVEMENT] Refactor `RumAgent` to avoid race condition. See [#115](https://github.com/DataDog/dd-sdk-roku/pull/115)
* [MAINTENANCE] Add GitHub publish action. See [#110](https://github.com/DataDog/dd-sdk-roku/pull/110)
* [MAINTENANCE] Migrate off legacy CI runners. See [#111](https://github.com/DataDog/dd-sdk-roku/pull/111)
* [MAINTENANCE] Centralize versions for devDependencies in `package.json`. See [#134](https://github.com/DataDog/dd-sdk-roku/pull/134)
* [MAINTENANCE] Improve contributing guide and dev environment setup. See [#124](https://github.com/DataDog/dd-sdk-roku/pull/124)

# 1.3.1 / 2025-09-08
* [BUGFIX] Add missing BrighterScript `Callfunc` Operator to fix crash. See [#106](https://github.com/DataDog/dd-sdk-roku/pull/106)

# 1.3.0 / 2025-08-18
* [BUGFIX] Fix `RumAgent` crash when initialising uploader. See [#102](https://github.com/DataDog/dd-sdk-roku/pull/102)

# 1.2.0 / 2025-06-30
* [FEATURE] Add `baggage` with Session ID in trace headers. See [#90](https://github.com/DataDog/dd-sdk-roku/pull/90)
* [FEATURE] Add `TraceContextInjection` in trace configuration. See [#91](https://github.com/DataDog/dd-sdk-roku/pull/91)
* [FEATURE] Add `AP2` support in SDK. See [#93](https://github.com/DataDog/dd-sdk-roku/pull/93)
* [MAINTENANCE] Add workflow: Changelog update to Confluence . See [#94](https://github.com/DataDog/dd-sdk-roku/pull/94)
* [MAINTENANCE] Update `.gitignore` and `CONTRIBUTING.md`. See [#89](https://github.com/DataDog/dd-sdk-roku/pull/89)


# 1.1.0 / 2025-02-10

* [IMPROVEMENT] Improve performance regarding internal logging (#78)
* [IMPROVEMENT] Take into account all intake HTTP errors
* [IMPROVEMENT] Read console log for crash report on Roku 13+ 
* [IMPROVEMENT] Update trace to use 128 bit id instead of 64
* [IMPROVEMENT] Allow sending custom error with type

# 1.0.0 / 2023-12-18

### Changes

* [FEATURE] Allow custom context attribute for individual events
* [FEATURE] Add support for OTel header when tracing synchronous requests
* [FEATURE] Add automatic metadata to Logs


# 1.0.0-beta2 / 2023-07-06

### Changes

* [BUGFIX] Ensure events keep being sent after 10 minutes

# 1.0.0-beta1 / 2023-06-26

### Changes

* [FEATURE] Add control over distributed tracing sampling and supported hosts

# 1.0.0-alpha2 / 2023-03-31

### Changes

* [BUGFIX] Send the `env` tag with RUM Events

# 1.0.0-alpha1 / 2023-02-23

### Changes

* [FEATURE] Manual RUM tracking (Views, Actions, Resources, Errors)
* [FEATURE] Manual Logs
* [FEATURE] Track channel crashes