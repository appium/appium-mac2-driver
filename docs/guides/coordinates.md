---
title: Coordinates and Screenshots
---

## Units and Origin

All coordinates and sizes accepted or returned by the driver are in macOS *points*, not physical
pixels. This includes element locations, the rectangles returned by
[`macos: listDisplays`](../reference/execute-methods.md#macos-listdisplays) and
[`macos: listWindows`](../reference/execute-methods.md#macos-listwindows), and the arguments of
gesture execute methods and W3C Actions.

Global coordinates start at the top-left corner of the main display, with `x` growing to the right
and `y` growing downwards. Displays located to the left of or above the main one have negative
coordinates.

What `x` and `y` are relative to depends on how a gesture is invoked:

| Gesture | `x`/`y` are relative to |
| --- | --- |
| [Execute method](../reference/execute-methods.md) without `elementId` | The global origin |
| Execute method with `elementId` | The top-left corner of the element |
| [W3C Actions](./w3c-action-recipes.md) with the default `viewport` origin | The global origin |
| W3C Actions with an element `origin` | The center of the element |

!!! note

    The standard Get Window Rect endpoint returns the bounds of the main screen, not of the
    application window. Use [`macos: listWindows`](../reference/execute-methods.md#macos-listwindows)
    to get window rectangles.

## Window-Relative Gestures

A `windowId` returned by [`macos: listWindows`](../reference/execute-methods.md#macos-listwindows)
can be passed as `elementId`, in which case `x` and `y` are offsets from the window's top-left
corner:

=== "JS (WebdriverIO)"

    ```js
    const [window] = await driver.executeScript('macos: listWindows', []);
    await driver.executeScript('macos: click', [{elementId: window.windowId, x: 100, y: 50}]);
    ```

=== "Python"

    ```python
    window = driver.execute_script('macos: listWindows')[0]
    driver.execute_script('macos: click', {'elementId': window['windowId'], 'x': 100, 'y': 50})
    ```

A gesture is delivered to whatever is on top at the resulting screen position, which may not be the
window you have addressed. Make sure the window is not covered, for example by calling
[`macos: activateApp`](../reference/execute-methods.md#macos-activateapp) first.

## Screenshot Pixels

Screenshots are captured in pixels, so on a Retina display they are larger than the display
rectangle, usually twice in each dimension. Do not hardcode this factor: compute it from the
screenshot and the display it was taken from.

```js
const displays = await driver.executeScript('macos: listDisplays', []);
const display = Object.values(displays).find(({isMain}) => isMain);
// imageWidth is the width of the decoded PNG returned by the Get Screenshot endpoint
const scale = imageWidth / display.rect.width;
const point = {
  x: display.rect.x + pixel.x / scale,
  y: display.rect.y + pixel.y / scale,
};
```

The standard Get Screenshot endpoint captures the main display. To work with another display, take
its screenshot with [`macos: screenshots`](../reference/execute-methods.md#macos-screenshots) and use
the `rect` of the same display identifier.
