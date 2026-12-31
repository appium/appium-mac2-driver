/**
 * Copyright (c) 2015-present, Facebook, Inc.
 * All rights reserved.
 *
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree. An additional grant
 * of patent rights can be found in the PATENTS file in the same directory.
 */

#import "FBW3CActionsSynthesizer.h"
#import <CoreGraphics/CoreGraphics.h>
#import "AMXCUIDeviceWrapper.h"

#import "FBErrorBuilder.h"
#import "FBElementCache.h"
#import "FBErrorBuilder.h"
#import "FBConfiguration.h"
#import "FBLogger.h"
#import "FBMacros.h"
#import "FBProtocolHelpers.h"
#import "FBW3CActionsHelpers.h"
#import "NSValue+AMPoint.h"
#import "XCPointerEvent.h"
#import "XCPointerEventPath.h"
#import "XCSynthesizedEventRecord.h"


// Higher speeds can lose UTF-16 units when XCTest enters Unicode text on macOS.
static const NSUInteger FB_TYPING_SPEED = 10;
// Bound work submitted before the next deadline check. Hex input takes
// four keystrokes per UTF-16 unit. Never split a composed character.
static const NSUInteger FB_MAX_TEXT_UNITS_PER_BATCH = 16;

// XCTest does not accept events that last 1ms or less
static const NSTimeInterval FB_MIN_EVENT_DURATION = 0.002;
// The values used by XCTest itself for the native scroll (see _XCUIScrollAtPointEvent)
static const NSTimeInterval FB_SCROLL_MOVE_DURATION = 0.1;
static const NSTimeInterval FB_SCROLL_SETTLE_OFFSET = 0.2;
// The first anchored move needs only a short settling interval after the 100 ms move.
// Subsequent targets need a longer gap so macOS stops routing events to the old position.
static const NSTimeInterval FB_SCROLL_INITIAL_ANCHOR_OFFSET = 0.12;
static const NSTimeInterval FB_SCROLL_RETARGET_OFFSET = 0.30;

static NSString *const FB_KEY_TYPE = @"type";
static NSString *const FB_ACTION_TYPE_POINTER = @"pointer";
static NSString *const FB_ACTION_TYPE_KEY = @"key";
static NSString *const FB_ACTION_TYPE_WHEEL = @"wheel";
static NSString *const FB_ACTION_TYPE_NONE = @"none";

static NSString *const FB_PARAMETERS_KEY_POINTER_TYPE = @"pointerType";
static NSString *const FB_POINTER_TYPE_MOUSE = @"mouse";
static NSString *const FB_POINTER_TYPE_PEN = @"pen";
static NSString *const FB_POINTER_TYPE_TOUCH = @"touch";

static NSString *const FB_ACTION_ITEM_KEY_ORIGIN = @"origin";
static NSString *const FB_ORIGIN_TYPE_VIEWPORT = @"viewport";
static NSString *const FB_ORIGIN_TYPE_POINTER = @"pointer";

static NSString *const FB_ACTION_ITEM_KEY_TYPE = @"type";
static NSString *const FB_ACTION_ITEM_TYPE_POINTER_MOVE = @"pointerMove";
static NSString *const FB_ACTION_ITEM_TYPE_POINTER_DOWN = @"pointerDown";
static NSString *const FB_ACTION_ITEM_TYPE_POINTER_UP = @"pointerUp";
static NSString *const FB_ACTION_ITEM_TYPE_POINTER_CANCEL = @"pointerCancel";
static NSString *const FB_ACTION_ITEM_TYPE_PAUSE = @"pause";
static NSString *const FB_ACTION_ITEM_TYPE_KEY_UP = @"keyUp";
static NSString *const FB_ACTION_ITEM_TYPE_KEY_DOWN = @"keyDown";
static NSString *const FB_ACTION_ITEM_TYPE_SCROLL = @"scroll";

static NSString *const FB_ACTION_ITEM_KEY_X = @"x";
static NSString *const FB_ACTION_ITEM_KEY_Y = @"y";
static NSString *const FB_ACTION_ITEM_KEY_BUTTON = @"button";
static NSString *const FB_ACTION_ITEM_KEY_DURATION = @"duration";
static NSString *const FB_ACTION_ITEM_KEY_DELTA_X = @"deltaX";
static NSString *const FB_ACTION_ITEM_KEY_DELTA_Y = @"deltaY";

static NSString *const FB_KEY_ID = @"id";
static NSString *const FB_KEY_PARAMETERS = @"parameters";
static NSString *const FB_KEY_ACTIONS = @"actions";

@interface FBW3CGestureItem : FBBaseGestureItem

@property (nullable, readonly, nonatomic) FBBaseGestureItem *previousItem;

@end

@interface FBPointerDownItem : FBW3CGestureItem
@property (nullable, readonly, nonatomic) NSNumber *button;
@end

@interface FBPointerMoveItem : FBW3CGestureItem

@end

@interface FBPointerUpItem : FBW3CGestureItem
@property (nullable, readonly, nonatomic) NSNumber *button;
@end

@interface FBPointerPauseItem : FBW3CGestureItem

@end

// Plan before resolving elements so preflight and dispatch use the same durations.
@interface FBWheelPlan : NSObject
@property (nonatomic) NSDictionary *action;
@property (nonatomic) NSTimeInterval setup;
@property (nonatomic) BOOL anchorAtTarget;
@property (nonatomic) BOOL paired;
@property (nonatomic) CGVector firstDelta;
@property (nonatomic) CGVector remainingDelta;
@property (nonatomic) NSTimeInterval firstDuration;
@property (nonatomic) NSTimeInterval remainingDuration;
@end

@implementation FBWheelPlan
@end

@interface FBWheelScrollItem : FBW3CGestureItem

@property (readonly, nonatomic) CGVector delta;
@property (nullable, nonatomic) FBWheelPlan *plan;

- (void)appendScrollToPath:(XCPointerEventPath *)path atOffset:(NSTimeInterval)offset;

+ (BOOL)validateActionItem:(NSDictionary<NSString *, id> *)actionItem error:(NSError **)error;

@end

@interface FBWheelPauseItem : FBW3CGestureItem

+ (BOOL)validateActionItem:(NSDictionary<NSString *, id> *)actionItem error:(NSError **)error;

@end

@interface FBW3CKeyItem : FBBaseActionItem

@property (nullable, readonly, nonatomic) FBW3CKeyItem *previousItem;

- (XCPointerEventPath *)typeKey:(NSString *)value
                    inEventPath:(nullable XCPointerEventPath *)eventPath
                      modifiers:(NSUInteger)modifiers;

@end

@interface FBKeyUpItem : FBW3CKeyItem

@property (readonly, nonatomic) NSString *value;

@end

@interface FBKeyDownItem : FBW3CKeyItem

@property (nonatomic) NSUInteger modifiers;

@property (readonly, nonatomic) NSString *value;

@end

@interface FBKeyPauseItem : FBW3CKeyItem

@property (readonly, nonatomic) double duration;

@end


@implementation FBW3CGestureItem

- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBBaseGestureItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  self = [super init];
  if (self) {
    self.actionItem = actionItem;
    self.application = application;
    self.offset = offset;
    _previousItem = previousItem;
    NSNumber *durationObj = FBOptDuration(actionItem, @0, error);
    if (nil == durationObj) {
      return nil;
    }
    self.duration = durationObj.doubleValue;
    NSValue *position = [self positionWithError:error];
    if (nil == position) {
      return nil;
    }
    self.atPosition = [position am_CGPointValue];
  }
  return self;
}

- (nullable NSValue *)positionWithError:(NSError **)error
{
  if (nil == self.previousItem) {
    NSString *errorDescription = [NSString stringWithFormat:@"The '%@' action item must be preceded by %@ item", self.actionItem, FB_ACTION_ITEM_TYPE_POINTER_MOVE];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:errorDescription] build];
    }
    return nil;
  }
  return [NSValue am_valueWithCGPoint:self.previousItem.atPosition];
}

- (nullable NSValue *)hitpointWithElement:(nullable XCUIElement *)element
                           positionOffset:(nullable NSValue *)positionOffset
                                    error:(NSError **)error
{
  if (nil == element || nil == positionOffset) {
    return [super hitpointWithElement:element
                       positionOffset:positionOffset
                                error:error];
  }

  // An offset relative to the element is defined
  CGRect frame = element.frame;
  if (CGRectIsEmpty(frame)) {
    [FBLogger log:self.application.debugDescription];
    NSString *description = [NSString stringWithFormat:@"The element '%@' is not visible on the screen and thus is not interactable", element.description];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:description] build];
    }
    return nil;
  }
  // W3C standard requires that relative element coordinates start at the center of the element's rectangle
  CGPoint hitPoint = CGPointMake(frame.origin.x + frame.size.width / 2, frame.origin.y + frame.size.height / 2);
  CGPoint offsetValue = [positionOffset am_CGPointValue];
  hitPoint = CGPointMake(hitPoint.x + offsetValue.x, hitPoint.y + offsetValue.y);
  return [NSValue am_valueWithCGPoint:hitPoint];
}

@end

// XCTest appends an end marker to each move. Adding seconds (0.05 + 0.002) can
// round above the next tick converted from milliseconds (52 / 1000).
static NSTimeInterval FBMouseEventOffset(XCPointerEventPath *path, double offsetMs)
{
  XCPointerEvent *last = path.pointerEvents.lastObject;
  return MAX(FBMillisToSeconds(offsetMs), last.offset + last.duration);
}

// On macOS, initialMouseLocation alone does not anchor a standalone drag or
// button event. XCTest can start the path at the screen origin instead.
static XCPointerEventPath *FBMousePathAtPosition(CGPoint start)
{
  XCPointerEventPath *path = [[XCPointerEventPath alloc] initForMouseEventsAtLocation:start];
  [path moveMouseToPoint:start atOffset:0 duration:FB_MIN_EVENT_DURATION];
  return path;
}

@implementation FBPointerDownItem


- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBW3CGestureItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  self = [super initWithActionItem:actionItem
                       application:application
                      previousItem:previousItem
                            offset:offset
                             error:error];
  if (self) {
    NSNumber *buttonCode = [actionItem objectForKey:FB_ACTION_ITEM_KEY_BUTTON];
    _button = nil == buttonCode
      ? @(AM_LEFT_BUTTON_CODE)
      : @(AMToXCTestButtonCode(buttonCode.unsignedIntValue));
  }
  return self;
}

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_POINTER_DOWN;
}

- (NSArray<XCPointerEventPath *> *)addToEventPath:(XCPointerEventPath *)eventPath
                                         allItems:(NSArray *)allItems
                                 currentItemIndex:(NSUInteger)currentItemIndex
                                            error:(NSError **)error
{
  XCPointerEventPath *result = eventPath;
  if (nil == result) {
    result = [[XCPointerEventPath alloc] initForMouseEvents];
  }

  [result pressButton:self.button.unsignedIntValue
             atOffset:FBMouseEventOffset(result, self.offset)
           clickCount:1];
  return nil == eventPath ? @[result] : @[];
}

@end

// Action values must be JSON integers, so neither booleans nor fractions nor strings are accepted
static BOOL FBIsInteger(id value)
{
  if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID()) {
    return NO;
  }
  double number = [value doubleValue];
  return isfinite(number) && floor(number) == number && fabs(number) <= 9007199254740991.0;
}

// A move or scroll may inherit its tick duration.
static BOOL FBValidateActionDuration(NSDictionary<NSString *, id> *actionItem, NSError **error)
{
  id duration = [actionItem objectForKey:FB_ACTION_ITEM_KEY_DURATION];
  if (nil == duration || (FBIsInteger(duration) && [duration doubleValue] >= 0)) {
    return YES;
  }
  NSString *description = [NSString stringWithFormat:@"Duration must be a non-negative integer for '%@' action item", actionItem];
  [[FBErrorBuilder.builder withDescription:description] buildError:error];
  return NO;
}

@implementation FBPointerMoveItem

- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBBaseGestureItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  if (!FBValidateActionDuration(actionItem, error)) {
    return nil;
  }
  self = [super initWithActionItem:actionItem
                       application:application
                      previousItem:previousItem
                            offset:offset
                             error:error];
  if (self) {
    self.duration = MAX(self.duration, FB_MIN_EVENT_DURATION * 1000);
  }
  return self;
}

