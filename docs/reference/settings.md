---
title: Settings
---

The Mac2 driver exposes various settings through Appium's [Settings API](https://appium.io/docs/en/latest/guides/settings/).

## `boundElementsByIndex`

| Type | Default |
| -- | -- |
| `boolean` | `false` |

Whether to look up elements using [`allElementsBoundByIndex`](https://developer.apple.com/documentation/xcuiautomation/xcuielementquery/allelementsboundbyindex),
as opposed to the default approach using [`allElementsBoundByAccessibilityElement`](https://developer.apple.com/documentation/xcuiautomation/xcuielementquery/allelementsboundbyaccessibilityelement).
[This Stack Overflow topic](https://stackoverflow.com/questions/49307513/meaning-of-allelementsboundbyaccessibilityelement)
explains the difference.

This setting may help as a workaround for stale element reference errors containing
`Identity Binding` text in their descriptions.

## `elementsCacheOverflowPolicy`

| Type | Default |
| -- | -- |
| `string` | `truncate` |

The behavior of an element find request if it returns more matches than the size of the elements cache (`1024`).
Supported values are:

- `truncate`: log a warning to the WebDriverAgent log and return only the first matches that fit the cache,
  so every returned element can be used.
- `throw`: fail the find with `invalid argument`, naming the match count, the cache limit and this setting.

Any other value is rejected with an `invalid argument` error.

## `fetchFullText`

| Type | Default |
| -- | -- |
| `boolean` | `false` |

Whether to fetch the full element text payload, as opposed to the default approach of fetching
only the first 512 characters.

The default approach is based on XCTest's standard snapshotting mechanism, which is known to cut
off long payloads for performance reasons. Enabling this setting switches to a custom snapshotting
mechanism, which is slower, but retrieves the full payload. The value can then be obtained using
standard W3C APIs like [Get Element Attribute](https://www.w3.org/TR/webdriver1/#get-element-attribute)
or [Get Element Text](https://www.w3.org/TR/webdriver1/#dfn-get-element-text).

## `useDefaultUiInterruptionsHandling`

| Type | Default |
| -- | -- |
| `boolean` | `true` |

Whether to use the standard XCTest UI interruption handler, as opposed to disabling it for the
[Application Under Test](../guides/app-under-test.md).

Turning this off may be useful for scenarios that interact with the interrupting element itself,
instead of having its view be implicitly closed. Refer to [this WWDC presentation](https://developer.apple.com/videos/play/wwdc2020/10220/)
to learn more about handling UI interruptions.

## `useDomIdAsAccessibilityId`

| Type | Default |
| -- | -- |
| `boolean` | `false` |

Whether to expose the DOM identifier of `WKWebView` web elements as their
[`identifier`](./element-attributes.md#identifier)/[`amIdentifier`](./element-attributes.md#amidentifier)
attribute, enabling its usage in different locator strategies.

The use of this setting requires additional accessibility permissions - refer to the
[Accessibility Permission](../guides/accessibility-permission.md) guide.

This setting only affects elements whose native identifier (`AXIdentifier`) is empty, in which case
the driver attempts to read their web element identifier (`AXDOMIdentifier`). Since this incurs an
extra performance cost, the setting is disabled by default.

Note that WebKit builds a web view's accessibility subtree lazily, so the very first lookup after a
page load may require a retry, or a page source request, before the web content is present.
