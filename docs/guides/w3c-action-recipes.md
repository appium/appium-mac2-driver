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

When multiple sources emit input, Mac2 sends one native input path per XCTest record.
On macOS, XCTest can report success while delivering only the first input path in a record.
Within a tick, Mac2 sends keys before scrolls and mouse moves longer than 2 ms.
For example, a key sharing a tick with a 500 ms drag is sent before the drag starts,
even if the mouse source comes first. Keys keep their relative order and never cross
a mouse button press, release, or immediate move (2 ms or less). To type after the
drag finishes, put the key in the next tick.

Mac2 combines compatible mouse actions as described under [Scrolling](#scrolling).
Other moves and scrolls run in source order. The next tick waits for all
input and any remaining pause time. Mac2 rejects requests whose combined motion time,
including scroll setup, would exceed the 300-second command budget. Pauses that overlap
those actions count only for the extra time they add.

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

Supply `x` and `y` together as JSON integers. A viewport move requires both coordinates.
With `origin: "pointer"`, negative offsets move left or up from the preceding position.
For `pointerDown` and `pointerUp`, use `button` values `0` (left), `1` (middle), or `2` (right).
Omitting `button` selects the left button. Mac2 rejects unsupported values before sending input.

When specified, `pointerMove.duration` must be a non-negative JSON integer in milliseconds.
A `pointerMove` without a `duration` uses the longest explicit duration among pauses, moves and scrolls in the same tick.
Mac2 ignores extra `duration` fields on button presses and releases. To hold a button, insert a pause between `pointerDown` and `pointerUp`.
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

Use a `key` input source. Send one or more `keyDown` events for a key and release it with `keyUp`.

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

Mac2 types regular keys on `keyDown`, including when a `pointer` or `wheel` source shares
the request. Each repeated `keyDown` types the key again. A single `keyUp` releases it.
For example, `Shift↓ a↓ Shift↑ a↑` types `A` because Shift was down when the letter was pressed.
If a click changes focus, put `keyDown` in a tick after the click to type into the new field.

Use a single keyboard source, optionally with `none` sources, to hold modifiers between
events. In mixed requests, XCTest can handle modifiers less reliably across multiple keys.
Mac2 applies modifiers to individual ASCII and special keys without holding them across
mouse events. Mac2 normalizes non-ASCII text to NFC before sending it to XCTest.
For example, an `e` followed by a combining acute accent in one key value is sent as `é`.
XCTest enters this text without applying modifier flags.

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
long as the longest item of its tick. Normally XCTest spends an extra 200 ms moving the
cursor to the target and letting it settle.

Mac2 can share work between adjacent actions within the same tick:

- A horizontal scroll and a vertical scroll at the same viewport coordinates start
  together. The shorter axis stops first. For example, a 500 ms horizontal scroll of
  120 pixels and a 200 ms vertical scroll of 80 pixels move 48 pixels horizontally and
  80 vertically in the first 200 ms. The remaining 72 horizontal pixels take 300 ms.
  Mac2 resolves omitted durations before splitting the deltas.
- If a split would require a phase shorter than 2 ms or leave no whole pixels for
  one part of the longer axis, the two scrolls run separately. Scrolls with element
  origins or overlapping axes also stay separate. Opposite deltas are both delivered.
- Different viewport positions use the same macOS cursor in source order. When the
  first tick starts with two scrolls at different viewport positions, Mac2 allows
  120 ms to position the cursor for the first scroll. Each change of target between
  adjacent scrolls takes 300 ms for positioning because macOS can still route
  events to the previous target. Later ticks keep the normal 200 ms initial setup.
- When the first tick starts with a `pointerMove` and a viewport scroll at a different
  position, Mac2 positions the cursor for the scroll in 120 ms. The next pointer
  action still uses the destination of the `pointerMove` as its reference.
- An initial `pointerMove` followed by a scroll at its destination supplies the positioning
  move. Scrolling starts at least 200 ms after the move starts and at least 100 ms after
  it ends. Later pointer moves, including drags, keep their own paths.

Put the two axes in separate ticks if the app needs to receive them in sequence.

Wheel actions can be combined with `pointer` sources, but not with held `key` modifiers. In
`scroll`-only requests, the position of an `origin` element is resolved when its scroll starts, so
a scroll can target an element moved by the previous ones. In combinations with a `pointer` source,
all the positions are instead calculated upfront.