- (nullable NSValue *)positionWithError:(NSError **)error
{
  static NSArray<NSString *> *supportedOriginTypes;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    supportedOriginTypes = @[FB_ORIGIN_TYPE_POINTER, FB_ORIGIN_TYPE_VIEWPORT];
  });
  id origin = [self.actionItem objectForKey:FB_ACTION_ITEM_KEY_ORIGIN] ?: FB_ORIGIN_TYPE_VIEWPORT;
  BOOL isOriginAnElement = [origin isKindOfClass:XCUIElement.class] && [(XCUIElement *)origin exists];
  if (!isOriginAnElement && ![supportedOriginTypes containsObject:origin]) {
    NSString *description = [NSString stringWithFormat:@"Unsupported %@ type '%@' is set for '%@' action item. Supported origin types: %@ or an element instance", FB_ACTION_ITEM_KEY_ORIGIN, origin, self.actionItem, supportedOriginTypes];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:description] build];
    }
    return nil;
  }

  XCUIElement *element = isOriginAnElement ? (XCUIElement *)origin : nil;
  NSNumber *x = [self.actionItem objectForKey:FB_ACTION_ITEM_KEY_X];
  NSNumber *y = [self.actionItem objectForKey:FB_ACTION_ITEM_KEY_Y];
  if ((nil != x && nil == y) || (nil != y && nil == x) ||
      ([origin isKindOfClass:NSString.class] && [origin isEqualToString:FB_ORIGIN_TYPE_VIEWPORT] && (nil == x || nil == y))) {
    NSString *errorDescription = [NSString stringWithFormat:@"Both 'x' and 'y' options should be set for '%@' action item", self.actionItem];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:errorDescription] build];
    }
    return nil;
  }

  if (nil != x && (!FBIsInteger(x) || !FBIsInteger(y))) {
    [[FBErrorBuilder.builder withDescription:@"Both 'x' and 'y' must be integers for pointerMove"] buildError:error];
    return nil;
  }

  if (nil != element) {
    if (nil == x && nil == y) {
      return [self hitpointWithElement:element
                        positionOffset:nil
                                 error:error];
    }
    return [self hitpointWithElement:element
                      positionOffset:[NSValue am_valueWithCGPoint:CGPointMake(x.doubleValue, y.doubleValue)]
                               error:error];
  }

  if ([origin isKindOfClass:NSString.class] && [origin isEqualToString:FB_ORIGIN_TYPE_VIEWPORT]) {
    return [self hitpointWithElement:nil
                      positionOffset:[NSValue am_valueWithCGPoint:CGPointMake(x.doubleValue, y.doubleValue)]
                               error:error];
  }

  // origin == FB_ORIGIN_TYPE_POINTER
  if (nil == self.previousItem) {
    NSString *errorDescription = [NSString stringWithFormat:@"There is no previous item for '%@' action item, however %@ is set to '%@'", self.actionItem, FB_ACTION_ITEM_KEY_ORIGIN, FB_ORIGIN_TYPE_POINTER];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:errorDescription] build];
    }
    return nil;
  }
  CGPoint recentPosition = self.previousItem.atPosition;
  CGPoint offsetRelativeToRecentPosition = (nil == x && nil == y) ? CGPointMake(0.0, 0.0) : CGPointMake(x.doubleValue, y.doubleValue);
  return [NSValue am_valueWithCGPoint:CGPointMake(recentPosition.x + offsetRelativeToRecentPosition.x, recentPosition.y + offsetRelativeToRecentPosition.y)];
}

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_POINTER_MOVE;
}

- (NSArray<XCPointerEventPath *> *)addToEventPath:(XCPointerEventPath *)eventPath
                                         allItems:(NSArray *)allItems
                                 currentItemIndex:(NSUInteger)currentItemIndex
                                            error:(NSError **)error
{
  if (nil == eventPath) {
    XCPointerEventPath *result = [[XCPointerEventPath alloc] initForMouseEventsAtLocation:self.atPosition];
    if (self.offset > 0 || self.duration > 0) {
      [result moveMouseToPoint:self.atPosition
                      atOffset:FBMillisToSeconds(self.offset)
                      duration:FBMillisToSeconds(self.duration)];
    }
    return @[result];
  }

  NSNumber *dragButton = nil;
  for (NSUInteger index = currentItemIndex; index > 0; --index) {
    FBBaseGestureItem *preceedingItem = [allItems objectAtIndex:index - 1];
    if ([preceedingItem isKindOfClass:FBPointerUpItem.class]) {
      break;
    }
    if ([preceedingItem isKindOfClass:FBPointerDownItem.class]) {
      dragButton = [(FBPointerDownItem *)preceedingItem button];
      break;
    }
  }
  if (nil != dragButton) {
    [eventPath dragWithButton:dragButton.unsignedIntValue
                      toPoint:self.atPosition
                     atOffset:FBMouseEventOffset(eventPath, self.offset)
                     duration:FBMillisToSeconds(self.duration)];
  } else {
    [eventPath moveMouseToPoint:self.atPosition
                       atOffset:FBMouseEventOffset(eventPath, self.offset)
                       duration:FBMillisToSeconds(self.duration)];
  }

  return @[];
}

@end

@implementation FBPointerPauseItem

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_PAUSE;
}

- (NSArray<XCPointerEventPath *> *)addToEventPath:(XCPointerEventPath *)eventPath
                                         allItems:(NSArray *)allItems
                                 currentItemIndex:(NSUInteger)currentItemIndex
                                            error:(NSError **)error
{
  return @[];
}

@end

@implementation FBPointerUpItem

- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBW3CGestureItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  self = [super initWithActionItem:actionItem
                       application:application
                      previousItem:previousItem
                            offset:offset
                             error:error];
  if (self) {
    NSNumber *buttonCode = [actionItem objectForKey:FB_ACTION_ITEM_KEY_BUTTON];
    _button = nil == buttonCode
      ? @(AM_LEFT_BUTTON_CODE)
      : @(AMToXCTestButtonCode(buttonCode.unsignedIntValue));
  }
  return self;
}

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_POINTER_UP;
}

- (NSArray<XCPointerEventPath *> *)addToEventPath:(XCPointerEventPath *)eventPath
                                         allItems:(NSArray *)allItems
                                 currentItemIndex:(NSUInteger)currentItemIndex
                                            error:(NSError **)error
{
  if (nil == eventPath) {
    NSString *description = [NSString stringWithFormat:@"Pointer Up must not be the first action in '%@'", self.actionItem];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:description] build];
    }
    return nil;
  }

  [eventPath releaseButton:self.button.unsignedIntValue
                  atOffset:FBMouseEventOffset(eventPath, self.offset)
                clickCount:1];
  return @[];
}

@end


@implementation FBWheelScrollItem

- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBBaseGestureItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  self = [super initWithActionItem:actionItem
                       application:application
                      previousItem:previousItem
                            offset:offset
                             error:error];
  if (self) {
    // The values are verified by positionWithError:
    _delta = CGVectorMake([[actionItem objectForKey:FB_ACTION_ITEM_KEY_DELTA_X] doubleValue],
                          [[actionItem objectForKey:FB_ACTION_ITEM_KEY_DELTA_Y] doubleValue]);
  }
  return self;
}

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_SCROLL;
}

/*! Checks everything but the element, which is only resolved right before the scroll */
+ (BOOL)validateActionItem:(NSDictionary<NSString *, id> *)actionItem error:(NSError **)error
{
  if (!FBValidateActionDuration(actionItem, error)) {
    return NO;
  }
  id deltaX = [actionItem objectForKey:FB_ACTION_ITEM_KEY_DELTA_X];
  id deltaY = [actionItem objectForKey:FB_ACTION_ITEM_KEY_DELTA_Y];
  if (!FBIsInteger(deltaX) || !FBIsInteger(deltaY)) {
    NSString *description = [NSString stringWithFormat:@"Both '%@' and '%@' must be integers for '%@' action item",
                             FB_ACTION_ITEM_KEY_DELTA_X, FB_ACTION_ITEM_KEY_DELTA_Y, actionItem];
    [[FBErrorBuilder.builder withDescription:description] buildError:error];
    return NO;
  }

  id origin = [actionItem objectForKey:FB_ACTION_ITEM_KEY_ORIGIN] ?: FB_ORIGIN_TYPE_VIEWPORT;
  BOOL isOriginAnElement = [origin isKindOfClass:XCUIElement.class];
  BOOL isViewport = [origin isKindOfClass:NSString.class] && [origin isEqualToString:FB_ORIGIN_TYPE_VIEWPORT];
  if (!isOriginAnElement && !isViewport) {
    NSString *description = [NSString stringWithFormat:@"Unsupported %@ type '%@' is set for '%@' action item. Supported origin types: %@ or an element instance",
                             FB_ACTION_ITEM_KEY_ORIGIN, origin, actionItem, @[FB_ORIGIN_TYPE_VIEWPORT]];
    [[FBErrorBuilder.builder withDescription:description] buildError:error];
    return NO;
  }

  id x = [actionItem objectForKey:FB_ACTION_ITEM_KEY_X];
  id y = [actionItem objectForKey:FB_ACTION_ITEM_KEY_Y];
  if (!FBIsInteger(x) || !FBIsInteger(y)) {
    NSString *description = [NSString stringWithFormat:@"Both 'x' and 'y' must be integers for '%@' action item", actionItem];
    [[FBErrorBuilder.builder withDescription:description] buildError:error];
    return NO;
  }
  return YES;
}

// The wheel is not a pointer, so unlike pointerMove it has neither the pointer origin nor a previous position
- (nullable NSValue *)positionWithError:(NSError **)error
{
  if (![self.class validateActionItem:self.actionItem error:error]) {
    return nil;
  }
  id origin = [self.actionItem objectForKey:FB_ACTION_ITEM_KEY_ORIGIN] ?: FB_ORIGIN_TYPE_VIEWPORT;
  BOOL isOriginAnElement = [origin isKindOfClass:XCUIElement.class];
  if (isOriginAnElement && ![(XCUIElement *)origin exists]) {
    NSString *description = [NSString stringWithFormat:@"The origin element of '%@' action item does not exist", self.actionItem];
    [[FBErrorBuilder.builder withDescription:description] buildError:error];
    return nil;
  }

  id x = [self.actionItem objectForKey:FB_ACTION_ITEM_KEY_X];
  id y = [self.actionItem objectForKey:FB_ACTION_ITEM_KEY_Y];
  NSValue *offset = [NSValue am_valueWithCGPoint:CGPointMake([x doubleValue], [y doubleValue])];
  return [self hitpointWithElement:isOriginAnElement ? origin : nil
                    positionOffset:offset
                             error:error];
}

- (NSArray<XCPointerEventPath *> *)addToEventPath:(XCPointerEventPath *)eventPath
                                         allItems:(NSArray *)allItems
                                 currentItemIndex:(NSUInteger)currentItemIndex
                                            error:(NSError **)error
{
  XCPointerEventPath *result = eventPath;
  NSTimeInterval offset = FBMillisToSeconds(self.offset);
  if (nil == result) {
    CGPoint cursor = self.atPosition;
    if (!self.plan.anchorAtTarget) {
      CGEventRef cursorEvent = CGEventCreate(NULL);
      if (cursorEvent) {
        cursor = CGEventGetLocation(cursorEvent);
        CFRelease(cursorEvent);
      }
    }
    result = [[XCPointerEventPath alloc] initForMouseEventsAtLocation:cursor];
  }
  // The wheel scrolls whatever is under the cursor, which other sources could have moved,
  // so XCTest moves it first and lets it settle
  [result moveMouseToPoint:self.atPosition atOffset:offset duration:FB_SCROLL_MOVE_DURATION];
  [self appendScrollToPath:result atOffset:offset + (self.plan ? self.plan.setup : FB_SCROLL_SETTLE_OFFSET)];
  return nil == eventPath ? @[result] : @[];
}

