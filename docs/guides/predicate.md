---
title: Predicate Locator Strategy
---

The Mac2 driver supports element lookup using the [predicate string locator strategy](../reference/locator-strategies.md#predicate-string).
It is powered by XCTest and is much faster than XPath.

Predicate strings can be used to find elements only using one or more of their _own_ properties.
Properties of _other_ elements (parents/siblings/children) cannot be used in such selectors - if
those are required, prefer using the [Class Chain locator strategy](./class-chain.md) instead.

The strategy can be referenced using the name `predicate string` (or `-ios predicate string` for
clients that do not support the former name).

## General Syntax

The syntax of the predicate locator strategy is based on the syntax defined in Apple's [Predicate Programming Guide](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/Predicates/AdditionalChapters/Introduction.html),
though the driver aims to only support a subset of the full syntax.

A single predicate string must therefore consist of three parts:

* Left-hand expression: typically one of the supported [element attributes](../reference/element-attributes.md)
* Right-hand expression: typically one or more possible values for an element attribute
* Operator: how to compare the expressions, e.g., equality, regex match, inclusion, etc.

The order of the two expressions can also be swapped, and multiple predicate strings can also be
combined into a compound predicate.

Here are a few simple examples with XPath equivalents:

* Elements whose `enabled` attribute is `true`:

    === "Predicate String"

        ```
        enabled == true
        ```

    === "XPath"

        ```
        //*[@enabled = 'true']
        ```

* Elements whose `label` attribute contains `yolo`:

    === "Predicate String"

        ```
        label CONTAINS 'yolo'
        ```

    === "XPath"

        ```
        //*[contains(@label, 'yolo')]
        ```

* Elements whose `enabled` attribute is `true` and whose `label` attribute contains `yolo`:

    === "Predicate String"

        ```
        enabled == true AND label CONTAINS 'yolo'
        ```

    === "XPath"

        ```
        //*[@enabled = 'true' and contains(@label, 'yolo')]
        ```

## Expression Rules

### Supported Element Attributes

For native element lookups, all supported [element attributes](../reference/element-attributes.md)
can be used, except for `x`, `y`, `width` and `height`.

For WKWebView web element lookups, several attributes have no native XCTest equivalent, so lookups
based on those attributes must instead use their `am`-prefixed aliases:

|Original attributes|Alias attribute|
|---|---|
|`elementType`|`amType`|
|`identifier`|`amIdentifier`|
|`value`, `label`, `placeholderValue`, `title`|`amText`|
|`focused`|`amHasKeyboardInputFocus`|
|`frame`|`amRect`|

Separately, `amIdentifier` is the only reliable way to match WKWebView web elements using their DOM
id, by enabling the [`useDomIdAsAccessibilityId`](../reference/settings.md#usedomidasaccessibilityid)
setting.

### Value Syntax

The driver supports multiple value types in predicate string expressions:

* Null values
    * `NULL` or `NIL`
* Booleans
    * `FALSE` or `NO`
    * `TRUE` or `YES`
* Numbers
    * Standard integer and fixed-point notation (e.g. `1`, `27`, `2.71828`, `19.75`)
    * Floating point notation with exponential (e.g. `9.2e-5`)
    * Binary digit sequences prefixed with `0b` (e.g. `0b1010`)
    * Octal numbers (3 digits) prefixed with `\` (e.g. `\123`)
    * Octal digit sequences prefixed with `0o` (e.g. `0o337`)
    * Hexadecimal numbers (2 digits) prefixed with `\x` or `\X` (e.g. `\xAB`)
    * Hexadecimal digit sequences prefixed with `0x` (e.g. `0xABCD`)
    * Unicode numbers (4 hex digits) prefixed with `\u` or `\U` (e.g. `\uABCD`)
* Strings
    * Single- or double-quoted strings are equivalent, e.g. (`"text"` is the same as `'text'`)
    * Mixing single and double quotes does _not_ cause them to terminate each other (e.g. `"a'b'c"`
      is equivalent to a space-separated concatenation of `a, 'b', c`)
* Arrays
    * Items must be comma-separated and wrapped with curly braces (e.g. `{ 'comma', 'separated', 'literal', 'array' }`)
* Other
    * `SELF` - references the object being evaluated

## Operator Rules

The driver supports multiple categories of predicate operators.

### Basic Comparisons

* `=` , `==` - the left-hand and right-hand expressions are equal

* `!=` , `<>` - the left-hand and right-hand expressions are not equal

* `>` - the left-hand expression is greater than the right-hand expression

* `<` - the left-hand expression is lesser than the right-hand expression

* `>=` , `=>` - the left-hand expression is greater than or equal to the right-hand expression

* `<=` , `=<` - the left-hand expression is lesser than or equal to the right-hand expression

* `BETWEEN` - the left-hand expression is between, or equal to either of, the values specified in
  the right-hand expression. The right-hand expression must be an array consisting of two items -
  the upper and lower bound (e.g. `1 BETWEEN { 0 , 33 }`).

### String Comparisons

String comparisons are by default case and diacritic sensitive, but this can be changed using a
postfix. The postfix must include both square braces, and contain the `c` character to specify
case insensitivity, and/or the `d` character to specify diacritic insensitivity:

=== "Default"

    `value BEGINSWITH 'bar'`

=== "Case insensitive"

    `value BEGINSWITH[c] 'bar'`

=== "Diacritic insensitive"

    `value BEGINSWITH[d] 'bar'`

=== "Case and diacritic insensitive"

    `value BEGINSWITH[cd] 'bar'`

The following string comparison operators are supported:

* `BEGINSWITH` - the left-hand expression begins with the right-hand expression:

    === "Predicate String"

        ```
        identifier BEGINSWITH '_XCUI:'
        ```

    === "XPath"

        ```
        //*[starts-with(@identifier, '_XCUI:')]
        ```

* `CONTAINS` - the left-hand expression contains the right-hand expression:

    === "Predicate String"

        ```
        label CONTAINS 'opera'
        ```

    === "XPath"

        ```
        //*[contains(@label, 'opera')]
        ```

* `ENDSWITH` - the left-hand expression ends with the right-hand expression:

    === "Predicate String"

        ```
        label ENDSWITH 'opera'
        ```

    === "XPath"

        ```
        //*[ends-with(@label, 'opera')]
        ```

* `LIKE` - the left hand expression equals the right-hand expression using a limited
  regex-style comparison - `?` and `*` are allowed as wildcard characters, where `?` matches 1
  character and `*` matches 0 or more characters:

    === "Predicate String"

        ```
        label LIKE '*Total: $*'
        ```

    === "XPath"

        ```
        //*[matches(@label, '.*Total: $.*')]
        ```

* `MATCHES` - the left hand expression equals the right hand expression using a regex-style
  comparison according to ICU v3 (for more details see the ICU User Guide for
  [Regular Expressions](https://unicode-org.github.io/icu/userguide/strings/regexp.html)):

    === "Predicate String"

        ```
        value MATCHES '.*of [1-9]'
        ```

    === "XPath"

        ```
        //*[matches(@value, '.*of [1-9]')]
        ```

### Aggregate Operations

* `IN` - equivalent to an SQL `IN` operation, the left-hand side must appear in the collection
  specified by the right-hand side (e.g. `identifier IN { 'Ben', 'Melissa', 'Matthew' }`).
  The collection may be an array, set, or dictionary (for a dictionary, its values are used).

## Compound Predicate Rules

Compound predicates are created by combining two or more predicates using one of the following
operators:

* `AND` or `&&` - logical AND

* `OR` or `||` - logical OR

* `NOT` or `!` - logical NOT

The following keywords can also be used to substitute any predicate:

* `TRUEPREDICATE` - a predicate that always evaluates to `TRUE`

* `FALSEPREDICATE` - a predicate that always evaluates to `FALSE`

## Reserved Keywords

The following keywords are reserved:

`AND, OR, IN, NOT, ALL, ANY, SOME, NONE, LIKE, CASEINSENSITIVE, CI, MATCHES, CONTAINS, BEGINSWITH,
ENDSWITH, BETWEEN, NULL, NIL, SELF, TRUE, YES, FALSE, NO, FIRST, LAST, SIZE, ANYKEY, SUBQUERY,
CAST, TRUEPREDICATE, FALSEPREDICATE`

In order to use any of these keywords as a user identifier, they must be escaped using a hash
(`#`), e.g. `#CONTAINS`.
