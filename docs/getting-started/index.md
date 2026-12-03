---
hide:
  - navigation

title: Getting Started
---

## System Requirements

There are three primary requirements to use the Mac2 driver:

* macOS host machine
* Xcode
* Appium

The Mac2 driver aims to _fully support_ the latest _two_ (2) major Xcode/macOS versions, but _may_
still fully or partially work with certain older versions. As such, for most use cases, the latest
versions of the above dependencies will work just fine.

If automating older macOS versions, you may be required to use older versions of Xcode and Appium.
Use the following compatibility tables to identify your target versions.

!!! note
 
    At minimum, the Mac2 driver supports macOS 10.15 and Xcode 12. In order to automate older macOS
    versions, please use the deprecated [Mac driver](https://github.com/appium/appium-mac-driver).

!!! note

    If you already have the driver installed, you can also verify most of its requirements with the
    built-in Appium Doctor support:

    ```
    appium driver doctor mac2
    ```

### macOS to Xcode

Xcode compatibility with a macOS device requires Xcode to bundle the SDK for its macOS version.
The minimum required Xcode version can be found in Apple's [macOS Release Notes](https://developer.apple.com/documentation/macos-release-notes).
Open the page for your macOS version and look for the line 'The SDK comes bundled with Xcode'.

The maximum supported Xcode version is simply the latest version that the App Store allows to
install.

### Xcode to Driver

Older Mac2 driver versions may not support newer Xcode versions (and therefore also newer macOS
versions), so the following table maps Xcode versions to their supported driver versions. Versions
with the 'not tested' label are still likely to work fine with the latest driver, but any fixes for
them have lesser priority than for newer macOS versions, and any major workarounds are unlikely.

| Xcode version | Fully supported driver versions | Last likely working driver version |
| --- | --- | --- |
| >= 27.2 | >= 4.6.1 | Latest |
| 27.0 - 27.1 | >= 4.1.1 | Latest |
| 26.0 - 26.x | >= 3.0.1 | Latest |
| 16.0 - 16.x | 1.20.0 - 4.3.5 | Latest (not tested) |
| 15.0 - 15.x | 1.8.2 - 3.0.0 | Latest (not tested) |
| 14.0 - 14.x | 1.4.3 - 1.19.1 | Latest (not tested) |
| 13.0 - 13.x | 1.0.0 - 1.8.1 | Latest (not tested) |
| 12.0 - 12.x | < 1.4.3 [^macos-11] | Latest (not tested) |

### Appium Server

Make sure to install a version of Appium that supports your target driver version. The requirements
and prerequisites of Appium itself can be found in [the Appium documentation](https://appium.io/docs/en/latest/quickstart/requirements/).

| Mac2 driver version | Supported Appium server version |
| --- | --- |
| >= 5.0.0 | Appium 4 |
| 3.0.0 - 4.6.1 | Appium 3 |
| 1.0.0 - 2.2.2 | Appium 2 |

## Installation

Provided you have set up the above prerequisites, you can install the driver using Appium's
[extension CLI](https://appium.io/docs/en/latest/cli/extensions/):

```bash
appium driver install mac2
```

You can also specify an exact driver version:

```bash
appium driver install mac2@2.2.0
```

Alternatively, if you are running a Node.js project, you can include `appium-mac2-driver` as
one of your project dependencies. [Refer to the Appium documentation](https://appium.io/docs/en/latest/guides/managing-exts/#do-it-yourself-with-npm)
for more information about this approach.

### Verify the Installation

In order to check that the driver was installed correctly, simply launch the Appium server:

```bash
appium
```

The server log output should include a line like the following:

```
[Appium] Mac2Driver has been successfully loaded in 0.789s
```

## Device Preparation

* Xcode must be configured to use its bundled Command Line Tools, in Xcode -> _Settings_ -> _Locations_ -> _Command Line Tools_
* The Xcode Helper app (bundled with Xcode) [must be granted Accessibility permissions](https://apple.stackexchange.com/questions/334008/xcode-helper-does-not-have-the-accessibility-permissions-needed-to-run-tests):
    * Open Finder in the directory containing the Xcode Helper app:
    
        ```
        open /Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Xcode/Agents/
        ```

    * Without closing Finder, open System Settings -> _Privacy & Security_ -> _Device Control and Data Access_ (or _Accessibility_, if using macOS < 27)
    * Drag and drop Xcode Helper from Finder to the apps list in System Settings

* Starting from macOS 12 Monterey, when starting a Mac2 driver session, macOS may occasionally [show a system prompt in order to enable automation](https://developer.apple.com/forums/thread/693850). The prompt can be disabled by running the following command:

    ```
    automationmodetool enable-automationmode-without-authentication
    ```

## Creating a Session

The Mac2 driver, like all Appium drivers, requires providing [specific capabilities](https://appium.io/docs/en/latest/guides/caps/)
in order to start a new session. The following example lists the minimum required capabilities for
a basic session:

```json
// This will start a macOS session and attach to the Finder application
{
  "platformName": "mac",
  "appium:automationName": "mac2",
}
```

See [the Capabilities reference page](../reference/capabilities.md) for more information on the
capabilities supported by the driver.

[^macos-11]: The driver does not support macOS 11.3-11.5 with Xcode 12