- (void)appendScrollToPath:(XCPointerEventPath *)path atOffset:(NSTimeInterval)offset
{
  // XCTest scrolls in the opposite direction to W3C.
  CGVector delta = self.plan.paired ? self.plan.firstDelta : self.delta;
  NSTimeInterval duration = self.plan.paired ? self.plan.firstDuration : MAX(FBMillisToSeconds(self.duration), FB_MIN_EVENT_DURATION);
  [path scrollWithDeltaVector:CGVectorMake(-delta.dx, -delta.dy) atOffset:offset duration:duration];
  if (self.plan.remainingDuration > 0) {
    CGVector rest = self.plan.remainingDelta;
    [path scrollWithDeltaVector:CGVectorMake(-rest.dx, -rest.dy)
                       atOffset:offset + duration
                       duration:self.plan.remainingDuration];
  }
}

@end

@implementation FBWheelPauseItem

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_PAUSE;
}

+ (BOOL)validateActionItem:(NSDictionary<NSString *, id> *)actionItem error:(NSError **)error
{
  return FBValidateActionDuration(actionItem, error);
}

// The pause keeps the previous position, so the next scroll can tell whether the wheel has moved
- (nullable NSValue *)positionWithError:(NSError **)error
{
  if (![self.class validateActionItem:self.actionItem error:error]) {
    return nil;
  }
  return [NSValue am_valueWithCGPoint:nil == self.previousItem ? CGPointZero : self.previousItem.atPosition];
}

- (NSArray<XCPointerEventPath *> *)addToEventPath:(XCPointerEventPath *)eventPath
                                         allItems:(NSArray *)allItems
                                 currentItemIndex:(NSUInteger)currentItemIndex
                                            error:(NSError **)error
{
  return @[];
}

@end


// Left and right modifier keys share one flag, so the pressed keys are tracked by their values.
// The NULL key (zero modifier) releases all modifiers when it goes down
static NSUInteger FBApplyModifier(NSMutableSet<NSString *> *pressedKeys, NSString *value, NSNumber *modifier, BOOL isKeyDown)
{
  if (0 == [modifier unsignedIntValue]) {
    if (isKeyDown) {
      [pressedKeys removeAllObjects];
    }
  } else if (isKeyDown) {
    [pressedKeys addObject:value];
  } else {
    [pressedKeys removeObject:value];
  }
  NSUInteger flags = 0;
  for (NSString *key in pressedKeys) {
    flags |= [AMToMetaModifier(key) unsignedIntValue];
  }
  return flags;
}

@implementation FBW3CKeyItem

- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBW3CKeyItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  self = [super init];
  if (self) {
    self.actionItem = actionItem;
    self.application = application;
    self.offset = offset;
    _previousItem = previousItem;
  }
  return self;
}

- (XCPointerEventPath *)typeKey:(NSString *)value
                    inEventPath:(nullable XCPointerEventPath *)eventPath
                      modifiers:(NSUInteger)modifiers
{
  NSTimeInterval offsetSeconds = FBMillisToSeconds(self.offset);
  XCPointerEventPath *result = nil == eventPath ? [[XCPointerEventPath alloc] initForTextInput] : eventPath;

  NSString *specialKey = AMToSpecialKey(value);
  if (nil != specialKey) {
    if (specialKey.length > 0) {
      [result typeKey:specialKey
            modifiers:modifiers
             atOffset:offsetSeconds];
    }
    return result;
  }

  if (value.length == 1 && [value characterAtIndex:0] <= 0x7F) {
    [result typeKey:value modifiers:modifiers atOffset:offsetSeconds];
  } else {
    // XCTest drops the accent in decomposed input such as e + U+0301.
    // XCTest types Unicode text literally without applying modifier flags.
    [result typeText:value.precomposedStringWithCanonicalMapping atOffset:offsetSeconds typingSpeed:FB_TYPING_SPEED shouldRedact:NO];
  }
  return result;
}

@end


@implementation FBKeyUpItem : FBW3CKeyItem

- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBW3CKeyItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  self = [super initWithActionItem:actionItem
                       application:application
                      previousItem:previousItem
                            offset:offset
                             error:error];
  if (self) {
    NSString *value = FBRequireValue(actionItem, error);
    if (nil == value) {
      return nil;
    }
    _value = value;
  }
  return self;
}

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_KEY_UP;
}

@end

@implementation FBKeyDownItem : FBW3CKeyItem

- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBW3CKeyItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  self = [super initWithActionItem:actionItem
                       application:application
                      previousItem:previousItem
                            offset:offset
                             error:error];
  if (self) {
    NSString *value = FBRequireValue(actionItem, error);
    if (nil == value) {
      return nil;
    }
    _value = value;
  }
  return self;
}

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_KEY_DOWN;
}

@end

@implementation FBKeyPauseItem

- (nullable instancetype)initWithActionItem:(NSDictionary<NSString *, id> *)actionItem
                                application:(XCUIApplication *)application
                               previousItem:(nullable FBW3CKeyItem *)previousItem
                                     offset:(double)offset
                                      error:(NSError **)error
{
  self = [super initWithActionItem:actionItem
                       application:application
                      previousItem:previousItem
                            offset:offset
                             error:error];
  if (self) {
    NSNumber *duration = FBOptDuration(actionItem, @0, error);
    if (nil == duration) {
      return nil;
    }
    _duration = [duration doubleValue];
  }
  return self;
}

+ (NSString *)actionName
{
  return FB_ACTION_ITEM_TYPE_PAUSE;
}

@end


@interface FBW3CGestureItemsChain : FBBaseActionItemsChain

@end

@implementation FBW3CGestureItemsChain

- (void)addItem:(FBBaseActionItem *)item
{
  self.durationOffset += ((FBBaseGestureItem *)item).duration;
  [self.items addObject:item];
}

@end


@interface FBKeyActionStep : NSObject

/*! The record to perform. A delay is performed instead if the record is nil */
@property (nullable, nonatomic) XCSynthesizedEventRecord *record;
/*! The delay in seconds */
@property (nonatomic) NSTimeInterval delay;
@property (nonatomic) BOOL beginsPersistentState;
@property (nonatomic) BOOL endsPersistentState;

@end

@implementation FBKeyActionStep

@end


@interface FBW3CKeyItemsChain : FBBaseActionItemsChain

@end

@implementation FBW3CKeyItemsChain

- (void)addItem:(FBBaseActionItem *)item
{
  if ([item isKindOfClass:FBKeyPauseItem.class]) {
    self.durationOffset += ((FBKeyPauseItem *)item).duration;
  }
  [self.items addObject:item];
}

// Track modifier changes in tick order and type each key at its down offset.
// Retain the flags for dispatch across separate XCTest records.
- (NSArray<XCPointerEventPath *> *)asEventPathsWithError:(NSError **)error
{
  NSMutableSet<NSString *> *pressedModifiers = [NSMutableSet set];
  NSUInteger flags = 0;
  XCPointerEventPath *path = nil;
  for (FBW3CKeyItem *item in self.items) {
    if ([item isKindOfClass:FBKeyPauseItem.class]) {
      continue;
    }
    BOOL isDown = [item isKindOfClass:FBKeyDownItem.class];
    NSString *value = isDown ? ((FBKeyDownItem *)item).value : ((FBKeyUpItem *)item).value;
    NSNumber *modifier = AMToMetaModifier(value);
    if (nil != modifier) {
      flags = FBApplyModifier(pressedModifiers, value, modifier, isDown);
    } else if (isDown) {
      ((FBKeyDownItem *)item).modifiers = flags;
      path = [item typeKey:value inEventPath:path modifiers:flags];
    }
  }
  return path.pointerEvents.count > 0 ? @[path] : @[];
}

@end


// The key actions pauses are not covered by the timeout of the event synthesizer
#define MAX_KEY_ACTIONS_PAUSES_MS 300000
#define MAX_KEY_ACTIONS_DURATION_SEC 300

// Must run before the construction of an item, as its initializer reads the duration without any checks
static BOOL FBValidateWheelItem(NSDictionary<NSString *, id> *actionItem, NSError **error)
{
  return [[actionItem objectForKey:FB_ACTION_ITEM_KEY_TYPE] isEqual:FB_ACTION_ITEM_TYPE_SCROLL]
    ? [FBWheelScrollItem validateActionItem:actionItem error:error]
    : [FBWheelPauseItem validateActionItem:actionItem error:error];
}

static BOOL FBIsScrollItem(NSDictionary<NSString *, id> *actionItem, BOOL isWheel)
{
  return isWheel && [[actionItem objectForKey:FB_ACTION_ITEM_KEY_TYPE] isEqual:FB_ACTION_ITEM_TYPE_SCROLL];
}

// Only the pauses take time in key sources, and the omitted durations are zero here
static double FBExplicitDurationMs(NSDictionary<NSString *, id> *actionItem, BOOL isKey)
{
  if (isKey && ![[actionItem objectForKey:FB_ACTION_ITEM_KEY_TYPE] isEqual:FB_ACTION_ITEM_TYPE_PAUSE]) {
    return 0;
  }
  id duration = [actionItem objectForKey:FB_ACTION_ITEM_KEY_DURATION];
  return [duration isKindOfClass:NSNumber.class] ? MAX(0, [duration doubleValue]) : 0;
}

// The scroll moves the cursor first and settles, so it takes longer than its own duration.
// A scroll without a duration lasts as long as the longest item of its tick
static double FBTickItemDurationMs(NSDictionary<NSString *, id> *actionItem, BOOL isWheel, BOOL isKey, double tickBaseMs)
{
  double result = FBExplicitDurationMs(actionItem, isKey);
  if (!isWheel && !isKey && [actionItem[FB_ACTION_ITEM_KEY_TYPE] isEqual:FB_ACTION_ITEM_TYPE_POINTER_MOVE]) {
    double duration = actionItem[FB_ACTION_ITEM_KEY_DURATION] ? result : tickBaseMs;
    return MAX(duration, FB_MIN_EVENT_DURATION * 1000);
  }
  if (FBIsScrollItem(actionItem, isWheel)) {
    if (nil == [actionItem objectForKey:FB_ACTION_ITEM_KEY_DURATION]) {
      result = tickBaseMs;
    }
    result = FB_SCROLL_SETTLE_OFFSET * 1000 + MAX(result, FB_MIN_EVENT_DURATION * 1000);
  }
  return result;
}

static NSDictionary<NSString *, id> *FBItemWithInheritedDuration(NSDictionary<NSString *, id> *actionItem, double tickBaseMs)
{
  id type = actionItem[FB_ACTION_ITEM_KEY_TYPE];
  if (nil != actionItem[FB_ACTION_ITEM_KEY_DURATION]
      || (![type isEqual:FB_ACTION_ITEM_TYPE_SCROLL] && ![type isEqual:FB_ACTION_ITEM_TYPE_POINTER_MOVE])) {
    return actionItem;
  }
  NSMutableDictionary<NSString *, id> *result = actionItem.mutableCopy;
  [result setObject:@(tickBaseMs) forKey:FB_ACTION_ITEM_KEY_DURATION];
  return result.copy;
}

/**
 Calculates the W3C ticks of the sources, where every source is a dictionary of `items`, `wheel` and `key` values.
 The base duration of a tick is the longest explicit duration in it, and its offsets also include the scroll setup.
 */
static void FBTickSchedule(NSArray<NSDictionary<NSString *, id> *> *sources,
                           NSArray<NSNumber *> **baseDurations,
                           NSArray<NSNumber *> **offsets)
{
  NSMutableArray<NSNumber *> *bases = [NSMutableArray array];
  NSMutableArray<NSNumber *> *lengths = [NSMutableArray array];
  for (NSUInteger pass = 0; pass < 2; ++pass) {
    for (NSDictionary<NSString *, id> *source in sources) {
      BOOL isWheel = [[source objectForKey:@"wheel"] boolValue];
      BOOL isKey = [[source objectForKey:@"key"] boolValue];
      NSUInteger tick = 0;
      for (id item in [source objectForKey:@"items"]) {
        if (![item isKindOfClass:NSDictionary.class]) {
          continue;
        }
        NSMutableArray<NSNumber *> *target = 0 == pass ? bases : lengths;
        double duration = 0 == pass
          ? FBExplicitDurationMs(item, isKey)
          : FBTickItemDurationMs(item, isWheel, isKey, bases[tick].doubleValue);
        if (tick < target.count) {
          target[tick] = @(MAX(duration, target[tick].doubleValue));
        } else {
          [target addObject:@(duration)];
        }
        ++tick;
      }
    }
  }
  NSMutableArray<NSNumber *> *result = [NSMutableArray arrayWithObject:@0];
  for (NSNumber *duration in lengths) {
    [result addObject:@(result.lastObject.doubleValue + duration.doubleValue)];
  }
  *baseDurations = bases.copy;
  *offsets = result.copy;
}

