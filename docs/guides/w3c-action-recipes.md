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

    * Only the `mouse` pointing device type (`pointerType`) is supported

## Synchronizing input sources

Use a `none` source to control timing without sending input. It accepts only `pause` actions.
For all sources, specify pause durations as non-negative JSON integers in milliseconds.
An omitted duration or a zero keeps the source aligned with the other actions in the same tick.
When several sources pause together, the longest pause determines how long they wait.

This example holds the left mouse button for 250 ms. The second pause shares a tick with
`pointerDown`, so `pointerUp` waits for it to finish.

```json
[
  {"type": "pointer", "id": "mouse", "actions": [
    {"type": "pointerMove", "x": 100, "y": 100},
    {"type": "pointerDown", "button": 0},
    {"type": "pointerUp", "button": 0}
  ]},
  {"type": "none", "id": "clock", "actions": [
    {"type": "pause"},
    {"type": "pause", "duration": 250}
  ]}
]
```

## Pointer Gestures

A mouse sequence can start or end with pauses, or contain only pauses. A leading pause
does not set a cursor position. Use a viewport or element origin for the first move.

When specified, `pointerMove.duration` must be a non-negative JSON integer in milliseconds.
A `pointerMove` without a `duration` uses the longest explicit duration in the same tick.
Set `duration` to `0` to request the fastest move even if another source pauses.
XCTest requires moves to last more than 1 ms, so Mac2 uses a minimum of 2 ms.

Here is a short list of examples for the most common macOS pointer gestures (using the `pointer`
input source):

### Click

```json
[
  {"type": "pointerMove", "duration": 10, "x": 100, "y": 100},
  {"type": "pointerDown", "button": 0},
  {"type": "pause", "duration": 100},
  {"type": "pointerUp", "button": 0}
]
```

The click duration should be 0-125 ms.

### Right Click

```json
[
  {"type": "pointerMove", "duration": 10, "x": 100, "y": 100},
  {"type": "pointerDown", "button": 2},
  {"type": "pointerUp", "button": 2}
]
```

The click duration should be 0-125 ms.

### Double Click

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

### Drag & Drop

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

### Hover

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

Key presses require using the `key` input source. Each key press requires two events: a `keyDown`
event, followed by a `keyUp` event.

The following values are supported as key modifiers:

|Modifier|Key value|
|---|---|
|Control|`\uE009`|
|Shift|`\uE008`|
|Option|`\uE00A`|
|Command|`\uE03D`|

The `NULL` key (`\uE000`) can also be used to release all pressed modifiers.

As an example, the following snippet sends the `Control+d -> Control+e` key combinations:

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

A `keyUp` event for a key that is not pressed is rejected, and every pressed key must be released
at the end. The only exception is a modifier released by the `NULL` key: `Shift↓ NULL↓ NULL↑ Shift↑`
is valid, as the trailing `keyUp` of Shift is still accepted.

It is recommended to specify key presses in a standalone action instead of combining them with a
`pointer` source in the same request. While combining sources is supported, this slightly changes
the action behavior and may result in key modifiers not being reliably kept pressed between the
keys:

* In `key`-only requests, regular keys are typed when their `keyDown` event is processed.
  In combinations with a `pointer` source, regular keys are typed when their `keyUp` event is
  processed instead.
* In `key`-only requests, repeated `keyDown` events for the same key trigger a repeated press, and
  a single `keyUp` releases all of them. In combinations with a `pointer` source, every `keyDown`
  must have a matching `keyUp`. This means that sequencces like `a↓ a↓ a↑` are only accepted in
  standalone action requests.

## Scrolling

Scrolling requires using the `wheel` input source. Each scroll requires a `scroll` event with the
required `x`, `y`, `deltaX` and `deltaY` values, and the optional `origin` and `duration` values.

Within each event, the wheel is moved by `deltaX`/`deltaY` at the `x`/`y` position:

```json
[
  {"type": "scroll", "x": 300, "y": 300, "deltaX": 0, "deltaY": -200, "duration": 200},
  {"type": "pause", "duration": 100},
  {"type": "scroll", "x": 300, "y": 300, "deltaX": 50, "deltaY": 0, "duration": 200}
]
```

The position is relative to the viewport by default, or to the center of the `origin` element if
one is given. The `pointer` origin is not supported.

The deltas are measured in pixels and follow W3C: a positive `deltaY` value scrolls down, and a
positive `deltaX` value scrolls to the right, regardless of the configured macOS scrolling
behavior. Note that the [`macos: scroll`](../reference/execute-methods.md#macos-scroll) execute
method uses the raw XCTest deltas instead, where the directions are opposite.

Duration values must be non-negative integers. A `scroll` without a `duration` lasts as
long as the longest item of its tick. In both cases, the full duration of the action is increased
by an extra 200ms, which is the time it takes to move the macOS cursor to the specified `x`/`y`
position.

Wheel actions can be combined with `pointer` sources, but not with held `key` modifiers. In
`scroll`-only requests, the position of an `origin` element is resolved when its scroll starts, so
a scroll can target an element moved by the previous ones. In combinations with a `pointer` source,
all the positions are instead calculated upfront.
