---
title: Class Chain Locator Strategy
---

The Mac2 driver supports element lookup using the [class chain locator strategy](../reference/locator-strategies.md#class-chain).
Like the [predicate string strategy](../reference/locator-strategies.md#predicate-string), it is
also powered by XCTest and is much faster than XPath.

Class chains can be used to find elements using their own properties, as well as those of other
elements, such as parents, siblings and/or children. The strategy aims to fit the majority of
usecases where an XPath would otherwise be the only option.

The strategy can be referenced using the name `class chain` (or `-ios class chain` for clients that
do not support the former name).

!!! tip

    Use [predicate string](./predicate.md) locators for elements that can be identified only by
    their own attributes. Class chain is the right choice when the element can be found only
    in relation to other elements, like its parent, descendants or siblings.

## General Syntax

The class chain is a layer over Apple's [`XCUIElementQuery`](https://developer.apple.com/documentation/xctest/xcuielementquery)
lookup calls with some additional features, and takes a form similar to a standard XPath. However,
unlike XPaths, class chains do not require retrieving the full application page source, resulting
in greater performance.

The general syntax rules are as follows:

* A class chain selector consists of one or more _steps_, separated by a forward slash (`/`)
* Each step matches against the children of all elements found in the previous step
* Each step must specify the type of element to match against
* Each step can optionally narrow down the selection using a positional index and/or predicate
  (using [the predicate string selector syntax](./predicate.md#general-syntax))
* Each step can optionally begin with an axis indicator to specify traversal across ancestors or
  siblings, as opposed to children

Here are a few simple examples with their equivalent XPaths:

|Class chain|XPath equivalent|
|---|---|
|`XCUIElementTypeWindow`|`/*/XCUIElementTypeWindow`|
|`**/XCUIElementTypeWindow`|`//XCUIElementTypeWindow`|
|``**/XCUIElementTypeWindow[`label == 'hello'`]``|`//XCUIElementTypeWindow[@label = 'hello']`|
|``**/XCUIElementTypeWindow[2]``|`(//XCUIElementTypeWindow)[2]`|

## Step Basics

Every step must specify the type of element to match against. This type must match the string form
of a supported [`XCUIElementType`](https://developer.apple.com/documentation/xcuiautomation/xcuielement/elementtype)
value, e.g. `XCUIElementTypeButton`.

It is also possible to match against any element type using the asterisk (`*`), which is an alias
for `XCUIElementTypeAny`.

## Children and Descendants

Multiple steps can be separated by `/`. Each next step matches against the _direct children_ of all
elements matched by the previous step. It is also possible to match all _descendants_ instead, by
using the intermediate `**/` step (equivalent to `//` in XPath).

Unlike XPath, the first step in a class chain _cannot_ match the root application element
(`XCUIElementTypeApplication`), but is _relative to it_ instead, thereby only matching against its
children or descendants.

|Class chain|XPath equivalent|
|---|---|
|`XCUIElementTypeWindow/XCUIElementTypeButton`|`/*/XCUIElementTypeWindow/XCUIElementTypeButton`|
|`**/XCUIElementTypeButton`|`//XCUIElementTypeButton`|
|`**/XCUIElementTypeGroup/**/XCUIElementTypeCell`|`//XCUIElementTypeGroup//XCUIElementTypeCell`|
|`**/XCUIElementTypeGroup/*/XCUIElementTypeCell`|`//XCUIElementTypeGroup/*/XCUIElementTypeCell`|

## Positions

A position index can be optionally specified after the element type, in order to select a single
element among the resulting matches. The position must be enclosed in square brackets. Values begin
at `1`, while negative values can also be used to count from the end of the list.

Avoid using positions in intermediate steps, as this decreases lookup performance.

!!! warning

    Unlike XPath, class chain positions match against _the entire preceding chain_, not just the
    previous step. XPath equivalents to such class chains must therefore be enclosed in round
    brackets.

|Class chain|XPath equivalent|
|---|---|
|`**/XCUIElementTypeWindow[2]`|`(//XCUIElementTypeWindow)[2]`|
|`**/XCUIElementTypeWindow[-1]`|`(//XCUIElementTypeWindow)[last()]`|
|`**/XCUIElementTypeGroup/XCUIElementTypeCell[2]`|`(//XCUIElementTypeGroup/XCUIElementTypeCell)[2]`|
|`XCUIElementTypeWindow[2]/*[-2]`|`/*/XCUIElementTypeWindow[2]/*[last() - 1]`|

## Predicates

Predicates can be optionally specified after the element type (but _before_ the position), in
order to further narrow down the selection. They follow the same syntax as
[the predicate string selector](./predicate.md#general-syntax). Both single and compount predicates
are supported, and multiple predicates can also be specified one after another.

Like positions, each predicate must also be enclosed in square brackets, but additionally require a
second pair of enclosing symbols within the brackets, which can be either backticks (`` ` ``) or
dollar signs (`$`):

- ``[`predicate`]`` - the predicate is applied to the matched elements themselves, using the native
  XCTest [`matchingPredicate:`](https://developer.apple.com/documentation/xctest/xcuielementquery/1500471-matchingpredicate?language=objc)
  selector
- `[$predicate$]` - the predicate is applied to all _descendants_ of the matched elements, using
  the native XCTest [`containingPredicate:`](https://developer.apple.com/documentation/xctest/xcuielementquery/1500956-containingpredicate?language=objc)
  selector. An element is selected if at least one of its descendants satisfies the predicate.

If the predicate itself uses backticks or dollar signs, they must be escaped by doubling, but this
is only required for the symbols that match the enclosing pair, e.g. `identifier == 'a$b'` can be
used verbatim as a matching predicate (``[`identifier == 'a$b'`]``), but requires escaping in order
to work as a containing predicate (`[$identifier == 'a$$b'$]`).

A predicate must not be empty, and its text is never used as a format string, so it must not
contain format specifiers like `%@`.

|Class chain|XPath equivalent|
|---|---|
|``**/XCUIElementTypeButton[`value == 'OK'`]``|`//XCUIElementTypeButton[@value='OK']`|
|``**/*[`value == 'OK' AND label CONTAINS 'done'`]``|`//*[@value='OK' and contains(@label, 'done')]`|
|``**/*[`value == 'OK'`][`label CONTAINS 'done'`]``|`//*[@value='OK' and contains(@label, 'done')]`|
|``**/XCUIElementTypeCell[$value == 'OK'$]``|`//XCUIElementTypeCell[.//*[@value='OK']]`|
|``**/*[`identifier BEGINSWITH 'A'`][-1]``|`(//*[starts-with(@identifier, 'A')])[last()]`|

## Axis Steps

!!! info "Availability"

    Axis steps are available since driver version 5.1.0. Older versions fail such locators
    with a parse error.

Axis steps select elements relative to the elements matched by the previous step in a direction
other than "down". They replace the XPath axes, which are the most common reason to use the
much slower XPath strategy.

|Step|Selects|XPath alternative|
|---|---|---|
|`..`|the parent|`..` or `parent::*`|
|`^XCUIElementTypeWindow`|all ancestors of the given type|`ancestor::XCUIElementTypeWindow`|
|`>XCUIElementTypeButton`|all following siblings of the given type|`following-sibling::XCUIElementTypeButton`|
|`<XCUIElementTypeButton`|all preceding siblings of the given type|`preceding-sibling::XCUIElementTypeButton`|
|`~XCUIElementTypeButton`|all siblings of the given type, except the matched element itself|`preceding-sibling::XCUIElementTypeButton | following-sibling::XCUIElementTypeButton`|

Axis steps accept `*`, predicates and positions, the same way as regular steps. `..` is the
exception: it has neither a type nor a position, but may have predicates.

### Examples

The button right before the "OK" button:

=== "Class Chain"

    ```java
    // java
    driver.findElement(AppiumBy.iOSClassChain(
        "**/XCUIElementTypeButton[`identifier == 'OK'`]/<XCUIElementTypeButton[1]"));
    ```

=== "XPath"

    ```java
    // java
    driver.findElement(AppiumBy.xpath(
        "//XCUIElementTypeButton[@identifier='OK']/preceding-sibling::XCUIElementTypeButton[1]"));
    ```

The window containing the "OK" button:

=== "Class Chain"

    ```java
    // java
    driver.findElement(AppiumBy.iOSClassChain(
        "**/XCUIElementTypeButton[`identifier == 'OK'`]/^XCUIElementTypeWindow"));
    ```

=== "XPath"

    ```java
    // java
    driver.findElement(AppiumBy.xpath(
        "//XCUIElementTypeButton[@identifier='OK']/ancestor::XCUIElementTypeWindow"));
    ```

All buttons next to the "OK" button, which are children of the same parent:

=== "Class Chain"

    ```java
    // java
    driver.findElements(AppiumBy.iOSClassChain(
        "**/XCUIElementTypeButton[`identifier == 'OK'`]/~XCUIElementTypeButton"));
    ```

=== "XPath"

    ```java
    // java
    driver.findElements(AppiumBy.xpath(
        "//XCUIElementTypeButton[@identifier='OK']/preceding-sibling::XCUIElementTypeButton"
        + " | //XCUIElementTypeButton[@identifier='OK']/following-sibling::XCUIElementTypeButton"));
    ```

The text field, which is next to the label "Email", found through the parent:

=== "Class Chain"

    ```java
    // java
    driver.findElement(AppiumBy.iOSClassChain(
        "**/XCUIElementTypeStaticText[`label == 'Email'`]/../XCUIElementTypeTextField"));
    ```

=== "XPath"

    ```java
    // java
    driver.findElement(AppiumBy.xpath(
        "//XCUIElementTypeStaticText[@label='Email']/../XCUIElementTypeTextField"));
    ```

The sheet containing the "OK" button, using a predicate on the parent:

=== "Class Chain"

    ```java
    // java
    driver.findElement(AppiumBy.iOSClassChain(
        "**/XCUIElementTypeButton[`identifier == 'OK'`]/..[`amType == 'XCUIElementTypeSheet'`]"));
    ```

=== "XPath"

    ```java
    // java
    driver.findElement(AppiumBy.xpath(
        "//XCUIElementTypeButton[@identifier='OK']/parent::XCUIElementTypeSheet"));
    ```

### Positions on Axes

Positions count along the axis, as they do for XPath axes: from the nearest element for `^`
and `<`, in document order for `>` and `~`, and from the other end if negative.

|Class chain|Selects|XPath alternative|
|---|---|---|
|`^XCUIElementTypeGroup[1]`|the closest ancestor of the type|`ancestor::XCUIElementTypeGroup[1]`|
|`^*[-1]`|the outermost ancestor, which is the application|`ancestor::*[last()]`|
|`<XCUIElementTypeButton[1]`|the closest preceding button|`preceding-sibling::XCUIElementTypeButton[1]`|
|`>XCUIElementTypeButton[-1]`|the last following button|`following-sibling::XCUIElementTypeButton[last()]`|

### Rules

- An axis step may follow any step, and may also start the chain, in which case it is relative
  to the element the search is made from, for example when finding an element within another element.
- An axis step cannot directly follow `**/`, but `**/` may follow an axis step:
  `XCUIElementTypeButton/../**/XCUIElementTypeImage`.
- As for the other steps, a position selects among the matches of the whole step. If the previous step
  matches several elements, then the matches of `>` and `~` for all of them are merged in the document order
  before the position is applied, while the matches of `^` and `<` stay in the order of the axis, with
  duplicates removed. XPath applies the position for each element separately.
- The matches of a chain containing axis steps are always returned in the document order, same as for XPath.
- Axes may leave the subtree of the element the search is made from, as long as the element belongs
  to the application. Such chains are evaluated on the accessibility snapshot of the whole application,
  because `XCUIElementQuery` has no parent or sibling axes. Chains without axis steps are still
  resolved by native queries. Such a lookup takes about one snapshot of the application, which
  made it around 2x faster than the equivalent XPath in measurements on several apps.

## Strict Syntax

- A position is an integer that is not zero, written with ASCII digits.
- A class name directly after `**` is an error: use `**/XCUIElementTypeButton`, not `**XCUIElementTypeButton`.
- An empty query is an error.

## More Information

- [Locator Strategies](../reference/locator-strategies.md) — overview of all strategies and their performance
- [Predicate Locator Strategy](./predicate.md) — how to write the predicates used in class chains
- [Element Attributes](../reference/element-attributes.md) — element attributes available in predicates