static NSTimeInterval FBPathDuration(XCPointerEventPath *path)
{
  NSTimeInterval end = 0;
  for (XCPointerEvent *event in path.pointerEvents) {
    end = MAX(end, event.offset + event.duration);
  }
  return end;
}

@interface FBW3CTickStep : NSObject
@property (nonatomic) XCPointerEventPath *path;
@property (nonatomic) FBBaseActionItem *item;
@end

@implementation FBW3CTickStep
@end

@interface FBW3CActionsSynthesizer ()

/*! Start offsets of the ticks in ms and the total duration as the last value. Set unless a single keyboard uses its own dispatcher */
@property (nullable, nonatomic) NSArray<NSNumber *> *tickOffsets;
@property (nullable, nonatomic) NSArray<NSNumber *> *tickBaseDurations;
@property (nonatomic) NSTimeInterval trailingDelay;
@property (nullable, nonatomic) NSMutableArray<NSMutableArray<FBW3CTickStep *> *> *tickSteps;

@end

@implementation FBW3CActionsSynthesizer

- (NSArray<NSDictionary<NSString *, id> *> *)preprocessedActionItemsWith:(NSArray<NSDictionary<NSString *, id> *> *)actionItems
{
  NSMutableArray<NSDictionary<NSString *, id> *> *result = [NSMutableArray array];
  BOOL shouldCancelNextItem = NO;
  for (NSDictionary<NSString *, id> *actionItem in [actionItems reverseObjectEnumerator]) {
    if (shouldCancelNextItem) {
      shouldCancelNextItem = NO;
      continue;
    }
    NSString *actionItemType = [actionItem objectForKey:FB_ACTION_ITEM_KEY_TYPE];
    if (actionItemType != nil && [actionItemType isEqualToString:FB_ACTION_ITEM_TYPE_POINTER_CANCEL]) {
      shouldCancelNextItem = YES;
      continue;
    }

    if (nil == self.elementCache) {
      [result addObject:actionItem];
      continue;
    }
    id origin = [actionItem objectForKey:FB_ACTION_ITEM_KEY_ORIGIN];
    if (nil == origin || [@[FB_ORIGIN_TYPE_POINTER, FB_ORIGIN_TYPE_VIEWPORT] containsObject:origin]) {
      [result addObject:actionItem];
      continue;
    }
    // Selenium Python client passes 'origin' element in the following format:
    //
    // if isinstance(origin, WebElement):
    //    action["origin"] = {"element-6066-11e4-a52e-4f735466cecf": origin.id}
    if ([origin isKindOfClass:NSDictionary.class]) {
      id element = FBExtractElement(origin);
      if (nil != element) {
        origin = element;
      }
    }

    XCUIElement *instance;
    if ([origin isKindOfClass:XCUIElement.class]) {
      instance = origin;
    } else if ([origin isKindOfClass:NSString.class]) {
      instance = [self.elementCache elementForUUID:(NSString *)origin];
    } else {
      [result addObject:actionItem];
      continue;
    }
    NSMutableDictionary<NSString *, id> *processedItem = actionItem.mutableCopy;
    [processedItem setObject:instance forKey:FB_ACTION_ITEM_KEY_ORIGIN];
    [result addObject:processedItem.copy];
  }
  return [[result reverseObjectEnumerator] allObjects];
}

- (nullable FBW3CKeyItemsChain *)keyItemsChainWithKeyAction:(NSDictionary<NSString *, id> *)actionDescription
                                                forActionId:(NSString *)actionId
                                                      error:(NSError **)error
{
  static NSDictionary<NSString *, Class> *keyItemsMapping;
  static NSArray<NSString *> *supportedActionItemTypes;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSMutableDictionary<NSString *, Class> *itemsMapping = [NSMutableDictionary dictionary];
    for (Class cls in @[FBKeyDownItem.class,
                        FBKeyPauseItem.class,
                        FBKeyUpItem.class]) {
      [itemsMapping setObject:cls forKey:[cls actionName]];
    }
    keyItemsMapping = itemsMapping.copy;
    supportedActionItemTypes = @[FB_ACTION_ITEM_TYPE_PAUSE,
                                 FB_ACTION_ITEM_TYPE_KEY_UP,
                                 FB_ACTION_ITEM_TYPE_KEY_DOWN];
  });

  NSArray<NSDictionary<NSString *, id> *> *actionItems = [actionDescription objectForKey:FB_KEY_ACTIONS];
  if (nil == actionItems || 0 == actionItems.count) {
    NSString *description = [NSString stringWithFormat:@"It is mandatory to have at least one item defined for each action. Action with id '%@' contains none", actionId];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:description] build];
    }
    return nil;
  }

  FBW3CKeyItemsChain *chain = [[FBW3CKeyItemsChain alloc] init];
  NSArray<NSDictionary<NSString *, id> *> *processedItems = [self preprocessedActionItemsWith:actionItems];
  NSUInteger tick = 0;
  for (NSDictionary<NSString *, id> *actionItem in processedItems) {
    id actionItemType = [actionItem objectForKey:FB_ACTION_ITEM_KEY_TYPE];
    if (![actionItemType isKindOfClass:NSString.class]) {
      NSString *description = [NSString stringWithFormat:@"The %@ property is mandatory to set for '%@' action item", FB_ACTION_ITEM_KEY_TYPE, actionItem];
      if (error) {
        *error = [[FBErrorBuilder.builder withDescription:description] build];
      }
      return nil;
    }

    Class keyItemClass = [keyItemsMapping objectForKey:actionItemType];
    if (nil == keyItemClass) {
      NSString *description = [NSString stringWithFormat:@"'%@' action item type '%@' is not supported. Only the following action item types are supported: %@", actionId, actionItemType, supportedActionItemTypes];
      if (error) {
        *error = [[FBErrorBuilder.builder withDescription:description] build];
      }
      return nil;
    }

    [self alignChain:chain toTick:tick++];
    FBW3CKeyItem *keyItem = [[keyItemClass alloc] initWithActionItem:actionItem
                                                         application:self.application
                                                        previousItem:[chain.items lastObject]
                                                              offset:chain.durationOffset
                                                               error:error];
    if (nil == keyItem) {
      return nil;
    }

    [chain addItem:keyItem];
  }

  return [self verifyPairedKeyItems:chain.items error:error] ? chain : nil;
}

// macOS XCTest can report success after delivering only the first path in a record.
// Keep the resolved positions and key modifiers when preparing one path per input per tick.
- (nullable NSArray<XCPointerEventPath *> *)pathsForChain:(FBBaseActionItemsChain *)chain
                                               firstTick:(NSUInteger)firstTick
                                                   error:(NSError **)error
{
  NSArray *paths = [chain asEventPathsWithError:error];
  if (nil == self.tickSteps || paths.count == 0) {
    return paths;
  }
  for (NSUInteger i = 0; i < chain.items.count; i++) {
    FBBaseActionItem *item = chain.items[i];
    item.offset = 0;
    XCPointerEventPath *path = nil;
    if ([item isKindOfClass:FBKeyDownItem.class]) {
      FBKeyDownItem *key = (FBKeyDownItem *)item;
      if (nil != AMToMetaModifier(key.value)) {
        continue;
      }
      path = [key typeKey:key.value inEventPath:nil modifiers:key.modifiers];
    } else if ([item isKindOfClass:FBW3CGestureItem.class]) {
      FBW3CGestureItem *gesture = (FBW3CGestureItem *)item;
      if ([item isKindOfClass:FBPointerDownItem.class] || [item isKindOfClass:FBPointerUpItem.class]) {
        path = FBMousePathAtPosition(gesture.atPosition);
      } else if ([item isKindOfClass:FBPointerMoveItem.class] && gesture.previousItem) {
        path = FBMousePathAtPosition(gesture.previousItem.atPosition);
      }
      NSArray *newPaths = [item addToEventPath:path allItems:chain.items currentItemIndex:i error:error];
      if (nil == newPaths) {
        return nil;
      }
      path = path ?: newPaths.firstObject;
    }
    if (path.pointerEvents.count > 0) {
      FBW3CTickStep *step = [FBW3CTickStep new];
      step.item = item;
      step.path = path;
      [self.tickSteps[firstTick + i] addObject:step];
    }
  }
  return paths;
}

- (nullable NSArray<XCPointerEventPath *> *)eventPathsWithKeyAction:(NSDictionary<NSString *, id> *)actionDescription
                                                        forActionId:(NSString *)actionId
                                                              error:(NSError **)error
{
  FBW3CKeyItemsChain *chain = [self keyItemsChainWithKeyAction:actionDescription forActionId:actionId error:error];
  return nil == chain ? nil : [self pathsForChain:chain firstTick:0 error:error];
}

- (nullable NSArray<XCPointerEventPath *> *)eventPathsWithGestureAction:(NSDictionary<NSString *, id> *)actionDescription
                                                            forActionId:(NSString *)actionId
                                                                  error:(NSError **)error
{
  static NSDictionary<NSString *, Class> *gestureItemsMapping;
  static NSArray<NSString *> *supportedActionItemTypes;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSMutableDictionary<NSString *, Class> *itemsMapping = [NSMutableDictionary dictionary];
    for (Class cls in @[FBPointerDownItem.class,
                        FBPointerMoveItem.class,
                        FBPointerPauseItem.class,
                        FBPointerUpItem.class]) {
      [itemsMapping setObject:cls forKey:[cls actionName]];
    }
    gestureItemsMapping = itemsMapping.copy;
    supportedActionItemTypes = @[FB_ACTION_ITEM_TYPE_PAUSE,
                                 FB_ACTION_ITEM_TYPE_POINTER_UP,
                                 FB_ACTION_ITEM_TYPE_POINTER_DOWN,
                                 FB_ACTION_ITEM_TYPE_POINTER_MOVE];
  });

  id parameters = [actionDescription objectForKey:FB_KEY_PARAMETERS];
  id pointerType = FB_POINTER_TYPE_MOUSE;
  if ([parameters isKindOfClass:NSDictionary.class]) {
    pointerType = [parameters objectForKey:FB_PARAMETERS_KEY_POINTER_TYPE] ?: FB_POINTER_TYPE_MOUSE;
  }
  if (![pointerType isKindOfClass:NSString.class] || ![pointerType isEqualToString:FB_POINTER_TYPE_MOUSE]) {
    NSString *description = [NSString stringWithFormat:@"Only pointer type '%@' is supported. '%@' is given instead for action with id '%@'",
                             FB_POINTER_TYPE_MOUSE, pointerType, actionId];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:description] build];
    }
    return nil;
  }

  NSArray<NSDictionary<NSString *, id> *> *actionItems = [actionDescription objectForKey:FB_KEY_ACTIONS];
  if (nil == actionItems || 0 == actionItems.count) {
    NSString *description = [NSString stringWithFormat:@"It is mandatory to have at least one gesture item defined for each action. Action with id '%@' contains none", actionId];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:description] build];
    }
    return nil;
  }

  FBW3CGestureItemsChain *chain = [[FBW3CGestureItemsChain alloc] init];
  NSArray<NSDictionary<NSString *, id> *> *processedItems = [self preprocessedActionItemsWith:actionItems];
  NSUInteger tick = 0;
  for (NSDictionary<NSString *, id> *actionItem in processedItems) {
    id actionItemType = [actionItem objectForKey:FB_ACTION_ITEM_KEY_TYPE];
    if (![actionItemType isKindOfClass:NSString.class]) {
      NSString *description = [NSString stringWithFormat:@"The %@ property is mandatory to set for '%@' action item",
                               FB_ACTION_ITEM_KEY_TYPE, actionItem];
      if (error) {
        *error = [[FBErrorBuilder.builder withDescription:description] build];
      }
      return nil;
    }

    Class gestureItemClass = [gestureItemsMapping objectForKey:actionItemType];
    if (nil == gestureItemClass) {
      NSString *description = [NSString stringWithFormat:@"'%@' action item type '%@' is not supported. Only the following action item types are supported: %@",
                               actionId, actionItemType, supportedActionItemTypes];
      if (error) {
        *error = [[FBErrorBuilder.builder withDescription:description] build];
      }
      return nil;
    }

    if (gestureItemClass == FBPointerDownItem.class || gestureItemClass == FBPointerUpItem.class) {
      id button = actionItem[FB_ACTION_ITEM_KEY_BUTTON];
      if (nil != button && (!FBIsInteger(button) || [button doubleValue] < 0 || [button doubleValue] > 2)) {
        [[FBErrorBuilder.builder withDescription:@"Mouse button must be 0 (left), 1 (middle) or 2 (right)"] buildError:error];
        return nil;
      }
    }
    // Leading pauses advance the clock but cannot provide a position for a later relative move.
    if (chain.items.count == 0 && gestureItemClass == FBPointerPauseItem.class) {
      tick++;
      continue;
    }
    double tickBase = tick < self.tickBaseDurations.count ? self.tickBaseDurations[tick].doubleValue : 0;
    [self alignChain:chain toTick:tick++];
    FBW3CGestureItem *gestureItem = [[gestureItemClass alloc] initWithActionItem:FBItemWithInheritedDuration(actionItem, tickBase)
                                                                     application:self.application
                                                                    previousItem:[chain.items lastObject]
                                                                          offset:chain.durationOffset
                                                                           error:error];
    if (nil == gestureItem) {
      return nil;
    }

    [chain addItem:gestureItem];
  }

  if (tick > 0 && chain.items.count == 0) {
    return @[];
  }
  return [self pathsForChain:chain firstTick:tick - chain.items.count error:error];
}

