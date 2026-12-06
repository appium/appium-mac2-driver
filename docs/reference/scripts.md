---
title: Scripts
---

Appium drivers can include scripts for executing specific actions. The scripts included in the Mac2
driver can be run as follows:

```
appium driver run mac2 <script-name>
```

For more information about the `appium driver run` command, refer to [the Appium docs](https://appium.io/docs/en/latest/reference/cli/extensions/#run).

## `open-wda`

Opens the WebDriverAgent (WDA) project of the installed Mac2 driver in Xcode.

### Usage

```
appium driver run mac2 open-wda
```

## `setup-accessibility`

Assists with granting macOS Accessibility permissions to the driver's WebDriverAgentMac component
(`WebDriverAgentRunner-Runner.app`), which is required by some driver features.

The script does the following:

* Stops any running `WebDriverAgentRunner-Runner` processes
* Opens Finder in the directory containing `WebDriverAgentRunner-Runner.app` (building it first if
  necessary)
* Opens macOS Accessibility permission settings

The user is then required to manually drag-and-drop the runner app to the apps list in macOS
settings, as the permission can only be granted by the user directly.

Refer to the [Accessibility Permission](../guides/accessibility-permission.md) guide for the
full procedure.

Running the script directly with `node scripts/setup-accessibility.mjs` from the driver directory
also supports the `--keep-running` flag, which leaves any running driver processes untouched, and
the `--no-open` flag, which only prints the path to the runner app.

### Usage

```
appium driver run mac2 setup-accessibility
```

#### Optional Environment Variables

|<div style="width:9em">Variable</div>|Description|Default|
|--|--|--|
|`WDA_RUNNER_PATH`|Custom path to the WebDriverAgentRunner app|`~/Library/Developer/Xcode/DerivedData/WebDriverAgentMac-<string>/Build/Products/Debug/WebDriverAgentRunner-Runner.app`|
