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

#import "AMSnapshotUtils.h"

#import <ApplicationServices/ApplicationServices.h>
#import <dlfcn.h>
#import <objc/message.h>

#import "FBConfiguration.h"
#import "FBLogger.h"
#import "FBSession.h"
#import "XCUIElementQuery+AMHelpers.h"

static NSString *const AM_DOM_IDENTIFIER_ATTRIBUTE = @"AXDOMIdentifier";

/**
 Creates an AXUIElementRef from an accessibility element's remote token. This entry
 point is not exported in the public link stubs, so it is resolved dynamically. The
 underscore-prefixed name is the one actually present in the framework.
 */
typedef AXUIElementRef _Nullable (*AMCreateWithRemoteTokenFn)(CFDataRef);
typedef AXError (*AMGetWindowIdFn)(AXUIElementRef, CGWindowID *);

static AMCreateWithRemoteTokenFn AMRemoteTokenFn(void)
{
  static AMCreateWithRemoteTokenFn fn = NULL;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    fn = (AMCreateWithRemoteTokenFn)(dlsym(RTLD_DEFAULT, "_AXUIElementCreateWithRemoteToken")
                                     ?: dlsym(RTLD_DEFAULT, "AXUIElementCreateWithRemoteToken"));
  });
  return fn;
}

static AMGetWindowIdFn AMWindowIdFn(void)
{
  static AMGetWindowIdFn fn = NULL;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    fn = (AMGetWindowIdFn)dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow");
  });
  return fn;
}

/**
 Whether this process may use the public Accessibility API. XCUITest itself does not
 need it, so an untrusted runner keeps automating native content normally while every
 AXDOMIdentifier read fails with kAXErrorAPIDisabled. Guarding the read turns a failing
 syscall per element into a cached boolean. TCC trust is fixed at process start, so the
 answer cannot change under us.
 */
static BOOL AMIsAccessibilityTrusted(void)
{
  static BOOL isTrusted = NO;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    isTrusted = AXIsProcessTrusted();
    if (!isTrusted) {
      [FBLogger log:@"This process is not trusted for the Accessibility API, so WebKit DOM "
       @"identifiers cannot be resolved. Grant Accessibility permission to the "
       @"WebDriverAgentRunner app and restart it to enable useDomIdAsAccessibilityId."];
    }
  });
  return isTrusted;
}

// Collects the matching snapshots in document order. Returns YES to stop descending (first match found).
static BOOL AMCollectSnapshots(id<XCUIElementSnapshot> snapshot,
                               BOOL firstMatchOnly,
                               BOOL (^matcher)(id<XCUIElementSnapshot>),
                               NSMutableArray<id<XCUIElementSnapshot>> *result)
{
  if (matcher(snapshot)) {
    [result addObject:snapshot];
    if (firstMatchOnly) {
      return YES;
    }
  }
  for (id<XCUIElementSnapshot> child in snapshot.children) {
    if (AMCollectSnapshots(child, firstMatchOnly, matcher, result)) {
      return YES;
    }
  }
  return NO;
}

// The private binding selector, or NULL if snapshots cannot be bound to elements directly
static SEL AMSnapshotBindingSelector(void)
{
  static SEL selector = NULL;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    SEL candidate = NSSelectorFromString(@"_elementMatchingAccessibilityElementOfSnapshot:");
    selector = [XCUIElementQuery instancesRespondToSelector:candidate] ? candidate : NULL;
  });
  return FBSession.activeSession.boundElementsByIndex ? NULL : selector;
}

// Resolves the hashes with a query, which snapshots the root element once more
static NSArray<XCUIElement *> *AMElementsWithHashesViaQuery(NSSet<NSString *> *hashes,
                                                             XCUIElement *rootElement,
                                                             id<XCUIElementSnapshot> rootSnapshot,
                                                             BOOL firstMatch)
{
  NSMutableArray<XCUIElement *> *matchingElements = [NSMutableArray array];
  if ([hashes containsObject:[AMSnapshotUtils hashWithSnapshot:rootSnapshot]]) {
    [matchingElements addObject:rootElement];
    if (firstMatch) {
      return matchingElements.copy;
    }
  }
  NSPredicate *predicate = [NSPredicate predicateWithBlock:^BOOL(id snapshot, NSDictionary *bindings) {
    return [hashes containsObject:[AMSnapshotUtils hashWithSnapshot:snapshot]];
  }];
  [matchingElements addObjectsFromArray:[[rootElement descendantsMatchingType:XCUIElementTypeAny]
                                         matchingPredicate:predicate].am_allMatches];
  return firstMatch && matchingElements.count > 0
    ? @[matchingElements.firstObject]
    : matchingElements.copy;
}