- (void)alignChain:(FBBaseActionItemsChain *)chain toTick:(NSUInteger)tick
{
  if (nil != self.tickOffsets && tick < self.tickOffsets.count) {
    chain.durationOffset = self.tickOffsets[tick].doubleValue;
  }
}

static NSDictionary<NSString *, Class> *FBWheelItemsMapping(void)
{
  static NSDictionary<NSString *, Class> *result;
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    NSMutableDictionary<NSString *, Class> *itemsMapping = [NSMutableDictionary dictionary];
    for (Class cls in @[FBWheelScrollItem.class, FBWheelPauseItem.class]) {
      [itemsMapping setObject:cls forKey:[cls actionName]];
    }
    result = itemsMapping.copy;
  });
  return result;
}

/*! Validates the types of all the items and applies the preprocessing */
- (nullable NSArray<NSDictionary<NSString *, id> *> *)validatedWheelItemsOfAction:(NSDictionary<NSString *, id> *)actionDescription
                                                                      forActionId:(NSString *)actionId
                                                                            error:(NSError **)error
{
  NSArray<NSDictionary<NSString *, id> *> *actionItems = [actionDescription objectForKey:FB_KEY_ACTIONS];
  if (nil == actionItems || 0 == actionItems.count) {
    NSString *description = [NSString stringWithFormat:@"It is mandatory to have at least one item defined for each action. Action with id '%@' contains none", actionId];
    [[FBErrorBuilder.builder withDescription:description] buildError:error];
    return nil;
  }

  if ([actionDescription[FB_KEY_TYPE] isEqual:FB_ACTION_TYPE_NONE]) {
    // Already validated. Wheel pauses use the same timing and never dispatch input.
    return actionItems;
  }
  // The types must be checked before the preprocessing, which treats pointerCancel in its own way
  for (NSDictionary<NSString *, id> *actionItem in actionItems) {
    id actionItemType = [actionItem objectForKey:FB_ACTION_ITEM_KEY_TYPE];
    if (![actionItemType isKindOfClass:NSString.class] || nil == [FBWheelItemsMapping() objectForKey:actionItemType]) {
      NSString *description = [NSString stringWithFormat:@"'%@' action item type '%@' is not supported. Only the following action item types are supported: %@",
                               actionId, actionItemType, @[FB_ACTION_ITEM_TYPE_PAUSE, FB_ACTION_ITEM_TYPE_SCROLL]];
      [[FBErrorBuilder.builder withDescription:description] buildError:error];
      return nil;
    }
  }
  return [self preprocessedActionItemsWith:actionItems];
}

- (nullable NSArray<XCPointerEventPath *> *)eventPathsWithWheelAction:(NSDictionary<NSString *, id> *)actionDescription
                                                         forActionId:(NSString *)actionId
                                                               error:(NSError **)error
{
  NSArray<NSDictionary<NSString *, id> *> *processedItems = [self validatedWheelItemsOfAction:actionDescription
                                                                                  forActionId:actionId
                                                                                        error:error];
  if (nil == processedItems) {
    return nil;
  }

  FBW3CGestureItemsChain *chain = [[FBW3CGestureItemsChain alloc] init];
  NSUInteger tick = 0;
  for (NSDictionary<NSString *, id> *actionItem in processedItems) {
    if (!FBValidateWheelItem(actionItem, error)) {
      return nil;
    }
    Class itemClass = [FBWheelItemsMapping() objectForKey:[actionItem objectForKey:FB_ACTION_ITEM_KEY_TYPE]];
    double tickBase = nil != self.tickBaseDurations && tick < self.tickBaseDurations.count
      ? self.tickBaseDurations[tick].doubleValue : 0;
    [self alignChain:chain toTick:tick++];
    FBW3CGestureItem *item = [[itemClass alloc] initWithActionItem:FBItemWithInheritedDuration(actionItem, tickBase)
                                                       application:self.application
                                                      previousItem:[chain.items lastObject]
                                                            offset:chain.durationOffset
                                                             error:error];
    if (nil == item) {
      return nil;
    }
    [chain addItem:item];
  }

  return [self pathsForChain:chain firstTick:tick - chain.items.count error:error];
}

- (nullable NSArray<XCPointerEventPath *> *)eventPathsWithActionDescription:(NSDictionary<NSString *, id> *)actionDescription forActionId:(NSString *)actionId error:(NSError **)error
{
  id actionType = [actionDescription objectForKey:FB_KEY_TYPE];
  if ([actionType isEqual:FB_ACTION_TYPE_NONE]) {
    // All pauses are already accounted for in the tick schedule.
    return @[];
  }
  NSArray<NSString *> *supportedTypes = @[FB_ACTION_TYPE_POINTER, FB_ACTION_TYPE_KEY, FB_ACTION_TYPE_WHEEL, FB_ACTION_TYPE_NONE];
  if (![actionType isKindOfClass:NSString.class] || ![supportedTypes containsObject:actionType]) {
    NSString *description = [NSString stringWithFormat:@"Only actions of '%@' types are supported. '%@' is given instead for action with id '%@'", supportedTypes, actionType, actionId];
    if (error) {
      *error = [[FBErrorBuilder.builder withDescription:description] build];
    }
    return nil;
  }

  if ([actionType isEqualToString:FB_ACTION_TYPE_POINTER]) {
    return [self eventPathsWithGestureAction:actionDescription forActionId:actionId error:error];
  }

  if ([actionType isEqualToString:FB_ACTION_TYPE_WHEEL]) {
    return [self eventPathsWithWheelAction:actionDescription forActionId:actionId error:error];
  }

  return [self eventPathsWithKeyAction:actionDescription forActionId:actionId error:error];
}

- (BOOL)isKeyOnly
{
  NSUInteger keyboards = 0;
  for (NSDictionary *action in self.actions) {
    if (![action isKindOfClass:NSDictionary.class]) {
      return NO;
    }
    if ([action[FB_KEY_TYPE] isEqual:FB_ACTION_TYPE_KEY]) {
      keyboards++;
    } else if (![action[FB_KEY_TYPE] isEqual:FB_ACTION_TYPE_NONE]) {
      return NO;
    }
  }
  return keyboards == 1;
}

// Every physical key is either pressed or released: a repeated key down does not press
// the key again, and the NULL key releases all the pressed modifiers
- (BOOL)verifyPairedKeyItems:(NSArray<FBW3CKeyItem *> *)items
                       error:(NSError **)error
{
  NSMutableOrderedSet<FBKeyDownItem *> *pressedItems = [NSMutableOrderedSet orderedSet];
  NSMutableDictionary<NSString *, FBKeyDownItem *> *pressedByValue = [NSMutableDictionary dictionary];
  NSMutableSet<NSString *> *releasedByNull = [NSMutableSet set];
  for (FBW3CKeyItem *item in items) {
    if ([item isKindOfClass:FBKeyDownItem.class]) {
      FBKeyDownItem *downItem = (FBKeyDownItem *)item;
      [releasedByNull removeObject:downItem.value];
      if (nil == pressedByValue[downItem.value]) {
        pressedByValue[downItem.value] = downItem;
        [pressedItems addObject:downItem];
      }
      NSNumber *modifier = AMToMetaModifier(downItem.value);
      if (nil != modifier && 0 == modifier.unsignedIntValue) {
        for (NSString *value in pressedByValue.allKeys) {
          if ([AMToMetaModifier(value) unsignedIntValue] > 0) {
            [pressedItems removeObject:pressedByValue[value]];
            [pressedByValue removeObjectForKey:value];
            [releasedByNull addObject:value];
          }
        }
      }
    } else if ([item isKindOfClass:FBKeyUpItem.class]) {
      FBKeyUpItem *upItem = (FBKeyUpItem *)item;
      FBKeyDownItem *downItem = pressedByValue[upItem.value];
      if (nil == downItem && [releasedByNull containsObject:upItem.value]) {
        // The modifier has been already released by the NULL key
        [releasedByNull removeObject:upItem.value];
        continue;
      }
      if (nil == downItem) {
        NSString *description = [NSString stringWithFormat:@"Key Up action '%@' is not balanced with a preceding Key Down one in '%@'", upItem.value, upItem.actionItem];
        return [[FBErrorBuilder.builder withDescription:description] buildError:error];
      }
      [pressedByValue removeObjectForKey:upItem.value];
      [pressedItems removeObject:downItem];
    }
  }
  if (pressedItems.count > 0) {
    FBKeyDownItem *downItem = pressedItems.firstObject;
    NSString *description = [NSString stringWithFormat:@"Key Down action '%@' must have a closing Key Up successor in '%@'", downItem.value, downItem.actionItem];
    return [[FBErrorBuilder.builder withDescription:description] buildError:error];
  }
  return YES;
}

// Preserve the dedicated key dispatcher and its held modifiers. A pause concurrent with a
// key extends the tick after that key. Concurrent pauses contribute only their maximum.
- (NSDictionary *)keyActionWithPauses:(NSDictionary *)keyAction
{
  NSArray *items = [self preprocessedActionItemsWith:keyAction[FB_KEY_ACTIONS]];
  NSMutableArray *merged = [NSMutableArray array];
  for (NSUInteger tick = 0; tick < self.tickBaseDurations.count; tick++) {
    NSDictionary *item = tick < items.count ? items[tick] : nil;
    BOOL isPause = [item[FB_ACTION_ITEM_KEY_TYPE] isEqual:FB_ACTION_ITEM_TYPE_PAUSE];
    if (nil != item && !isPause) {
      [merged addObject:item];
    }
    NSNumber *duration = self.tickBaseDurations[tick];
    if (isPause || duration.doubleValue > 0) {
      [merged addObject:@{FB_ACTION_ITEM_KEY_TYPE: FB_ACTION_ITEM_TYPE_PAUSE, FB_ACTION_ITEM_KEY_DURATION: duration}];
    }
  }
  return @{FB_KEY_ACTIONS: merged};
}

// XCTest may switch between Unicode Hex Input and a layout-specific dead
// key sequence for each text record. Keep consecutive literal taps together
// to reduce layout switches. Only consume matching down/up pairs.
static NSString *FBUnicodeTap(NSArray<FBW3CKeyItem *> *items, NSUInteger index)
{
  if (index + 1 >= items.count || ![items[index] isKindOfClass:FBKeyDownItem.class]
      || ![items[index + 1] isKindOfClass:FBKeyUpItem.class]) {
    return nil;
  }
  NSString *value = ((FBKeyDownItem *)items[index]).value;
  if (![value isEqualToString:((FBKeyUpItem *)items[index + 1]).value]
      || (value.length == 1 && [value characterAtIndex:0] <= 0x7F)
      || nil != AMToMetaModifier(value) || nil != AMToSpecialKey(value)) {
    return nil;
  }
  return value.precomposedStringWithCanonicalMapping;
}

