# Contributing

First of all, thanks for contributing!

This document provides some basic guidelines for contributing to this repository.
To propose improvements, feel free to submit a PR or open an Issue.

## Setup your developer Environment

To setup your environment, first make sure you followed the official [Roku Developer environment setup](https://developer.roku.com/en-gb/docs/developer-program/getting-started/developer-setup.md).

You also need to install the project dependencies:

```shell script
npm install
```

You also need to create a `.env` file from the template and fill in your local values:

```shell script
cp .env.template .env
```

- `ROKU_DEV_TARGET` — your Roku device's IP address (required for `npm test` and `npm run sample`)
- `ROKU_DEV_USERNAME` — your device's dev username (required for `npm test` and `npm run sample`)
- `ROKU_DEV_PASSWORD` — your device's dev password (required for `npm test` and `npm run sample`)
- `ROKU_SCA` — path to the [Static Channel Analysis](http://devtools.web.roku.com/#static-channel-analysis-tool) binary (required for `npm run sca-test` and `npm run sca-sample`). The SCA tool must be downloaded separately and requires Java 21. Set it to `/path/to/sca-cmd/bin/sca-cmd`.

### Running the static analysis

The whole project is covered by a set of static analysis tools, which can be launched via `npm` :
- [Brighterscript](https://npmjs.org/package/brighterscript) transpilation to Brightscript and packaging for the `sample` and `test` channels;
- [BSLint](https://www.npmjs.com/package/@rokucommunity/bslint) for linting rules;
- [Static Channel Analysis](http://devtools.web.roku.com/#static-channel-analysis-tool) ensuring we follow Roku official guidelines;
- [CSpell](https://cspell.org/) spell checking over the whole repository (run as part of `npm run lint`);
- a license header check (`./tools/copyright/check_copyright.sh`);
- a check that the generated `dist/` folder is up to date (`npm run check-dist`).

```shell script
npm run lint
npm run sca-test
npm run sca-sample
npm run check-dist
```

The `dist/` folder is generated from the `library/` sources and is committed. Whenever you change `library/`, regenerate it with `./tools/roku/build.sh library` and commit the result, otherwise the CI `check-dist` job fails.

### Running the tests

The whole project is covered by a set of tests using Roku's official [Unit Testing Framework](https://github.com/rokudev/unit-testing-framework), which can be launched via `npm`.

**Note** in order to run the test app, you need to have a Roku device set up in development mode.

```shell script
npm test
```

Device tests disable SDK diagnostics and print a final report with failure details. Adjust `datadogVerbosity` in `test/source/main.bs` or `Runner.Logger.SetVerbosity(...)` in `test/components/TestRunner.bs` when debugging.

The console uses `nc` (included with macOS). Press `Ctrl+C` to disconnect; closing the Roku app does not close the console connection.

New tests use [Rooibos](https://github.com/rokucommunity/rooibos). They are in the `test-rooibos/` channel, as `*.spec.bs` files under `test-rooibos/source/tests/`, and they run without a device in [brs-node](https://github.com/lvcabral/brs-engine), a BrightScript simulator for Node.js. CI runs them in the `test:rooibos` job. To run them on your computer (Node.js 22 or later):

```shell script
python3 ci/sync-feature-flags-precomputed-fixtures.py
npm run test:rooibos
```

The first command fetches the shared feature flags fixtures of [ffe-system-test-data](https://github.com/DataDog/ffe-system-test-data) into `test-rooibos/fixtures/flags/precomputed`, at the commit pinned in `ci/feature-flags-precomputed-fixtures.json`. Use `--update` to move the pin.

The command builds `library/` and the test channel, runs the suites, and fails if a test fails or the run does not finish. The full output is in `test-rooibos/out/test-rooibos.log`.

brs-node simulates Roku OS, so it does not behave exactly like a device. For example, it runs the main thread and the render thread as one thread: a test that calls `sleep()` also stops the render thread, and a `Task` node cannot send a field update to that thread until the test continues. To wait for a `Task`, read the field in a loop that calls `wait()`.

### Running the sample app

A sample app is available to showcase the basic features of the SDK. Before using the sample application, you **must** create a `sample/credentials.json` file matching the `sample/credentials.json.template`.

**Note** in order to run the sample app, you need to have a Roku device set up in development mode.

```shell script
npm run sample
```

## Submitting Issues

Many great ideas for new features come from the community, and we'd be happy to
consider yours!

To share your request, you can open an [issue](https://github.com/DataDog/dd-sdk-roku/issues/new?labels=enhancement&template=FeatureRequest.yml) 
with the details about what you'd like to see. At a minimum, please provide:

 - The goal of the new feature;
 - A description of how it might be used or behave;
 - Links to any important resources (e.g. Github repos, websites, screenshots,
     specifications, diagrams).

## Found a bug?

For any urgent matters (such as outages) or issues concerning the Datadog service
or UI, contact our support team via https://docs.datadoghq.com/help/ for direct,
faster assistance.

You may submit bug reports concerning the Datadog SDK for Roku by 
[opening a Github issue](https://github.com/DataDog/dd-sdk-roku/issues/new?labels=bug&template=BugReport.yml).
At a minimum, please provide:

 - A description of the problem;
 - Steps to reproduce;
 - Expected behavior;
 - Actual behavior;
 - Errors (with stack traces) or warnings received;
 - Any details you can share about your configuration including:
    - Datadog SDK version;
    - Name and versions of any other relevant dependencies ;
    - Which Roku device(s) the issue appears on;

If at all possible, also provide:

 - Logs (from the telnet log on port 8085) or other diagnostics;
 - Screenshots, links, or other visual aids that are publicly accessible;
 - Code sample or test that reproduces the problem;
 - An explanation of what causes the bug and/or how it can be fixed.

Reports that include rich detail are better, and ones with code that reproduce
the bug are best.

## Have a patch?

We welcome code contributions to the library, which you can 
[submit as a pull request](https://github.com/DataDog/dd-sdk-roku/pull/new/develop).
Before you submit a PR, make sure that you first create an Issue to explain the
bug or the feature your patch covers, and make sure another Issue or PR doesn't
already exist.

To create a pull request:

1. **Fork the repository** from https://github.com/DataDog/dd-sdk-roku ;
2. **Create a new branch** based on `develop`;
3. **Make any changes** for your patch;
4. **Write tests** that demonstrate how the feature works or how the bug is fixed;
5. **Update any documentation**, especially for new features;
6. **Submit the pull request** from your fork back to this 
    [repository](https://github.com/DataDog/dd-sdk-roku) .

The pull request will be run through our CI pipeline, and a project member will
review the changes with you. At a minimum, to be accepted and merged, pull
requests must:

 - Have a stated goal and detailed description of the changes made;
 - Include thorough test coverage and documentation, where applicable;
 - Pass all code quality checks (lint, spell check, license headers, `dist/` check, static channel analysis) on CI, and the unit tests (`npm test`) on a Roku device, since CI cannot run them;
 - Receive at least one approval from a project member with push permissions.

Make sure that your code is clean and readable, that your commits are small and
atomic, with a proper commit message. 
