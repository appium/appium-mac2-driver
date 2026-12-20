---
title: Coordinates and Screenshots
---

Certain endpoints and execute methods of the Mac2 driver may use different units for specifying
screen coordinates. This guide aims to explain the differences.

!!! note

    The contents of this guide are only relevant in the `NATIVE_APP` context. In a [web view context](./hybrid.md),
    ChromeDriver handles the standard endpoints, such as screenshots, element rectangles and W3C
    Actions, which use web page coordinates. However, `macos:` execute methods continue to use
    native coordinates, so the conversions below cannot apply.

## Units

The driver uses two different units for screen coordinates: points and pixels.

### Points

Point values are accepted and returned in almost all relevant endpoints and execute methods supported by
the driver:

* Element positions
* `x` and `y` values in W3C Actions
* `x` and `y` values in [Gesture execute methods](../reference/execute-methods.md#gestures)
* `rect` value in [`macos: listDisplays`](../reference/execute-methods.md#macos-listdisplays)
* `rect` value in [`macos: listWindows`](../reference/execute-methods.md#macos-listwindows)

### Pixels

Pixel values map to the physical pixels of a device screen. They are used only in a few endpoints
and execute methods:

* Dimensions returned by the Get Screenshot/Get Element Screenshot endpoints
* Dimensions returned by the [`macos: screenshots`](../reference/execute-methods.md#macos-screenshots)
  execute method
* `deltaX` and `deltaY` values in [W3C wheel actions](./w3c-action-recipes.md#scrolling)
* `deltaX` and `deltaY` values in [`macos: scroll`](../reference/execute-methods.md#macos-scroll)

### Conversion

Pixel values can be converted to point values by scaling them down by the display scale factor:

```
pointCoordinate = pointOriginCoordinate + pixelCoordinate / displayScaleFactor 
```

The origin coordinate is usually relative to the top-left corner of either the display or element.
For displays, it is included in the `rect` property of [`macos: listDisplays`](../reference/execute-methods.md#macos-listdisplays).

The display scale factor is included as the `scale` property of `macos: listDisplays`.

## Point Origins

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

### Window As Element

A `windowId` returned by [`macos: listWindows`](../reference/execute-methods.md#macos-listwindows)
can also be used as `elementId` in various gestures, in which case `x` and `y` are considered to be
offsets from the window's top-left corner.

Note that a gesture is delivered to whatever is on top at the resulting screen position, which may
not belong to the specified window. Make sure the window is not covered, for example by calling
[`macos: activateApp`](../reference/execute-methods.md#macos-activateapp) first.
