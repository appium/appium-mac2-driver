---
title: Element Attributes
---

The Mac2 driver supports various native and custom element attributes.

## `amHasKeyboardInputFocus`

> Example: `true`

This attribute is equivalent to [`focused`](#focused), but unlike the latter, it can be used to
locate WKWebView elements using [predicate string](./locator-strategies.md#predicate-string) and
[class chain](./locator-strategies.md#class-chain) locators.

This attribute is not included in the default page source and therefore cannot be used in element
lookups using [XPath](./locator-strategies.md#xpath), but it can be retrieved using
[the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

## `amIdentifier`

> Example: `my-dom-id`

This attribute is equivalent to [`identifier`](#identifier), but unlike the latter, it can be used
to locate WKWebView elements using [predicate string](./locator-strategies.md#predicate-string) and
[class chain](./locator-strategies.md#class-chain) locators.

This attribute is not included in the default page source and therefore cannot be used in element
lookups using [XPath](./locator-strategies.md#xpath), but it can be retrieved using
[the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

In order to expose this attribute for WKWebView elements, the [`useDomIdAsAccessibilityId`](./settings.md#usedomidasaccessibilityid)
setting must be enabled.

## `amRect`

> Example: `{"x": 0,"y": 0,"width": 100,"height": 100}`

This attribute is equivalent to [`frame`](#frame), but unlike the latter, it can be used to locate
WKWebView elements using [predicate string](./locator-strategies.md#predicate-string) and
[class chain](./locator-strategies.md#class-chain) locators. Such lookups also support nested paths
(e.g. `amRect.x`).

This attribute is not included in the default page source and therefore cannot be used in element
lookups using [XPath](./locator-strategies.md#xpath), but it can be retrieved using
[the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

## `amText`

> Example: `my text`

This attribute reflects the first non-empty value out of the element's [`value`](#value), [`label`](#label), [`placeholderValue`](#placeholdervalue) and [`title`](#title) attributes, in that order. Can be an
empty string if all of the aforementioned attributes are empty.

This attribute is not included in the default page source and therefore cannot be used in element
lookups using [XPath](./locator-strategies.md#xpath), but it can be retrieved using
[the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

Can be used to locate WKWebView elements using [predicate string](./locator-strategies.md#predicate-string)
and [class chain](./locator-strategies.md#class-chain) locators.

## `amType`

> Example: `XCUIElementTypeButton`

This attribute is similar to [`elementType`](#elementtype), but unlike the latter, it reflects the
string value of the type (e.g. `XCUIElementTypeButton`), and can be used to locate WKWebView
elements using [predicate string](./locator-strategies.md#predicate-string) and
[class chain](./locator-strategies.md#class-chain) locators.

This attribute is not included in the default page source and therefore cannot be used in element
lookups using [XPath](./locator-strategies.md#xpath), but it can be retrieved using
[the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

## `elementType`

> Example: `2`

Integer value of the element type. Corresponds to the element's XCTest [`elementType`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/elementtype)
integer-encoded value.

## `enabled`

> Example: `false`

Whether the element is enabled. Corresponds to the element's XCTest [`enabled`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/isenabled)
value.

## `focused`

> Example: `true`

Whether the element is focused. Corresponds to the element's XCTest [`hasFocus`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/hasfocus)
value.

This attribute is not included in the default page source and therefore cannot be used in element
lookups using [XPath](./locator-strategies.md#xpath), but it can be retrieved using
[the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

## `frame`

> Example: `{"x": 0,"y": 0,"width": 100,"height": 100}`

Bounds of the element's frame as a combination of its top-left corner point, plus its width and
height. Corresponds to the element's XCTest [`frame`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/frame)
value.

This attribute is not included in the default page source and therefore cannot be used in element
lookups using [XPath](./locator-strategies.md#xpath), but each of its constituent properties is
included as its own attribute ([`x`](#x), [`y`](#y), [`width`](#width) and [`height`](#height)).
The full `frame` attribute can still be retrieved using [the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

## `height`

> Example: `100`

Matches the `height` property of [`frame`](#frame). Cannot be retrieved using [the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

This attribute is supported in element lookups using [XPath](./locator-strategies.md#xpath), but
not [predicate string](./locator-strategies.md#predicate-string) or [class chain](./locator-strategies.md#class-chain)
- use [`amRect.height`](#amrect) instead.

## `hittable`

> Example: `true`

Whether the element is hittable. Corresponds to the element's XCTest [`isHittable`](https://developer.apple.com/documentation/xcuiautomation/xcuielement/ishittable)
value.

This attribute is not included in the default page source and therefore cannot be used in element
lookups using [XPath](./locator-strategies.md#xpath), but it can be retrieved using
[the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

## `identifier`

> Example: `identifier`

Accessibility identifier of the element. Corresponds to the element's XCTest [`identifier`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/identifier)
value. Can be empty.

In order to expose this attribute for WKWebView elements, the [`useDomIdAsAccessibilityId`](./settings.md#usedomidasaccessibilityid)
setting must be enabled.

## `label`

> Examples: `my label`

The element's label. Corresponds to the element's XCTest [`label`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/label)
value. Can be empty.

## `placeholderValue`

> Example: `my placeholder`

The placeholder value of the element. Corresponds to the element's XCTest [`placeholderValue`](https://developer.apple.com/documentation/xctest/xcuielementattributes/placeholdervalue)
value.

## `selected`

> Example: `false`

Whether the element is selected. Corresponds to the element's XCTest [`selected`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/isselected)
value.

## `title`

> Examples: `my title`

The element's title. Corresponds to the element's XCTest [`title`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/title)
value. Can be empty.

## `value`

> Example: `1.5`

Corresponds to the element's XCTest [`value`](https://developer.apple.com/documentation/xcuiautomation/xcuielementattributes/value)
value.

The value of this attribute depend on the actual element type. For example, for text fields this
could be their text contents, for sliders this could be the float position value, while for
switches this could be either `1` or `0`.

## `width`

> Example: `100`

Matches the `width` property of [`frame`](#frame). Cannot be retrieved using [the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

This attribute is supported in element lookups using [XPath](./locator-strategies.md#xpath), but
not [predicate string](./locator-strategies.md#predicate-string) or [class chain](./locator-strategies.md#class-chain)
- use [`amRect.width`](#amrect) instead.

## `x`

> Example: `0`

Matches the `x` property of [`frame`](#frame). Cannot be retrieved using [the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

This attribute is supported in element lookups using [XPath](./locator-strategies.md#xpath), but
not [predicate string](./locator-strategies.md#predicate-string) or [class chain](./locator-strategies.md#class-chain)
- use [`amRect.x`](#amrect) instead.

## `y`

> Example: `0`

Matches the `y` property of [`frame`](#frame). Cannot be retrieved using [the standard Get Element Attribute endpoint](https://appium.io/docs/en/latest/reference/api/webdriver/#getattribute).

This attribute is supported in element lookups using [XPath](./locator-strategies.md#xpath), but
not [predicate string](./locator-strategies.md#predicate-string) or [class chain](./locator-strategies.md#class-chain)
- use [`amRect.y`](#amrect) instead.
