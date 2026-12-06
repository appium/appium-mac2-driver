---
title: Accessibility Permission
---

Some Mac2 driver features change the UI state through the macOS Accessibility API, which macOS only
allows for explicitly trusted apps. Regular test automation (finding elements, clicking, typing,
and so on) does **not** need this permission.

| Feature | Without the permission |
| --- | --- |
| Moving and resizing windows with [`macos: adjustWindow`](../reference/execute-methods.md#macos-adjustwindow): the `x`, `y`, `width`, `height` and `displayId` arguments and the `maximized` state | Fails with an error that mentions the Accessibility permission |
| The `isMovable` and `isResizable` window traits in [`macos: listWindows`](../reference/execute-methods.md#macos-listwindows) | The traits are `null` |
| The [`useDomIdAsAccessibilityId`](../reference/settings.md#usedomidasaccessibilityid) setting | Web element DOM identifiers cannot be resolved |

Listing windows, reading the other window traits, and the `minimized`, `fullscreen` and `normal`
states of `macos: adjustWindow` work without the permission. The driver uses the accessibility
interface of XCTest for them and only falls back to the Accessibility API if that is not possible.

The permission must be granted to WebDriverAgentMac, the helper app bundled by the driver (see
[Technologies Used](../overview.md#technologies-used)). The application itself is called
`WebDriverAgentRunner-Runner.app`, and can be found using the following instructions. Other related
tools like Appium itself, the terminal, or the application under test, do not require this
permission.

## Granting Permission

1. **End any Mac2 driver sessions.** Granting permissions requires stopping the running WebDriverAgent runner.
2. **Run the helper script.** It stops any active runners, builds the runner if it does not exist
   yet (which can take a few minutes), opens it in Finder and opens the Accessibility settings:

    ```
    appium driver run mac2 setup-accessibility
    ```

    See [the scripts reference](../reference/scripts.md#setup-accessibility) for details.

3. **Add the runner.** In _System Settings → Privacy & Security → Device Control and Data Access_
   (or _Accessibility_ on macOS < 27), drag-and-drop `WebDriverAgentRunner-Runner.app` from the Finder window that
   the script opened, or add it manually with the **+** button.
4. **Start a new session** and call [`macos: listWindows`](../reference/execute-methods.md#macos-listwindows).
   If the runner is trusted, the `isMovable` and `isResizable` window traits are booleans. If they
   are `null`, the runner is not trusted.

## Troubleshooting

### The permission is lost after some time

The runner is signed ad-hoc by default, and macOS ties the permission to the exact build. The
runner is rebuilt when the driver is updated, when WebDriverAgent sources change, or when the
derived data of Xcode is cleaned. Every new build needs the steps above again.

To keep the permission across rebuilds, sign WebDriverAgent with a stable identity, such as an Apple
Development certificate. Refer to the [Troubleshooting](../troubleshooting/index.md) page for more
details about the signing configuration. You can use the
[`open-wda` script](../reference/scripts.md#open-wda) to open the project in Xcode.

### The runner is in the list and enabled, but it is still not trusted

An entry that was created for an older build of the runner can stay in the list and keep the old
build's identity, so the new build does not match it. Reset the entry, and then add the runner
again:

```
tccutil reset Accessibility io.appium.WebDriverAgentRunner.xctrunner
```

Then follow the steps above. Do not rebuild the runner after you add it.

### The script cannot find the runner

The script builds the runner and looks for it in `~/Library/Developer/Xcode/DerivedData`. If you
moved the derived data of Xcode, set the script's [`WDA_RUNNER_PATH` environment variable](../reference/scripts.md#optional-environment-variables)
to the full path to `WebDriverAgentRunner-Runner.app`:

```
WDA_RUNNER_PATH=/path/to/WebDriverAgentRunner-Runner.app appium driver run mac2 setup-accessibility
```
