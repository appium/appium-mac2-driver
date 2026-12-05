---
title: W3C Action Recipes
---

While the Mac2 driver includes various [execute methods](../reference/execute-methods.md) to invoke
different click, tap and swipe-related gestures, [standard W3C WebDriver Actions](https://w3c.github.io/webdriver/#actions)
can provide much greater flexibility and allow gestures of virtually any complexity.

At the same time, different platforms (including macOS) have their own specifications for how a
gesture must be constructed in order to be actually recognized by the operating system.

!!! warning

    The Mac2 driver only has partial support for W3C Actions:

    * Only the `pointer`, `key` and `wheel` input sources are supported
    * Only the `mouse` pointing device type (`pointerType`) is supported

Here is a short list of examples for the most common macOS pointer gestures:

## Click

```json
[
  {"type": "pointerMove", "duration": 10, "x": 100, "y": 100},
  {"type": "pointerDown", "button": 0},
  {"type": "pause", "duration": 100},
  {"type": "pointerUp", "button": 0}
]
```

The click duration should be 0-125 ms.

## Right Click

```json
[
  {"type": "pointerMove", "duration": 10, "x": 100, "y": 100},
  {"type": "pointerDown", "button": 2},
  {"type": "pointerUp", "button": 2}
]
```

The click duration should be 0-125 ms.

## Double Click

```json
[
  {"type": "pointerMove", "duration": 10, "x": 100, "y": 100},
  {"type": "pointerDown", "button": 0},
  {"type": "pointerUp", "button": 0},
  {"type": "pause", "duration": 1000},
  {"type": "pointerDown", "button": 0},
  {"type": "pointerUp", "button": 0}
]
```

The duration between the two clicks should be 600-1000 ms.

## Drag & Drop

```json
[
  {"type": "pointerMove", "duration": 10, "x": 100, "y": 100},
  {"type": "pointerDown", "button": 0},
  {"type": "pause", "duration": 600},
  {"type": "pointerMove", "duration": 10, "x": 200, "y": 200},
  {"type": "pointerUp", "button": 0}
]
```

The duration of the second `pointerMove` action determines the drag velocity (longer duration =
smaller velocity).

It is possible to add more `pointerMove` actions before releasing the mouse button to simulate
complex cursor paths. Note that the Mac2 driver limits action durations to 5 minutes.

## Hover

```json
[
  {"type": "pointerMove", "duration": 10, "x": 100, "y": 100},
  {"type": "pointerMove", "duration": 1000, "x": 200, "y": 200}
]
```

This snippet will result in the mouse pointer hovering over the `[100, 100, 200, 200]` area for 1
second.

In general, any `pointerMove` action while the cursor is not depressed (not preceded by a
`pointerDown` action) is treated as a hover gesture, given sufficiently high `duration`.

## Key Presses

Send the `key` input source as a standalone action. Combining it with a `pointer` source in the
same request is supported, but modifiers are not reliably kept pressed between the keys then.

```json
[
  {"type": "keyDown", "value": "\uE009"},
  {"type": "keyDown", "value": "d"},
  {"type": "keyUp", "value": "d"},
  {"type": "pause", "duration": 100},
  {"type": "keyDown", "value": "e"},
  {"type": "keyUp", "value": "e"},
  {"type": "keyUp", "value": "\uE009"}
]
```

This snippet presses the Control key (`\uE009`), types `d` and `e` while it is held, and then
releases it. The supported modifiers are Control (`\uE009`), Shift (`\uE008`), Option (`\uE00A`)
and Command (`\uE03D`). The NULL key (`\uE000`) releases all the pressed modifiers when it goes down.

In key-only requests, every key is either pressed or released. A repeated `keyDown` of a pressed key
is a key repeat, and a single `keyUp` releases the key, so `a↓ a↓ a↑` is valid. A `keyUp` of a key
that is not pressed is rejected, and every pressed key must be released at the end. The only exception
is a modifier released by the NULL key: `Shift↓ NULL↓ NULL↑ Shift↑` is valid, as the trailing `keyUp`
of Shift is still accepted.

In key-only requests, regular keys are typed when their `keyDown` is processed, with the modifiers
pressed at that moment, so `keyDown` of `a` twice types `a` twice. If a `key` source is combined with
a `pointer` source, regular keys are typed when their `keyUp` is processed instead, and every
`keyDown` must have a matching `keyUp`, so a repeated `keyDown` such as `a↓ a↓ a↑` is rejected.

## Scrolling

Use the `wheel` input source to scroll with the mouse wheel. Each `scroll` item moves the wheel
by `deltaX`/`deltaY` at the `x`/`y` position. The position is relative to the viewport by default,
or to the center of the `origin` element if one is given. The `pointer` origin is not supported.
The `x`, `y`, `deltaX` and `deltaY` values are mandatory integers, and an explicit `duration`
must be a non-negative integer. A `scroll` without a `duration` lasts as long as the longest
item of its tick.

```json
[
  {"type": "scroll", "x": 300, "y": 300, "deltaX": 0, "deltaY": -200, "duration": 200},
  {"type": "pause", "duration": 100},
  {"type": "scroll", "x": 300, "y": 300, "deltaX": 50, "deltaY": 0, "duration": 200}
]
```

The deltas are in pixels and follow W3C: positive `deltaY` scrolls down and positive `deltaX` scrolls
right, regardless of the natural scrolling system setting. Note that the [`macos: scroll`](../reference/execute-methods.md#macos-scroll)
execute method uses the raw XCTest deltas instead, where the directions are opposite.

The cursor is moved to the given position before every scroll, which takes 0.2 seconds on top of
the `duration`. The items of all the sources are synchronized by ticks, so the next item of any source
starts only after the scroll of the current tick is over. Pauses, including the trailing ones, delay
the completion of the command.

Wheel actions can be combined with `pointer` sources, but not with held `key` modifiers. The position of
an `origin` element is resolved when its scroll starts, so a scroll can target an element moved by the previous
ones. This does not apply if the wheel is combined with `pointer` sources, as all the positions are
calculated upfront then.