// Leave the index on the last key down consumed. Its matching key up
// needs no event because XCTest already releases each literal key.
static XCPointerEventPath *FBKeyPressPath(NSArray<FBW3CKeyItem *> *items, NSUInteger *index, NSUInteger modifiers)
{
  NSUInteger start = *index;
  NSMutableString *text = modifiers == 0 ? [FBUnicodeTap(items, start) mutableCopy] : nil;
  while (nil != text) {
    NSString *next = FBUnicodeTap(items, *index + 2);
    if (nil == next || text.length + next.length > FB_MAX_TEXT_UNITS_PER_BATCH) {
      break;
    }
    [text appendString:next];
    *index += 2;
  }
  if (start == *index) {
    FBKeyDownItem *key = (FBKeyDownItem *)items[start];
    key.offset = 0;
    return [key typeKey:key.value inEventPath:nil modifiers:modifiers];
  }
  // Leave one typing interval for the initial input source switch.
  XCPointerEventPath *path = [[XCPointerEventPath alloc] initForTextInput];
  [path typeText:text atOffset:1.0 / FB_TYPING_SPEED typingSpeed:FB_TYPING_SPEED shouldRedact:NO];
  return path;
}

- (nullable NSArray<FBKeyActionStep *> *)keyActionStepsWithError:(NSError **)error
{
  NSMutableDictionary<NSString *, NSDictionary<NSString *, id> *> *actionsMapping = [NSMutableDictionary new];
  NSArray<NSString *> *actionIds = [self validatedActionIdsWithMapping:actionsMapping error:error];
  if (nil == actionIds) {
    return nil;
  }
  if (0 == actionIds.count) {
    return @[];
  }
  NSString *actionId = actionIds.firstObject;
  NSDictionary *keyAction = actionsMapping[actionId];
  if (self.actions.count > 1) {
    [self updateTickScheduleWithActionsMapping:actionsMapping actionIds:actionIds];
    for (NSString *sourceId in actionIds) {
      if ([actionsMapping[sourceId][FB_KEY_TYPE] isEqual:FB_ACTION_TYPE_KEY]) {
        actionId = sourceId;
        keyAction = actionsMapping[sourceId];
        break;
      }
    }
    // Empty none sources are skipped during validation and leave no schedule to merge.
    if (nil != self.tickBaseDurations) {
      keyAction = [self keyActionWithPauses:keyAction];
      if (0 == [keyAction[FB_KEY_ACTIONS] count]) {
        return @[];
      }
    }
  }
  FBW3CKeyItemsChain *chain = [self keyItemsChainWithKeyAction:keyAction
                                                   forActionId:actionId
                                                         error:error];
  if (nil == chain) {
    return nil;
  }
  return [self stepsForKeyItems:chain.items.copy actionId:actionId error:error];
}

- (nullable NSArray<FBKeyActionStep *> *)stepsForKeyItems:(NSArray<FBW3CKeyItem *> *)items
                                                 actionId:(NSString *)actionId
                                                    error:(NSError **)error
{
  // Keep modifier changes in separate records. XCTest calculates modifier
  // events for a whole record upfront. Persistent state holds them across records.
  NSMutableArray<FBKeyActionStep *> *result = [NSMutableArray array];
  NSUInteger heldModifiers = 0;
  NSMutableSet<NSString *> *pressedModifierKeys = [NSMutableSet set];
  double totalPausesMs = 0;
  for (NSUInteger i = 0; i < items.count; i++) {
    FBW3CKeyItem *item = items[i];
    FBKeyActionStep *step = [FBKeyActionStep new];
    if ([item isKindOfClass:FBKeyPauseItem.class]) {
      double durationMs = ((FBKeyPauseItem *)item).duration;
      totalPausesMs += durationMs;
      if (totalPausesMs > MAX_KEY_ACTIONS_PAUSES_MS) {
        NSString *description = [NSString stringWithFormat:@"The total duration of pauses in '%@' must not exceed %@ seconds",
                                 actionId, @(MAX_KEY_ACTIONS_PAUSES_MS / 1000)];
        [[FBErrorBuilder.builder withDescription:description] buildError:error];
        return nil;
      }
      step.delay = durationMs / 1000.0;
      [result addObject:step];
      continue;
    }

    BOOL isKeyDown = [item isKindOfClass:FBKeyDownItem.class];
    NSString *value = isKeyDown ? ((FBKeyDownItem *)item).value : ((FBKeyUpItem *)item).value;
    NSNumber *modifier = AMToMetaModifier(value);
    XCSynthesizedEventRecord *record = [[XCSynthesizedEventRecord alloc] initWithName:@"W3C Key Action"];
    if (nil != modifier) {
      NSUInteger newModifiers = FBApplyModifier(pressedModifierKeys, value, modifier, isKeyDown);
      if (newModifiers == heldModifiers) {
        continue;
      }
      [record addPointerEventPath:[self.class modifiersPathWithFlags:newModifiers]];
      step.beginsPersistentState = 0 == heldModifiers;
      step.endsPersistentState = 0 == newModifiers;
      heldModifiers = newModifiers;
    } else if (isKeyDown) {
      XCPointerEventPath *path = FBKeyPressPath(items, &i, heldModifiers);
      if (0 == path.pointerEvents.count) {
        continue;
      }
      [record addPointerEventPath:path];
    } else {
      continue;
    }
    if (step.beginsPersistentState) {
      [self.class setPersistentState:@"beginsPersistentState" ofRecord:record];
    } else if (step.endsPersistentState) {
      [self.class setPersistentState:@"endsPersistentState" ofRecord:record];
    }
    step.record = record;
    [result addObject:step];
  }
  return result.copy;
}

- (BOOL)performKeyActionsWithError:(NSError **)error
{
  NSArray<FBKeyActionStep *> *steps = [self keyActionStepsWithError:error];
  if (nil == steps) {
    return NO;
  }

  BOOL areModifiersPressed = NO;
  // A single monotonic deadline for pauses and synthesis of all the records
  NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + MAX_KEY_ACTIONS_DURATION_SEC;
  @try {
    for (FBKeyActionStep *step in steps) {
      NSTimeInterval remaining = deadline - NSProcessInfo.processInfo.systemUptime;
      if (remaining <= 0 || (nil == step.record && step.delay > remaining)) {
        return [[[FBErrorBuilder builder]
                 withDescriptionFormat:@"Cannot perform actions within %@ seconds timeout", @(MAX_KEY_ACTIONS_DURATION_SEC)]
                buildError:error];
      }
      if (nil == step.record) {
        [NSThread sleepForTimeInterval:step.delay];
        continue;
      }
      areModifiersPressed |= step.beginsPersistentState;
      if (![AMXCUIDeviceWrapper.sharedDevice synthesizeEvent:step.record timeout:remaining error:error]) {
        return NO;
      }
      if (step.endsPersistentState) {
        areModifiersPressed = NO;
      }
    }
    return YES;
  } @finally {
    if (areModifiersPressed) {
      // Do not leave the modifiers pressed if something went wrong
      [AMXCUIDeviceWrapper.sharedDevice synthesizeEvent:[self.class modifiersReleaseRecord] error:nil];
    }
  }
}

+ (XCPointerEventPath *)modifiersPathWithFlags:(NSUInteger)flags
{
  XCPointerEventPath *path = [[XCPointerEventPath alloc] initForTextInput];
  // Presses/releases the actual modifier keys
  [path setModifiers:flags mergeWithCurrentModifierFlags:NO atOffset:0];
  return path;
}

+ (XCSynthesizedEventRecord *)modifiersReleaseRecord
{
  XCSynthesizedEventRecord *record = [[XCSynthesizedEventRecord alloc] initWithName:@"W3C Key Release"];
  [record addPointerEventPath:[self modifiersPathWithFlags:0]];
  [self setPersistentState:@"endsPersistentState" ofRecord:record];
  return record;
}

+ (void)setPersistentState:(NSString *)key ofRecord:(XCSynthesizedEventRecord *)record
{
  @try {
    [record setValue:@YES forKey:key];
  } @catch (NSException *exception) {
    [FBLogger logFmt:@"Cannot set '%@' for the event record: %@", key, exception.reason];
  }
}

- (nullable NSArray<NSString *> *)validatedActionIdsWithMapping:(NSMutableDictionary<NSString *, NSDictionary<NSString *, id> *> *)actionsMapping
                                                          error:(NSError **)error
{
  NSMutableArray<NSString *> *actionIds = [NSMutableArray new];
  for (NSDictionary<NSString *, id> *action in self.actions) {
    if (![action isKindOfClass:NSDictionary.class]) {
      [[FBErrorBuilder.builder withDescription:@"Expected an input source object"] buildError:error];
      return nil;
    }
    id actionId = [action objectForKey:FB_KEY_ID];
    if (![actionId isKindOfClass:NSString.class] || 0 == [actionId length]) {
      if (error) {
        NSString *description = [NSString stringWithFormat:@"The mandatory action %@ field is missing or empty for '%@'", FB_KEY_ID, action];
        *error = [[FBErrorBuilder.builder withDescription:description] build];
      }
      return nil;
    }
    if (nil != [actionsMapping objectForKey:actionId]) {
      if (error) {
        NSString *description = [NSString stringWithFormat:@"Action %@ '%@' is not unique for '%@'", FB_KEY_ID, actionId, action];
        *error = [[FBErrorBuilder.builder withDescription:description] build];
      }
      return nil;
    }
    NSArray<NSDictionary<NSString *, id> *> *actionItems = [action objectForKey:FB_KEY_ACTIONS];
    if (![actionItems isKindOfClass:NSArray.class]) {
      NSString *description = [NSString stringWithFormat:@"Expected an actions array for source '%@'", actionId];
      if (error) {
        *error = [[FBErrorBuilder.builder withDescription:description] build];
      }
      return nil;
    }
    // Reject malformed pauses at their source before a move or scroll inherits their duration.
    BOOL isNone = [action[FB_KEY_TYPE] isEqual:FB_ACTION_TYPE_NONE];
    for (NSDictionary *item in actionItems) {
      if (![item isKindOfClass:NSDictionary.class] || ![item[FB_ACTION_ITEM_KEY_TYPE] isKindOfClass:NSString.class]) {
        [[FBErrorBuilder.builder withDescriptionFormat:@"Expected a typed action for source '%@'", actionId] buildError:error];
        return nil;
      }
      BOOL isPause = [item[FB_ACTION_ITEM_KEY_TYPE] isEqual:FB_ACTION_ITEM_TYPE_PAUSE];
      if (isNone && !isPause) {
        [[FBErrorBuilder.builder withDescriptionFormat:@"Only pause is allowed for none source '%@'", actionId] buildError:error];
        return nil;
      }
      if (isPause && !FBValidateActionDuration(item, error)) {
        return nil;
      }
    }
    // Empty sources still reserve their id even though they contribute no ticks.
    actionsMapping[actionId] = action;
    if (0 == actionItems.count) {
      [FBLogger logFmt:@"Action items in the action id '%@' had an empty array. Skipping the action.", actionId];
      continue;
    }

    [actionIds addObject:actionId];
  }
  return actionIds.copy;
}

