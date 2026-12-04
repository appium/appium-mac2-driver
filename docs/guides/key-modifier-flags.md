---
hide:
  - toc

title: Key Modifier Flags
---

The Mac2 driver supports key modifiers in several [execute methods](../reference/execute-methods.md):

* [`macos: keys`](../reference/execute-methods.md#macos-keys): via the `modifierFlags` property on
  each key descriptor
* All [gesture-related execute methods](../reference/execute-methods.md#gestures): via the
  `keyModifierFlags` parameter

The value of a key modifier must be an integer that combines the values of one or more key modifier
flags, as defined in XCTest's [`XCUIKeyModifierFlags`](https://developer.apple.com/documentation/xcuiautomation/xcuielement/keymodifierflags):

```objectivec
XCUIKeyModifierCapsLock = (1UL << 0),
XCUIKeyModifierShift    = (1UL << 1),
XCUIKeyModifierControl  = (1UL << 2),
XCUIKeyModifierOption   = (1UL << 3),
XCUIKeyModifierCommand  = (1UL << 4),
XCUIKeyModifierFunction = (1UL << 5),
```

This means that individual modifier keys can be specified using the following values:

| Key | Bitwise value | Integer value |
| --- |  --- | --- |
| Caps Lock |  `1` | `1` |
| Shift | `(1 << 1)` | `2` |
| Control | `(1 << 2)` | `4` |
| Option | `(1 << 3)` | `8` |
| Command | `(1 << 4)` | `16` |
| Function | `(1 << 5)` | `32` |

It is also possible to combine multiple modifier keys. Bitwise values should be combined with the
OR (`|`) operator, whereas integer values can be summed together, for example:

| Key combination | Bitwise value | Integer value |
| --- |  --- | --- |
| Control + Shift |  `(1 << 1) | (1 << 2)` | `6` |
| Control + Option + Command | `(1 << 2) | (1 << 3) | (1 << 4)` | `28` |

!!! note
    Arrow-key shortcuts handled by the system only match if the _Function_ modifier is set, like on
    a real keyboard. For example, the _Control+UpArrow_ (Mission Control) shortcut requires the
    modifier key to be set to `(1 << 2) | (1 << 5)` or `36`.