@implementation AMSnapshotUtils

+ (nullable NSArray<XCUIElement *> *)elementsWithSnapshots:(NSArray<id<XCUIElementSnapshot>> *)snapshots
                                               rootElement:(XCUIElement *)rootElement
                                              rootSnapshot:(id<XCUIElementSnapshot>)rootSnapshot
{
  SEL selector = AMSnapshotBindingSelector();
  if (NULL == selector) {
    return nil;
  }
  XCUIElementQuery *query = [rootElement descendantsMatchingType:XCUIElementTypeAny];
  NSMutableArray<XCUIElement *> *result = [NSMutableArray arrayWithCapacity:snapshots.count];
  @try {
    for (id<XCUIElementSnapshot> snapshot in snapshots) {
      if (snapshot == rootSnapshot) {
        [result addObject:rootElement];
        continue;
      }
      id element = ((id (*)(id, SEL, id))objc_msgSend)(query, selector, snapshot);
      if (![element isKindOfClass:XCUIElement.class]) {
        return nil;
      }
      [result addObject:element];
    }
  } @catch (NSException *e) {
    // The private API is the only thing that may throw here
    [FBLogger logFmt:@"Cannot bind snapshots to elements directly. Original error: %@", e.reason];
    return nil;
  }
  return result.copy;
}

+ (nullable NSArray<XCUIElement *> *)elementsMatchingInSnapshotOfElement:(XCUIElement *)rootElement
                                                   includeOnlyFirstMatch:(BOOL)firstMatch
                                                                 matcher:(BOOL (^)(id<XCUIElementSnapshot> snapshot))matcher
                                                         fallbackMatcher:(nullable BOOL (^)(id<XCUIElementSnapshot> snapshot))fallbackMatcher
{
  id<XCUIElementSnapshot> rootSnapshot = [rootElement snapshotWithError:nil];
  if (nil == rootSnapshot) {
    return nil;
  }
  NSMutableArray<id<XCUIElementSnapshot>> *matches = [NSMutableArray array];
  @try {
    AMCollectSnapshots(rootSnapshot, firstMatch, matcher, matches);
    if (0 == matches.count && NULL != fallbackMatcher) {
      AMCollectSnapshots(rootSnapshot, firstMatch, fallbackMatcher, matches);
    }
  } @catch (NSException *e) {
    [FBLogger logFmt:@"Cannot match the snapshot in memory. Original error: %@", e.reason];
    return nil;
  }
  if (0 == matches.count) {
    return @[];
  }
  return [self elementsWithSnapshots:matches rootElement:rootElement rootSnapshot:rootSnapshot]
    ?: [self elementsWithMatchedSnapshots:matches rootElement:rootElement rootSnapshot:rootSnapshot firstMatch:firstMatch];
}

// Binds through the hashes if direct binding is not possible, so the snapshot at hand is not wasted
+ (NSArray<XCUIElement *> *)elementsWithMatchedSnapshots:(NSArray<id<XCUIElementSnapshot>> *)snapshots
                                             rootElement:(XCUIElement *)rootElement
                                            rootSnapshot:(id<XCUIElementSnapshot>)rootSnapshot
                                              firstMatch:(BOOL)firstMatch
{
  NSMutableSet<NSString *> *hashes = [NSMutableSet setWithCapacity:snapshots.count];
  for (id<XCUIElementSnapshot> snapshot in snapshots) {
    NSString *hash = [self hashWithSnapshot:snapshot];
    if (nil != hash) {
      [hashes addObject:hash];
    }
  }
  return 0 == hashes.count ? @[] : AMElementsWithHashesViaQuery(hashes, rootElement, rootSnapshot, firstMatch);
}

+ (NSString *)hashWithSnapshot:(id)snapshot
{
  NSData *token = [[snapshot valueForKey:@"_accessibilityElement"] valueForKey:@"_token"];
  return [token base64EncodedStringWithOptions:0];
}

+ (nullable NSString *)hashWithAccessibilityElement:(nullable id)element
{
  if (nil == element) {
    return nil;
  }
  @try {
    NSData *token = [element valueForKey:@"_token"];
    return [token isKindOfClass:NSData.class] && token.length > 0
      ? [token base64EncodedStringWithOptions:0]
      : nil;
  } @catch (NSException *e) {
    [FBLogger logFmt:@"Cannot read accessibility element token. Original error: %@", e.reason];
    return nil;
  }
}