- (nullable XCSynthesizedEventRecord *)synthesizeWithError:(NSError **)error
{
  XCSynthesizedEventRecord *eventRecord = [[XCSynthesizedEventRecord alloc] initWithName:@"W3C Touch Action"];
  NSMutableDictionary<NSString *, NSDictionary<NSString *, id> *> *actionsMapping = [NSMutableDictionary new];
  NSArray<NSString *> *actionIds = [self validatedActionIdsWithMapping:actionsMapping error:error];
  if (nil == actionIds) {
    return nil;
  }
  [self updateTickScheduleWithActionsMapping:actionsMapping actionIds:actionIds];
  self.trailingDelay = 0;
  self.tickSteps = nil;
  NSUInteger inputCount = 0;
  for (NSString *actionId in actionIds) {
    if (![actionsMapping[actionId][FB_KEY_TYPE] isEqual:FB_ACTION_TYPE_NONE]) {
      inputCount++;
    }
  }
  if (inputCount > 1) {
    self.tickSteps = [NSMutableArray array];
    for (NSUInteger tick = 0; tick < self.tickBaseDurations.count; tick++) {
      [self.tickSteps addObject:[NSMutableArray array]];
    }
  }
  for (NSString *actionId in actionIds.copy) {
    NSDictionary<NSString *, id> *actionDescription = [actionsMapping objectForKey:actionId];
    NSArray<XCPointerEventPath *> *eventPaths = [self eventPathsWithActionDescription:actionDescription forActionId:actionId error:error];
    if (nil == eventPaths) {
      return nil;
    }
    for (XCPointerEventPath *eventPath in eventPaths) {
      [eventRecord addPointerEventPath:eventPath];
    }
  }
  if (nil != self.tickOffsets) {
    // The trailing pauses produce no events, but the command must not complete before they are over
    double lastEventEnd = 0;
    for (XCPointerEventPath *eventPath in eventRecord.eventPaths) {
      lastEventEnd = MAX(lastEventEnd, FBPathDuration(eventPath));
    }
    self.trailingDelay = MAX(0, FBMillisToSeconds(self.tickOffsets.lastObject.doubleValue) - lastEventEnd);
  }
  return eventRecord;
}

// W3C ticks: an item starts only after the longest items of the previous tick are over, whatever its source.
// Scrolls include setup time, and moves with omitted durations inherit the tick duration.
- (void)updateTickScheduleWithActionsMapping:(NSDictionary<NSString *, NSDictionary<NSString *, id> *> *)actionsMapping
                                   actionIds:(NSArray<NSString *> *)actionIds
{
  BOOL needsSchedule = NO;
  NSMutableArray<NSDictionary<NSString *, id> *> *sources = [NSMutableArray array];
  for (NSString *actionId in actionIds) {
    NSDictionary<NSString *, id> *action = [actionsMapping objectForKey:actionId];
    id actionType = [action objectForKey:FB_KEY_TYPE];
    BOOL isWheel = [actionType isEqual:FB_ACTION_TYPE_WHEEL];
    BOOL isKey = [actionType isEqual:FB_ACTION_TYPE_KEY];
    id actionItems = [action objectForKey:FB_KEY_ACTIONS];
    BOOL isNone = [actionType isEqual:FB_ACTION_TYPE_NONE];
    if ((!isNone && !isWheel && !isKey && ![actionType isEqual:FB_ACTION_TYPE_POINTER]) || ![actionItems isKindOfClass:NSArray.class]) {
      continue;
    }
    needsSchedule |= !isKey;
    NSArray *items = isNone ? actionItems : [self preprocessedActionItemsWith:actionItems];
    [sources addObject:@{@"items": items, @"wheel": @(isWheel), @"key": @(isKey)}];
  }
  self.tickOffsets = nil;
  self.tickBaseDurations = nil;
  if (needsSchedule || sources.count > 1) {
    NSArray<NSNumber *> *bases, *offsets;
    FBTickSchedule(sources, &bases, &offsets);
    self.tickBaseDurations = bases;
    self.tickOffsets = offsets;
  }
}

- (BOOL)verifyTotalDurationMs:(double)durationMs error:(NSError **)error
{
  if (FBMillisToSeconds(durationMs) <= MAX_KEY_ACTIONS_DURATION_SEC) {
    return YES;
  }
  return [[[FBErrorBuilder builder]
           withDescriptionFormat:@"Cannot perform actions within %@ seconds timeout", @(MAX_KEY_ACTIONS_DURATION_SEC)]
          buildError:error];
}

- (BOOL)dispatchPath:(XCPointerEventPath *)path timeout:(NSTimeInterval)timeout error:(NSError **)error
{
  XCSynthesizedEventRecord *record = [[XCSynthesizedEventRecord alloc] initWithName:@"W3C action"];
  [record addPointerEventPath:path];
  return [AMXCUIDeviceWrapper.sharedDevice synthesizeEvent:record timeout:timeout error:error];
}

- (BOOL)performSteps:(NSArray<FBW3CTickStep *> *)steps
          durationMs:(double)durationMs
            deadline:(NSTimeInterval)deadline
      pressedButtons:(nullable NSMutableSet<NSNumber *> *)pressedButtons
               error:(NSError **)error
{
  NSTimeInterval end = NSProcessInfo.processInfo.systemUptime + FBMillisToSeconds(durationMs);
  if (end > deadline) {
    return [[[FBErrorBuilder builder]
             withDescriptionFormat:@"Cannot perform actions within %@ seconds timeout", @(MAX_KEY_ACTIONS_DURATION_SEC)]
            buildError:error];
  }
  for (FBW3CTickStep *step in steps) {
    NSTimeInterval remaining = deadline - NSProcessInfo.processInfo.systemUptime;
    if (remaining <= 0) {
      return [[[FBErrorBuilder builder]
               withDescriptionFormat:@"Cannot perform actions within %@ seconds timeout", @(MAX_KEY_ACTIONS_DURATION_SEC)]
              buildError:error];
    }
    // A timeout waiting for completion can occur after the press reached the app.
    if ([step.item isKindOfClass:FBPointerDownItem.class]) {
      [pressedButtons addObject:((FBPointerDownItem *)step.item).button];
    }
    if (![self dispatchPath:step.path timeout:remaining error:error]) {
      return NO;
    }
    if ([step.item isKindOfClass:FBPointerUpItem.class]) {
      [pressedButtons removeObject:((FBPointerUpItem *)step.item).button];
    }
  }
  // The synchronous calls already consumed part or all of this tick's duration.
  NSTimeInterval delay = end - NSProcessInfo.processInfo.systemUptime;
  if (delay > 0) {
    [NSThread sleepForTimeInterval:delay];
  }
  return YES;
}

- (void)releaseButtonsAfterFailure:(NSSet<NSNumber *> *)buttons
{
  if (buttons.count == 0) {
    return;
  }
  CGEventRef cursor = CGEventCreate(NULL);
  if (!cursor) {
    [FBLogger logFmt:@"Cannot locate the cursor to release mouse buttons %@", buttons];
    return;
  }
  CGPoint position = CGEventGetLocation(cursor);
  CFRelease(cursor);
  for (NSNumber *button in buttons) {
    XCPointerEventPath *path = FBMousePathAtPosition(position);
    [path releaseButton:button.unsignedIntValue atOffset:FB_MIN_EVENT_DURATION clickCount:1];
    NSError *releaseError = nil;
    if (![self dispatchPath:path timeout:1 error:&releaseError]) {
      [FBLogger logFmt:@"Cannot release mouse button %@ after a failed action: %@", button, releaseError];
    }
  }
}

// XCTest blocks until a path completes. Send keys before timed motion in the same
// tick, but never move a key across a button event or an immediate cursor change.
static NSArray<FBW3CTickStep *> *FBStepsInDispatchOrder(NSArray<FBW3CTickStep *> *steps)
{
  if (steps.count < 2) {
    return steps;
  }
  NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:steps.count];
  NSMutableArray *motions = [NSMutableArray array];
  for (FBW3CTickStep *step in steps) {
    FBBaseActionItem *item = step.item;
    BOOL timedMove = [item isKindOfClass:FBPointerMoveItem.class]
      && ((FBPointerMoveItem *)item).duration > FB_MIN_EVENT_DURATION * 1000;
    if (timedMove || [item isKindOfClass:FBWheelScrollItem.class]) {
      [motions addObject:step];
      continue;
    }
    if (![item isKindOfClass:FBKeyDownItem.class]) {
      [ordered addObjectsFromArray:motions];
      [motions removeAllObjects];
    }
    [ordered addObject:step];
  }
  [ordered addObjectsFromArray:motions];
  return ordered;
}

// Dispatch the common part diagonally, then finish only the longer axis.
// Round once and subtract to conserve the exact signed integer delta.
static BOOL FBPairWheelAxes(FBWheelPlan *plan, NSDictionary *second)
{
  NSDictionary *first = plan.action;
  double x1 = [first[FB_ACTION_ITEM_KEY_DELTA_X] doubleValue];
  double y1 = [first[FB_ACTION_ITEM_KEY_DELTA_Y] doubleValue];
  double x2 = [second[FB_ACTION_ITEM_KEY_DELTA_X] doubleValue];
  double y2 = [second[FB_ACTION_ITEM_KEY_DELTA_Y] doubleValue];
  if (plan.paired || (x1 == 0) == (y1 == 0) || (x2 == 0) == (y2 == 0) || (x1 == 0) == (x2 == 0)) {
    return NO;
  }
  double firstMs = [first[FB_ACTION_ITEM_KEY_DURATION] doubleValue];
  double secondMs = [second[FB_ACTION_ITEM_KEY_DURATION] doubleValue];
  double commonMs = MIN(firstMs, secondMs);
  double extraMs = fabs(firstMs - secondMs);
  CGVector total = CGVectorMake(x1 + x2, y1 + y2);
  CGVector shared = total;
  if (extraMs > 0) {
    if (FBMillisToSeconds(MIN(commonMs, extraMs)) < FB_MIN_EVENT_DURATION) {
      return NO;
    }
    BOOL longerX = (firstMs > secondMs) == (x1 != 0);
    double *axis = longerX ? &shared.dx : &shared.dy;
    double full = *axis;
    *axis = round(full * (commonMs / MAX(firstMs, secondMs)));
    if (*axis == 0 || *axis == full) {
      return NO;
    }
  }
  plan.paired = YES;
  plan.firstDelta = shared;
  plan.remainingDelta = CGVectorMake(total.dx - shared.dx, total.dy - shared.dy);
  plan.firstDuration = MAX(FBMillisToSeconds(commonMs), FB_MIN_EVENT_DURATION);
  plan.remainingDuration = FBMillisToSeconds(extraMs);
  return YES;
}

// Only viewport coordinates can be compared before resolving element origins.
// A nil result means that the previous plan absorbed this action.
static FBWheelPlan *FBNextWheelPlan(FBWheelPlan *previous, NSDictionary *action, BOOL isOpeningPair)
{
  FBWheelPlan *plan = [FBWheelPlan new];
  plan.action = action;
  plan.setup = FB_SCROLL_SETTLE_OFFSET;
  NSDictionary *prior = previous.action;
  if (!prior || ![(prior[FB_ACTION_ITEM_KEY_ORIGIN] ?: FB_ORIGIN_TYPE_VIEWPORT) isEqual:FB_ORIGIN_TYPE_VIEWPORT]
      || ![(action[FB_ACTION_ITEM_KEY_ORIGIN] ?: FB_ORIGIN_TYPE_VIEWPORT) isEqual:FB_ORIGIN_TYPE_VIEWPORT]) {
    return plan;
  }
  if (![prior[FB_ACTION_ITEM_KEY_X] isEqual:action[FB_ACTION_ITEM_KEY_X]]
      || ![prior[FB_ACTION_ITEM_KEY_Y] isEqual:action[FB_ACTION_ITEM_KEY_Y]]) {
    // Only shorten the first path of the request. A third target must not
    // shorten the second path, nor can a later tick assume an idle cursor.
    if (isOpeningPair) {
      previous.setup = FB_SCROLL_INITIAL_ANCHOR_OFFSET;
    }
    previous.anchorAtTarget = YES;
    plan.anchorAtTarget = YES;
    plan.setup = FB_SCROLL_RETARGET_OFFSET;
  } else if (FBPairWheelAxes(previous, action)) {
    previous.anchorAtTarget = YES;
    return nil;
  }
  return plan;
}

- (nullable FBW3CTickStep *)wheelStepForPlan:(FBWheelPlan *)plan error:(NSError **)error
{
  FBWheelScrollItem *item = [[FBWheelScrollItem alloc] initWithActionItem:plan.action
                                                            application:self.application
                                                           previousItem:nil
                                                                 offset:0
                                                                  error:error];
  if (!item) {
    return nil;
  }
  item.plan = plan;
  FBW3CTickStep *step = [FBW3CTickStep new];
  step.item = item;
  step.path = [item addToEventPath:nil allItems:@[item] currentItemIndex:0 error:error].firstObject;
  return step.path ? step : nil;
}

