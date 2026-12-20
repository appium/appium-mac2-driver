---
title: Coordinates and Screenshots
---

Certain endpoints and execute methods of the Mac2 driver may use different units for specifying screen coordinates. This guide aims to explain the differences.

The contents of this guide are only relevant in the `NATIVE_APP` context. In a [web view context](./hybrid.md),
ChromeDriver handles the standard endpoints, such as screenshots, element rectangles and W3C
Actions, which use web page coordinates. However, `macos:` execute methods continue to use
native coordinates, so the conversions below cannot apply.

## Units and Origin

All screen positions and sizes accepted or returned by the driver are in macOS *points*, not physical
pixels. This includes element locations, the rectangles returned by
[`macos: listDisplays`](../reference/execute-methods.md#macos-listdisplays) and
[`macos: listWindows`](../reference/execute-methods.md#macos-listwindows), and the positions passed to
gesture execute methods and W3C Actions.

However, screenshots returned by the Get Screenshot/Get Element Screenshot endpoints are in
*pixels*, not points. Therefore, in order to use screenshot coordinates in any driver methods, they
must be converted to points first. This can be done by using the `macos: listDisplays` execute
method, which returns each display's `rect` and `scale`, then dividing the pixel values by `scale`, and
adding them to the values of `rect`. The same approach also applies to the [`macos: screenshots`](../reference/execute-methods.md#macos-screenshots)
execute method.

Scroll deltas, such as the `deltaX`/`deltaY` of [W3C wheel actions](./w3c-action-recipes.md#scrolling)
and [`macos: scroll`](../reference/execute-methods.md#macos-scroll), are scroll amounts rather than
screen positions. The driver does not scale them, so do not convert them using the display `scale`.

Global coordinates start at the top-left corner of the main display, with `x` growing to the right
and `y` growing downwards. Displays located to the left of or above the main one have negative
coordinates.

What `x` and `y` are relative to depends on how a gesture is invoked:

| Gesture | `x`/`y` are relative to |
| --- | --- |
| Desktop [execute method](../reference/execute-methods.md), such as `macos: click`, without `elementId` | The global origin |
| Touch Bar execute method (`macos: tap`, `doubleTap`, `press`, `pressAndDrag`, `pressAndDragAndHold`) without element identifiers | The top-left corner of the Touch Bar |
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

On a Retina display a screenshot is usually twice as large as the display rectangle in each
dimension. Do not hardcode this factor: use the `scale` of the display the screenshot was taken from.

```js
const displays = await driver.executeScript('macos: listDisplays', []);
const display = Object.values(displays).find(({isMain}) => isMain);
// pixel is a position on the image returned by the Get Screenshot endpoint
const point = {
  x: display.rect.x + pixel.x / display.scale,
  y: display.rect.y + pixel.y / display.scale,
};
```

The standard Get Screenshot endpoint captures the main display. To work with another display, take
its screenshot with [`macos: screenshots`](../reference/execute-methods.md#macos-screenshots) and use
the `rect` and `scale` of the same display identifier.

A pixel position on an element screenshot is relative to the element, so add the converted offset to
the location of the element instead of the display `rect`.