+ (nullable NSString *)windowIdentityForAXElement:(nullable AXUIElementRef)axElement
{
  if (NULL == axElement) {
    return nil;
  }
  AMGetWindowIdFn getWindowId = AMWindowIdFn();
  if (NULL == getWindowId) {
    return nil;
  }
  CGWindowID windowId = kCGNullWindowID;
  if (kAXErrorSuccess != getWindowId(axElement, &windowId) || kCGNullWindowID == windowId) {
    return nil;
  }
  return [NSString stringWithFormat:@"cgwindow:%u", (unsigned int)windowId];
}

+ (nullable NSString *)wdIdentifierWithSnapshot:(nullable id<XCUIElementSnapshot>)snapshot
{
  NSString *identifier = snapshot.identifier;
  if (identifier.length > 0
      || !FBConfiguration.sharedConfiguration.useDomIdAsAccessibilityId) {
    return identifier;
  }
  return [self domIdentifierWithSnapshot:snapshot] ?: identifier;
}

+ (BOOL)isAccessibilityTrusted
{
  return AMIsAccessibilityTrusted();
}

+ (NSArray<XCUIElement *> *)elementsWithHashes:(NSSet<NSString *> *)hashes
                                   rootElement:(XCUIElement *)rootElement
                                  rootSnapshot:(id<XCUIElementSnapshot>)rootSnapshot
                         includeOnlyFirstMatch:(BOOL)firstMatch
{
  if (0 == hashes.count) {
    return @[];
  }

  // Resolving the matches from the snapshot at hand saves one more snapshot of the root element
  if (NULL != AMSnapshotBindingSelector()) {
    NSMutableArray<id<XCUIElementSnapshot>> *matchedSnapshots = [NSMutableArray array];
    @try {
      AMCollectSnapshots(rootSnapshot, firstMatch, ^BOOL(id<XCUIElementSnapshot> snapshot) {
        return [hashes containsObject:[AMSnapshotUtils hashWithSnapshot:snapshot]];
      }, matchedSnapshots);
    } @catch (NSException *e) {
      [FBLogger logFmt:@"Cannot collect snapshots by hashes. Original error: %@", e.reason];
      matchedSnapshots = nil;
    }
    // Nothing found although the hashes come from this very tree means the hashes cannot be trusted
    NSArray<XCUIElement *> *boundElements = matchedSnapshots.count > 0
      ? [self elementsWithSnapshots:matchedSnapshots rootElement:rootElement rootSnapshot:rootSnapshot]
      : nil;
    if (nil != boundElements) {
      return boundElements;
    }
  }
  return AMElementsWithHashesViaQuery(hashes, rootElement, rootSnapshot, firstMatch);
}

+ (nullable AXUIElementRef)createAXElementWithSnapshot:(nullable id)snapshot
{
  if (nil == snapshot) {
    return NULL;
  }
  @try {
    return [self createAXElementWithAccessibilityElement:[snapshot valueForKey:@"_accessibilityElement"]];
  } @catch (NSException *e) {
    // Only the private _accessibilityElement key path may throw here
    [FBLogger logFmt:@"Cannot create an AX element from a snapshot. Original error: %@", e.reason];
    return NULL;
  }
}

+ (nullable AXUIElementRef)createAXElementWithAccessibilityElement:(nullable id)element
{
  if (nil == element || !AMIsAccessibilityTrusted()) {
    return NULL;
  }
  AMCreateWithRemoteTokenFn createRef = AMRemoteTokenFn();
  if (NULL == createRef) {
    return NULL;
  }
  @try {
    NSData *token = [element valueForKey:@"_token"];
    return [token isKindOfClass:NSData.class] ? createRef((__bridge CFDataRef)token) : NULL;
  } @catch (NSException *e) {
    // Only the private _token key path may throw here
    [FBLogger logFmt:@"Cannot create an AX element from an accessibility element. Original error: %@", e.reason];
    return NULL;
  }
}

+ (nullable NSString *)domIdentifierWithSnapshot:(nullable id)snapshot
{
  AXUIElementRef ref = [self createAXElementWithSnapshot:snapshot];
  if (NULL == ref) {
    return nil;
  }
  CFTypeRef value = NULL;
  AXError err = AXUIElementCopyAttributeValue(ref,
                                              (__bridge CFStringRef)AM_DOM_IDENTIFIER_ATTRIBUTE,
                                              &value);
  CFRelease(ref);
  if (kAXErrorSuccess != err || NULL == value) {
    return nil;
  }
  NSString *result = [(__bridge id)value isKindOfClass:NSString.class]
    ? [(__bridge NSString *)value copy]
    : nil;
  CFRelease(value);
  return result.length > 0 ? result : nil;
}

@end