// An initial pointer move cannot be a drag. When the next scroll targets
// its endpoint, reuse the move and keep XCTest's cursor settling interval.
static void FBShareWheelPositioning(NSMutableArray<FBW3CTickStep *> *steps)
{
  NSUInteger count = 0;
  for (NSUInteger i = 0; i < steps.count; i++) {
    FBW3CTickStep *step = steps[i];
    if (i + 1 < steps.count && [step.item isKindOfClass:FBPointerMoveItem.class]
        && [steps[i + 1].item isKindOfClass:FBWheelScrollItem.class]) {
      FBPointerMoveItem *move = (FBPointerMoveItem *)step.item;
      FBWheelScrollItem *scroll = (FBWheelScrollItem *)steps[i + 1].item;
      if (!move.previousItem && CGPointEqualToPoint(move.atPosition, scroll.atPosition)) {
        NSTimeInterval settle = FB_SCROLL_SETTLE_OFFSET - FB_SCROLL_MOVE_DURATION;
        NSTimeInterval offset = MAX(FB_SCROLL_SETTLE_OFFSET, FBPathDuration(step.path) + settle);
        [scroll appendScrollToPath:step.path atOffset:offset];
        i++;
      }
    }
    steps[count++] = step;
  }
  [steps removeObjectsInRange:NSMakeRange(count, steps.count - count)];
}

// Prepare once so timeout validation and dispatch use the same paths.
- (BOOL)prepareMixedTicksWithError:(NSError **)error
{
  for (NSMutableArray<FBW3CTickStep *> *tick in self.tickSteps) {
    if (tick.count < 2) {
      continue;
    }
    NSArray *ordered = FBStepsInDispatchOrder(tick);
    [tick removeAllObjects];
    FBWheelPlan *previous = nil;
    for (FBW3CTickStep *step in ordered) {
      if ([step.item isKindOfClass:FBWheelScrollItem.class]) {
        BOOL openingPair = tick == self.tickSteps.firstObject && tick.count == 1;
        FBWheelPlan *plan = FBNextWheelPlan(previous, step.item.actionItem, openingPair);
        if (!plan) {
          continue;
        }
        FBWheelScrollItem *wheel = (FBWheelScrollItem *)step.item;
        if (openingPair && [tick.firstObject.item isKindOfClass:FBPointerMoveItem.class]
            && [(plan.action[FB_ACTION_ITEM_KEY_ORIGIN] ?: FB_ORIGIN_TYPE_VIEWPORT) isEqual:FB_ORIGIN_TYPE_VIEWPORT]) {
          // The path built before dispatch used the cursor position before the move.
          // Start the first scroll at its own target, not that stale position.
          plan.anchorAtTarget = YES;
          plan.setup = FB_SCROLL_INITIAL_ANCHOR_OFFSET;
        }
        wheel.plan = plan;
        previous = plan;
      } else {
        previous = nil;
      }
      [tick addObject:step];
    }
    for (FBW3CTickStep *step in tick) {
      if ([step.item isKindOfClass:FBWheelScrollItem.class]) {
        FBWheelScrollItem *wheel = (FBWheelScrollItem *)step.item;
        if (wheel.plan.anchorAtTarget) {
          step.path = [wheel addToEventPath:nil allItems:@[wheel] currentItemIndex:0 error:error].firstObject;
          if (!step.path) {
            return NO;
          }
        }
      }
    }
    FBShareWheelPositioning(tick);
  }
  return YES;
}

// The original tick offsets include a nominal 200 ms wheel setup. Once the
// paths are prepared, use their actual cost and still honor concurrent pauses.
- (double)mixedTickDurationMs:(NSUInteger)tick
{
  double dispatchMs = 0;
  for (FBW3CTickStep *step in self.tickSteps[tick]) {
    dispatchMs += FBPathDuration(step.path) * 1000;
  }
  return MAX(dispatchMs, self.tickBaseDurations[tick].doubleValue);
}

- (double)minimumMixedDurationMs
{
  double total = 0;
  for (NSUInteger tick = 0; tick < self.tickSteps.count; tick++) {
    total += [self mixedTickDurationMs:tick];
  }
  return total;
}

- (BOOL)performMixedActionsUntil:(NSTimeInterval)deadline error:(NSError **)error
{
  NSMutableSet<NSNumber *> *pressedButtons = [NSMutableSet set];
  BOOL completed = NO;
  @try {
    for (NSUInteger tick = 0; tick < self.tickSteps.count; tick++) {
      if (![self performSteps:self.tickSteps[tick]
                   durationMs:[self mixedTickDurationMs:tick]
                     deadline:deadline
               pressedButtons:pressedButtons
                        error:error]) {
        return NO;
      }
    }
    completed = YES;
    return YES;
  } @finally {
    if (!completed) {
      [self releaseButtonsAfterFailure:pressedButtons];
    }
  }
}

- (BOOL)performActionsWithError:(NSError **)error
{
  if (self.isKeyOnly) {
    return [self performKeyActionsWithError:error];
  }
  if (self.isWheelOnly) {
    return [self performWheelActionsWithError:error];
  }
  NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + MAX_KEY_ACTIONS_DURATION_SEC;
  XCSynthesizedEventRecord *eventRecord = [self synthesizeWithError:error];
  if (nil == eventRecord) {
    return NO;
  }
  // The pauses must fit into the same budget as in the wheel-only requests, and nothing is dispatched otherwise
  BOOL mixed = eventRecord.eventPaths.count > 1;
  if (mixed && ![self prepareMixedTicksWithError:error]) {
    return NO;
  }
  double minimumMs = mixed ? self.minimumMixedDurationMs : self.tickOffsets.lastObject.doubleValue;
  if (![self verifyTotalDurationMs:minimumMs error:error]) {
    return NO;
  }
  if (mixed) {
    return [self performMixedActionsUntil:deadline error:error];
  }
  // The building of the record could have spent a part of the budget
  NSTimeInterval remaining = deadline - NSProcessInfo.processInfo.systemUptime;
  if (remaining <= 0) {
    return [[[FBErrorBuilder builder]
             withDescriptionFormat:@"Cannot perform actions within %@ seconds timeout", @(MAX_KEY_ACTIONS_DURATION_SEC)]
            buildError:error];
  }
  // A record without events (the pauses only) is not synthesized
  if (eventRecord.eventPaths.count > 0 &&
      ![AMXCUIDeviceWrapper.sharedDevice synthesizeEvent:eventRecord timeout:remaining error:error]) {
    return NO;
  }
  if (self.trailingDelay > 0) {
    remaining = deadline - NSProcessInfo.processInfo.systemUptime;
    if (self.trailingDelay > remaining) {
      return [[[FBErrorBuilder builder]
               withDescriptionFormat:@"Cannot perform actions within %@ seconds timeout", @(MAX_KEY_ACTIONS_DURATION_SEC)]
              buildError:error];
    }
    [NSThread sleepForTimeInterval:self.trailingDelay];
  }
  return YES;
}

- (BOOL)isWheelOnly
{
  BOOL hasWheel = NO;
  for (NSDictionary *action in self.actions) {
    if (![action isKindOfClass:NSDictionary.class]) {
      return NO;
    }
    if ([action[FB_KEY_TYPE] isEqual:FB_ACTION_TYPE_WHEEL]) {
      hasWheel = YES;
    } else if (![action[FB_KEY_TYPE] isEqual:FB_ACTION_TYPE_NONE]) {
      return NO;
    }
  }
  return hasWheel;
}

- (nullable NSArray<NSArray<NSDictionary<NSString *, id> *> *> *)validatedWheelSourcesWithError:(NSError **)error
{
  NSMutableDictionary<NSString *, NSDictionary<NSString *, id> *> *actionsMapping = [NSMutableDictionary new];
  NSArray<NSString *> *actionIds = [self validatedActionIdsWithMapping:actionsMapping error:error];
  if (nil == actionIds) {
    return nil;
  }
  NSMutableArray<NSArray<NSDictionary<NSString *, id> *> *> *sources = [NSMutableArray array];
  for (NSString *actionId in actionIds) {
    NSArray<NSDictionary<NSString *, id> *> *items = [self validatedWheelItemsOfAction:actionsMapping[actionId]
                                                                           forActionId:actionId
                                                                                 error:error];
    if (nil == items) {
      return nil;
    }
    // Nothing must be dispatched if any of the later items is malformed
    for (NSDictionary<NSString *, id> *item in items) {
      if (!FBValidateWheelItem(item, error)) {
        return nil;
      }
    }
    [sources addObject:items];
  }
  return sources;
}

// Keep element origins unresolved until their tick. Pauses are already in the
// schedule and never separate two scrolls within the same tick.
static NSArray<NSArray<FBWheelPlan *> *> *FBWheelTicks(NSArray<NSArray<NSDictionary *> *> *sources,
                                                        NSArray<NSNumber *> *tickBases)
{
  NSMutableArray<NSMutableArray<FBWheelPlan *> *> *ticks = [NSMutableArray array];
  for (NSUInteger i = 0; i < tickBases.count; i++) {
    [ticks addObject:[NSMutableArray array]];
  }
  for (NSArray *items in sources) {
    for (NSUInteger i = 0; i < items.count; i++) {
      if (!FBIsScrollItem(items[i], YES)) {
        continue;
      }
      NSDictionary *scroll = FBItemWithInheritedDuration(items[i], tickBases[i].doubleValue);
      NSMutableArray *tick = ticks[i];
      FBWheelPlan *plan = FBNextWheelPlan(tick.lastObject, scroll, i == 0 && tick.count == 1);
      if (plan) {
        [tick addObject:plan];
      }
    }
  }
  return ticks;
}

static double FBMinimumWheelDurationMs(NSArray<NSArray<FBWheelPlan *> *> *ticks, NSArray<NSNumber *> *offsets)
{
  double total = 0;
  for (NSUInteger i = 0; i < ticks.count; i++) {
    double dispatchMs = 0;
    for (FBWheelPlan *plan in ticks[i]) {
      double duration = plan.paired ? plan.firstDuration + plan.remainingDuration
        : MAX(FBMillisToSeconds([plan.action[FB_ACTION_ITEM_KEY_DURATION] doubleValue]), FB_MIN_EVENT_DURATION);
      dispatchMs += (plan.setup + duration) * 1000;
    }
    total += MAX(dispatchMs, offsets[i + 1].doubleValue - offsets[i].doubleValue);
  }
  return total;
}

// Every tick is performed on its own, so the positions of the elements are resolved when the tick starts,
// and not before the previous scrolls, which could have moved them
- (BOOL)performWheelActionsWithError:(NSError **)error
{
  NSArray<NSArray<NSDictionary<NSString *, id> *> *> *sources = [self validatedWheelSourcesWithError:error];
  if (!sources) {
    return NO;
  }
  NSMutableArray<NSDictionary<NSString *, id> *> *scheduleSources = [NSMutableArray array];
  for (NSArray<NSDictionary<NSString *, id> *> *items in sources) {
    [scheduleSources addObject:@{@"items": items, @"wheel": @YES, @"key": @NO}];
  }
  NSArray<NSNumber *> *tickBases, *tickOffsets;
  FBTickSchedule(scheduleSources, &tickBases, &tickOffsets);
  NSArray<NSArray<FBWheelPlan *> *> *ticks = FBWheelTicks(sources, tickBases);
  if (![self verifyTotalDurationMs:FBMinimumWheelDurationMs(ticks, tickOffsets) error:error]) {
    return NO;
  }

  NSTimeInterval deadline = NSProcessInfo.processInfo.systemUptime + MAX_KEY_ACTIONS_DURATION_SEC;
  for (NSUInteger tick = 0; tick < ticks.count; ++tick) {
    NSMutableArray<FBW3CTickStep *> *steps = [NSMutableArray array];
    for (FBWheelPlan *plan in ticks[tick]) {
      FBW3CTickStep *step = [self wheelStepForPlan:plan error:error];
      if (!step) {
        return NO;
      }
      [steps addObject:step];
    }
    double durationMs = tickOffsets[tick + 1].doubleValue - tickOffsets[tick].doubleValue;
    if (![self performSteps:steps durationMs:durationMs deadline:deadline pressedButtons:nil error:error]) {
      return NO;
    }
  }
  return YES;
}

@end
