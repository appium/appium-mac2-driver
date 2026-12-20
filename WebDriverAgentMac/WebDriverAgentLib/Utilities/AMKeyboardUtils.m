/*
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * See the NOTICE file distributed with this work for additional
 * information regarding copyright ownership.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#import "AMKeyboardUtils.h"

static NSString *const KEY_NAME_PREFIX = @"XCUIKeyboardKey";
static NSString *const KEY_NAMES_DOC_URL =
  @"https://appium.github.io/appium-mac2-driver/latest/reference/execute-methods/#key-aliases";

static NSDictionary<NSString *, NSString *> *keysMapping;
static NSDictionary<NSString *, NSString *> *aliasesMapping;

static void AMInitKeyMappings(void)
{
  static dispatch_once_t onceKeys;
  dispatch_once(&onceKeys, ^{
    keysMapping = @{
      @"XCUIKeyboardKeyDelete": XCUIKeyboardKeyDelete,
      @"XCUIKeyboardKeyReturn": XCUIKeyboardKeyReturn,
      @"XCUIKeyboardKeyEnter": XCUIKeyboardKeyEnter,
      @"XCUIKeyboardKeyTab": XCUIKeyboardKeyTab,
      @"XCUIKeyboardKeySpace": XCUIKeyboardKeySpace,
      @"XCUIKeyboardKeyEscape": XCUIKeyboardKeyEscape,

      @"XCUIKeyboardKeyUpArrow": XCUIKeyboardKeyUpArrow,
      @"XCUIKeyboardKeyDownArrow": XCUIKeyboardKeyDownArrow,
      @"XCUIKeyboardKeyLeftArrow": XCUIKeyboardKeyLeftArrow,
      @"XCUIKeyboardKeyRightArrow": XCUIKeyboardKeyRightArrow,

      @"XCUIKeyboardKeyF1": XCUIKeyboardKeyF1,
      @"XCUIKeyboardKeyF2": XCUIKeyboardKeyF2,
      @"XCUIKeyboardKeyF3": XCUIKeyboardKeyF3,
      @"XCUIKeyboardKeyF4": XCUIKeyboardKeyF4,
      @"XCUIKeyboardKeyF5": XCUIKeyboardKeyF5,
      @"XCUIKeyboardKeyF6": XCUIKeyboardKeyF6,
      @"XCUIKeyboardKeyF7": XCUIKeyboardKeyF7,
      @"XCUIKeyboardKeyF8": XCUIKeyboardKeyF8,
      @"XCUIKeyboardKeyF9": XCUIKeyboardKeyF9,
      @"XCUIKeyboardKeyF10": XCUIKeyboardKeyF10,
      @"XCUIKeyboardKeyF11": XCUIKeyboardKeyF11,
      @"XCUIKeyboardKeyF12": XCUIKeyboardKeyF12,
      @"XCUIKeyboardKeyF13": XCUIKeyboardKeyF13,
      @"XCUIKeyboardKeyF14": XCUIKeyboardKeyF14,
      @"XCUIKeyboardKeyF15": XCUIKeyboardKeyF15,
      @"XCUIKeyboardKeyF16": XCUIKeyboardKeyF16,
      @"XCUIKeyboardKeyF17": XCUIKeyboardKeyF17,
      @"XCUIKeyboardKeyF18": XCUIKeyboardKeyF18,
      @"XCUIKeyboardKeyF19": XCUIKeyboardKeyF19,

      @"XCUIKeyboardKeyForwardDelete": XCUIKeyboardKeyForwardDelete,
      @"XCUIKeyboardKeyHome": XCUIKeyboardKeyHome,
      @"XCUIKeyboardKeyEnd": XCUIKeyboardKeyEnd,
      @"XCUIKeyboardKeyPageUp": XCUIKeyboardKeyPageUp,
      @"XCUIKeyboardKeyPageDown": XCUIKeyboardKeyPageDown,
      @"XCUIKeyboardKeyClear": XCUIKeyboardKeyClear,
      @"XCUIKeyboardKeyHelp": XCUIKeyboardKeyHelp,

      @"XCUIKeyboardKeyCapsLock": XCUIKeyboardKeyCapsLock,
      @"XCUIKeyboardKeyShift": XCUIKeyboardKeyShift,
      @"XCUIKeyboardKeyControl": XCUIKeyboardKeyControl,
      @"XCUIKeyboardKeyOption": XCUIKeyboardKeyOption,
      @"XCUIKeyboardKeyCommand": XCUIKeyboardKeyCommand,
      @"XCUIKeyboardKeyRightShift": XCUIKeyboardKeyRightShift,
      @"XCUIKeyboardKeyRightControl": XCUIKeyboardKeyRightControl,
      @"XCUIKeyboardKeyRightOption": XCUIKeyboardKeyRightOption,
      @"XCUIKeyboardKeyRightCommand": XCUIKeyboardKeyRightCommand,
      @"XCUIKeyboardKeySecondaryFn": XCUIKeyboardKeySecondaryFn
    };

    NSMutableDictionary<NSString *, NSString *> *aliases = [@{
      @"backspace": XCUIKeyboardKeyDelete,
      @"esc": XCUIKeyboardKeyEscape,
      @"up": XCUIKeyboardKeyUpArrow,
      @"down": XCUIKeyboardKeyDownArrow,
      @"left": XCUIKeyboardKeyLeftArrow,
      @"right": XCUIKeyboardKeyRightArrow
    } mutableCopy];
    for (NSString *fullName in keysMapping) {
      aliases[[fullName substringFromIndex:KEY_NAME_PREFIX.length].lowercaseString] = keysMapping[fullName];
    }
    aliasesMapping = aliases.copy;
  });
}

static NSUInteger AMLevenshteinDistance(NSString *a, NSString *b)
{
  NSMutableArray<NSNumber *> *row = [NSMutableArray arrayWithCapacity:b.length + 1];
  for (NSUInteger j = 0; j <= b.length; ++j) {
    [row addObject:@(j)];
  }
  for (NSUInteger i = 1; i <= a.length; ++i) {
    NSUInteger diagonal = row[0].unsignedIntegerValue;
    row[0] = @(i);
    for (NSUInteger j = 1; j <= b.length; ++j) {
      NSUInteger above = row[j].unsignedIntegerValue;
      NSUInteger cost = [a characterAtIndex:i - 1] == [b characterAtIndex:j - 1] ? 0 : 1;
      row[j] = @(MIN(MIN(above, row[j - 1].unsignedIntegerValue) + 1, diagonal + cost));
      diagonal = above;
    }
  }
  return row[b.length].unsignedIntegerValue;
}

// The closest alias, or the closest full name if the input has the constant prefix
static NSString *_Nullable AMSimilarKeyName(NSString *name)
{
  NSString *query = name.lowercaseString;
  BOOL isFullName = [query hasPrefix:KEY_NAME_PREFIX.lowercaseString];
  if (isFullName) {
    query = [query substringFromIndex:KEY_NAME_PREFIX.length];
  }
  // Short names allow one edit only, otherwise almost anything would match them
  NSUInteger bestDistance = (query.length < 4 ? 1 : 2) + 1;
  NSString *result = nil;
  for (NSString *candidate in [(isFullName ? keysMapping : aliasesMapping).allKeys sortedArrayUsingSelector:@selector(compare:)]) {
    NSString *shortName = isFullName
      ? [candidate substringFromIndex:KEY_NAME_PREFIX.length].lowercaseString
      : candidate;
    // The length difference is a lower bound of the distance
    NSUInteger lengthDiff = query.length > shortName.length
      ? query.length - shortName.length
      : shortName.length - query.length;
    if (lengthDiff >= bestDistance) {
      continue;
    }
    NSUInteger distance = AMLevenshteinDistance(query, shortName);
    if (distance < bestDistance) {
      bestDistance = distance;
      result = candidate;
    }
  }
  return result;
}

NSString *AMKeyValueForName(NSString *name)
{
  AMInitKeyMappings();
  return keysMapping[name] ?: aliasesMapping[name.lowercaseString];
}

NSString *AMUnknownKeyNameMessage(NSString *name)
{
  // Single characters, including composed ones like emoji, are typed as is
  if (0 == name.length
      || [name rangeOfComposedCharacterSequenceAtIndex:0].length == name.length
      || nil != AMKeyValueForName(name)) {
    return nil;
  }
  NSString *similarName = AMSimilarKeyName(name);
  NSString *suggestion = nil == similarName
    ? @""
    : [NSString stringWithFormat:@" Did you mean '%@'?", similarName];
  return [NSString stringWithFormat:@"Unknown key name '%@'.%@ Each key must be either a single character or a key name, see %@",
          name, suggestion, KEY_NAMES_DOC_URL];
}
