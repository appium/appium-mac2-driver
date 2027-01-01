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

#import <XCTest/XCTest.h>

#import "FBW3CActionsSynthesizer.h"
#import "XCPointerEvent.h"
#import "XCPointerEventPath.h"
#import "XCSynthesizedEventRecord.h"

@interface FBKeyActionStep : NSObject
@property (nullable, nonatomic) XCSynthesizedEventRecord *record;
@property (nonatomic) NSTimeInterval delay;
@end

@interface FBW3CActionsSynthesizer (AMW3CKeyActionsTests)
- (nullable NSArray<FBKeyActionStep *> *)keyActionStepsWithError:(NSError **)error;
@end

static NSDictionary<NSString *, id> *Down(NSString *value) { return @{@"type": @"keyDown", @"value": value}; }
static NSDictionary<NSString *, id> *Up(NSString *value) { return @{@"type": @"keyUp", @"value": value}; }

@interface AMFailingActionsSynthesizer : FBW3CActionsSynthesizer
@property (nonatomic) NSUInteger failAt;
@property (nonatomic) NSMutableArray<XCPointerEventPath *> *sent;
@end

@implementation AMFailingActionsSynthesizer
- (BOOL)dispatchPath:(XCPointerEventPath *)path timeout:(NSTimeInterval)timeout error:(NSError **)error
{
  [self.sent addObject:path];
  if (self.sent.count == self.failAt) {
    if (error) {
      *error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    }
    return NO;
  }
  return YES;
}
@end

@interface AMW3CKeyActionsTests : XCTestCase
@end

@implementation AMW3CKeyActionsTests

// Compact representation of steps: 'delay:sec', 'mod:flags', 'text:string' or 'key@flags'
- (nullable NSArray<NSString *> *)planForItems:(NSArray<NSDictionary<NSString *, id> *> *)items
                                         error:(NSError **)error
{
  NSArray *actions = @[@{@"type": @"key", @"id": @"keyboard", @"actions": items}];
  return [self planForActions:actions error:error];
}

- (nullable NSArray<NSString *> *)planForActions:(NSArray *)actions error:(NSError **)error
{
  FBW3CActionsSynthesizer *synthesizer = [[FBW3CActionsSynthesizer alloc] initWithActions:actions
                                                                           forApplication:(id)nil
                                                                             elementCache:nil
                                                                                    error:error];
  NSArray<FBKeyActionStep *> *steps = [synthesizer keyActionStepsWithError:error];
  if (nil == steps) {
    return nil;
  }
  NSMutableArray<NSString *> *result = [NSMutableArray array];
  for (FBKeyActionStep *step in steps) {
    if (nil == step.record) {
      [result addObject:[NSString stringWithFormat:@"delay:%@", @(step.delay)]];
      continue;
    }
    for (XCPointerEventPath *path in step.record.eventPaths) {
      for (XCPointerEvent *event in path.pointerEvents) {
        if (event.string != nil) {
          [result addObject:[@"text:" stringByAppendingString:event.string]];
          continue;
        }
        [result addObject:nil == event.key
         ? [NSString stringWithFormat:@"mod:%@", @(event.keyModifierFlags)]
         : [NSString stringWithFormat:@"%@@%@", event.key, @(event.keyModifierFlags)]];
      }
    }
  }
  return result.copy;
}

- (void)assertItems:(NSArray<NSDictionary<NSString *, id> *> *)items plan:(NSArray<NSString *> *)expected
{
  NSError *error;
  XCTAssertEqualObjects([self planForItems:items error:&error], expected, @"%@", error);
}

- (void)assertItemsAreRejected:(NSArray<NSDictionary<NSString *, id> *> *)items message:(NSString *)message
{
  NSError *error;
  XCTAssertNil([self planForItems:items error:&error]);
  XCTAssertTrue([error.localizedDescription containsString:message], @"%@", error);
}

- (void)testEmptyNoneSourceDoesNotSuppressKeyEvents
{
  NSDictionary *keyboard = @{@"type": @"key", @"id": @"keyboard", @"actions": @[Down(@"a"), Up(@"a")]};
  NSDictionary *empty = @{@"type": @"none", @"id": @"clock", @"actions": @[]};
  NSError *error = nil;
  NSArray *actions = @[empty, keyboard];
  XCTAssertEqualObjects([self planForActions:actions error:&error], @[@"a@0"], @"%@", error);
}

- (void)testInvalidKeyPauseIsRejectedBeforeMerging
{
  for (id duration in @[@250.5, @YES, @"10", NSNull.null, @-1]) {
    NSDictionary *pause = @{@"type": @"pause", @"duration": duration};
    NSError *error = nil;
    XCTAssertNil([self planForItems:@[pause] error:&error]);
    XCTAssertNotNil(error);
  }
}

- (void)testNoneSourcePreservesHeldModifiersAndTrailingPauses
{
  NSString *shift = @"\uE008";
  NSDictionary *keyboard = @{@"type": @"key", @"id": @"keyboard", @"actions": @[
    Down(shift), Down(@"a"), Up(@"a"), @{@"type": @"pause", @"duration": @100}, Up(shift)]};
  NSDictionary *clock = @{@"type": @"none", @"id": @"clock", @"actions": @[
    @{@"type": @"pause", @"duration": @200}, @{@"type": @"pause"}, @{@"type": @"pause"},
    @{@"type": @"pause", @"duration": @50}, @{@"type": @"pause"}, @{@"type": @"pause", @"duration": @300}]};
  NSArray *expected = @[[NSString stringWithFormat:@"mod:%@", @(XCUIKeyModifierShift)], @"delay:0.2",
                        [NSString stringWithFormat:@"a@%@", @(XCUIKeyModifierShift)], @"delay:0.1",
                        @"mod:0", @"delay:0.3"];
  NSError *error = nil;
  XCTAssertEqualObjects(([self planForActions:@[clock, keyboard] error:&error]), expected, @"%@", error);
  XCTAssertEqualObjects(([self planForActions:@[keyboard, clock] error:&error]), expected, @"%@", error);
}

- (nullable XCSynthesizedEventRecord *)mixedRecordForKeys:(NSArray *)keys error:(NSError **)error
{
  NSDictionary *pause = @{@"type": @"pause", @"duration": @100};
  NSArray *actions = @[
    @{@"type": @"pointer", @"id": @"mouse", @"actions": @[pause, pause, pause, pause]},
    @{@"type": @"key", @"id": @"keyboard", @"actions": keys},
  ];
  FBW3CActionsSynthesizer *synthesizer = [[FBW3CActionsSynthesizer alloc] initWithActions:actions
                                                                           forApplication:(id)nil
                                                                             elementCache:nil
                                                                                    error:error];
  return [synthesizer synthesizeWithError:error];
}

// Stop at the requested record so tests can inspect dispatch order without waiting for a long tick.
- (NSArray<XCPointerEventPath *> *)pathsUntilFailure:(NSUInteger)failAt actions:(NSArray *)actions
{
  NSError *error = nil;
  AMFailingActionsSynthesizer *synth = [[AMFailingActionsSynthesizer alloc] initWithActions:actions
                                                                            forApplication:(id)nil
                                                                              elementCache:nil
                                                                                     error:&error];
  synth.sent = [NSMutableArray array];
  synth.failAt = failAt;
  XCTAssertFalse([synth performActionsWithError:&error]);
  if (synth.sent.count == 0) {
    XCTAssertTrue([error.localizedDescription containsString:@"seconds timeout"], @"%@", error);
  } else {
    XCTAssertEqual(error.code, NSURLErrorTimedOut);
  }
  return synth.sent;
}

- (void)testSameTickKeysPreserveOrderBeforeInheritedMotion
{
  NSDictionary *move = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": @30, @"y": @50},
  ]};
  NSDictionary *pause = @{@"type": @"none", @"id": @"clock", @"actions": @[
    @{@"type": @"pause", @"duration": @200000},
  ]};
  NSDictionary *a = @{@"type": @"key", @"id": @"one", @"actions": @[Down(@"a"), Up(@"a")]};
  NSDictionary *b = @{@"type": @"key", @"id": @"two", @"actions": @[Down(@"b"), Up(@"b")]};
  // The pause overlaps the move and must not count twice against the timeout.
  NSArray<XCPointerEventPath *> *paths = [self pathsUntilFailure:3 actions:@[move, a, pause, b]];
  XCTAssertEqual(paths.count, 3);
  if (paths.count == 3) {
    XCPointerEvent *first = paths[0].pointerEvents.firstObject;
    XCPointerEvent *second = paths[1].pointerEvents.firstObject;
    XCTAssertEqualObjects(first.key, @"a");
    XCTAssertEqualObjects(second.key, @"b");
  }
}

- (void)testSameTickKeyDoesNotOvertakeImmediateMove
{
  NSDictionary *move = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": @30, @"y": @50, @"duration": @0},
  ]};
  NSDictionary *key = @{@"type": @"key", @"id": @"keys", @"actions": @[Down(@"a"), Up(@"a")]};
  NSArray<XCPointerEventPath *> *paths = [self pathsUntilFailure:2 actions:@[move, key]];
  XCTAssertEqual(paths.count, 2);
  XCPointerEvent *last = paths.lastObject.pointerEvents.firstObject;
  XCTAssertEqualObjects(last.key, @"a");
}

- (void)testMixedPreflightIncludesPositioningBetweenMoves
{
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": @30, @"y": @50, @"duration": @2},
    @{@"type": @"pointerMove", @"x": @40, @"y": @50, @"duration": @299997},
  ]};
  NSDictionary *keys = @{@"type": @"key", @"id": @"keys", @"actions": @[Down(@"a"), Up(@"a")]};
  // The extra 2 ms positioning move takes the request from 299999 ms to 300001 ms.
  XCTAssertEqual(([self pathsUntilFailure:1 actions:@[mouse, keys]].count), 0);
}

- (void)testWheelAxesShareOneDispatchAndTimeoutBudget
{
  NSDictionary *horizontal = @{@"type": @"wheel", @"id": @"x", @"actions": @[
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @80, @"deltaY": @0, @"duration": @160000},
  ]};
  NSDictionary *vertical = @{@"type": @"wheel", @"id": @"y", @"actions": @[
    @{@"type": @"scroll", @"origin": @"viewport", @"x": @10, @"y": @20, @"deltaX": @0, @"deltaY": @(-40)},
  ]};
  // Two separate paths would exceed 300 s. The implicit duration must inherit before combining.
  for (NSArray *sources in @[@[horizontal, vertical], @[vertical, horizontal]]) {
    NSArray *paths = [self pathsUntilFailure:1 actions:sources];
    XCTAssertEqual(paths.count, 1);
    XCPointerEventPath *path = paths.firstObject;
    XCPointerEvent *scroll = path.pointerEvents.lastObject;
    XCTAssertEqual(scroll.deltaVector.dx, -80);
    XCTAssertEqual(scroll.deltaVector.dy, 40);
    XCTAssertEqualWithAccuracy(scroll.duration, 160, 0.0001);
  }
}

- (void)testUnequalWheelAxesFinishAtTheirOwnDurations
{
  NSDictionary *horizontal = @{@"type": @"wheel", @"id": @"x", @"actions": @[
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @(-13), @"deltaY": @0, @"duration": @500},
  ]};
  NSDictionary *vertical = @{@"type": @"wheel", @"id": @"y", @"actions": @[
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @0, @"deltaY": @40, @"duration": @200},
  ]};
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": @10, @"y": @20, @"duration": @100},
  ]};
  for (NSArray *sources in @[@[horizontal, vertical], @[vertical, horizontal], @[mouse, vertical, horizontal]]) {
    XCPointerEventPath *path = [self pathsUntilFailure:1 actions:sources].firstObject;
    NSPredicate *scroll = [NSPredicate predicateWithBlock:^BOOL(XCPointerEvent *event, NSDictionary *bindings) {
      return event.deltaVector.dx != 0 || event.deltaVector.dy != 0;
    }];
    NSArray<XCPointerEvent *> *events = [path.pointerEvents filteredArrayUsingPredicate:scroll];
    XCTAssertEqual(events.count, 2);
    XCTAssertEqualWithAccuracy(events.firstObject.offset, 0.2, 0.0001);
    XCTAssertEqualWithAccuracy(events.firstObject.duration, 0.2, 0.0001);
    XCTAssertEqual(events.firstObject.deltaVector.dx, 5);
    XCTAssertEqual(events.firstObject.deltaVector.dy, -40);
    XCTAssertEqualWithAccuracy(events.lastObject.offset, 0.4, 0.0001);
    XCTAssertEqualWithAccuracy(events.lastObject.duration, 0.3, 0.0001);
    XCTAssertEqual(events.lastObject.deltaVector.dx, 8);
    XCTAssertEqual(events.lastObject.deltaVector.dy, 0);
  }
}

- (void)testUnequalVerticalWheelUsesOneTimeoutBudget
{
  NSDictionary *horizontal = @{@"type": @"wheel", @"id": @"x", @"actions": @[
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @5, @"deltaY": @0, @"duration": @120000},
  ]};
  NSDictionary *vertical = @{@"type": @"wheel", @"id": @"y", @"actions": @[
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @0, @"deltaY": @(-50), @"duration": @200000},
  ]};
  XCPointerEventPath *path = [self pathsUntilFailure:1 actions:@[horizontal, vertical]].firstObject;
  XCPointerEvent *last = path.pointerEvents.lastObject;
  XCTAssertEqual(last.deltaVector.dy, 20);
  XCTAssertEqualWithAccuracy(last.offset, 120.2, 0.0001);
  XCTAssertEqualWithAccuracy(last.duration, 80, 0.0001);
}

- (void)testWheelRetargetingKeepsTheGapAtEveryNewTarget
{
  NSMutableArray *sources = [NSMutableArray array];
  for (NSNumber *x in @[@10, @20, @30]) {
    [sources addObject:@{@"type": @"wheel", @"id": x.stringValue, @"actions": @[
      @{@"type": @"scroll", @"x": x, @"y": @20, @"deltaX": @0, @"deltaY": @5, @"duration": @200},
    ]}];
  }
  NSArray<XCPointerEventPath *> *paths = [self pathsUntilFailure:3 actions:sources];
  XCTAssertEqual(paths.count, 3);
  for (NSUInteger i = 0; i < paths.count; i++) {
    XCPointerEvent *scroll = paths[i].pointerEvents.lastObject;
    XCTAssertEqualWithAccuracy(scroll.offset, i == 0 ? 0.12 : 0.30, 0.0001);
    XCTAssertEqualWithAccuracy(scroll.duration, 0.2, 0.0001);
  }
}

- (void)testOpeningMoveAndScrollUseActualSetupWithoutShorteningPauses
{
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": @10, @"y": @20, @"duration": @0},
  ]};
  NSDictionary *wheel = @{@"type": @"wheel", @"id": @"wheel", @"actions": @[
    @{@"type": @"scroll", @"x": @30, @"y": @20, @"deltaX": @0, @"deltaY": @5, @"duration": @299650},
  ]};
  // 2 + 120 + 299650 ms plus the following 200 ms pause fits the budget.
  // A longer concurrent pause must still push the request over the limit.
  for (NSNumber *pause in @[@0, @299900]) {
    NSDictionary *clock = @{@"type": @"none", @"id": @"clock", @"actions": @[
      @{@"type": @"pause", @"duration": pause}, @{@"type": @"pause", @"duration": @200},
    ]};
    NSArray *sources = @[mouse, wheel, clock];
    XCTAssertEqual([self pathsUntilFailure:1 actions:sources].count, pause.intValue == 0 ? 1 : 0);
  }
}

- (void)testWheelRetargetingIsIncludedInPreflight
{
  // The opening pair needs 120 + 300 ms. The same pair after a pause needs 200 + 300 ms.
  for (NSNumber *delayFirstTick in @[@NO, @YES]) {
    NSMutableArray *sources = [NSMutableArray array];
    for (NSNumber *y in @[@20, @25]) {
      NSMutableArray *items = [NSMutableArray array];
      if (delayFirstTick.boolValue) {
        [items addObject:@{@"type": @"pause"}];
      }
      [items addObject:@{@"type": @"scroll", @"x": @10, @"y": y, @"deltaX": @0,
                         @"deltaY": @5, @"duration": @149775}];
      [sources addObject:@{@"type": @"wheel", @"id": y.stringValue, @"actions": items}];
    }
    // 299550 ms of scrolling fits only with the shorter opening setup.
    XCTAssertEqual([self pathsUntilFailure:1 actions:sources].count, delayFirstTick.boolValue ? 0 : 1);
  }
}

- (void)testIncompatibleWheelAxesStaySeparate
{
  NSDictionary *horizontal = @{@"type": @"wheel", @"id": @"x", @"actions": @[
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @80, @"deltaY": @0, @"duration": @100},
  ]};
  for (NSDictionary *item in @[
    @{@"type": @"scroll", @"x": @11, @"y": @20, @"deltaX": @0, @"deltaY": @40, @"duration": @100},
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @0, @"deltaY": @40, @"duration": @0},
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @5, @"deltaY": @40, @"duration": @100},
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @0, @"deltaY": @40, @"duration": @99},
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @0, @"deltaY": @40, @"duration": @20000},
  ]) {
    NSDictionary *other = @{@"type": @"wheel", @"id": @"other", @"actions": @[item]};
    NSArray<XCPointerEventPath *> *paths = [self pathsUntilFailure:2 actions:@[horizontal, other]];
    XCTAssertEqual(paths.count, 2);
    XCPointerEvent *first = paths.firstObject.pointerEvents.lastObject;
    XCPointerEvent *last = paths.lastObject.pointerEvents.lastObject;
    XCTAssertEqual(first.deltaVector.dy, 0);
    XCTAssertEqual(last.deltaVector.dy, -40);
  }
}

- (void)testSharedWheelPositioningKeepsMoveAndSettleTime
{
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": @10, @"y": @20, @"duration": @350},
  ]};
  NSDictionary *wheel = @{@"type": @"wheel", @"id": @"wheel", @"actions": @[
    @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @0, @"deltaY": @40, @"duration": @150},
  ]};
  XCPointerEventPath *path = [self pathsUntilFailure:1 actions:@[mouse, wheel]].firstObject;
  XCPointerEvent *move = path.pointerEvents.firstObject;
  XCPointerEvent *scroll = path.pointerEvents.lastObject;
  XCTAssertEqualWithAccuracy(move.duration, 0.35, 0.0001);
  XCTAssertEqualWithAccuracy(scroll.offset, 0.45, 0.0001);
  XCTAssertEqualWithAccuracy(scroll.duration, 0.15, 0.0001);
  XCTAssertEqual(scroll.deltaVector.dy, -40);
  // A wheel listed first still uses its own normal positioning move.
  path = [self pathsUntilFailure:1 actions:@[wheel, mouse]].firstObject;
  scroll = path.pointerEvents.lastObject;
  XCTAssertEqualWithAccuracy(scroll.offset, 0.2, 0.0001);
}

- (void)testSerialMotionsOverBudgetFailBeforeAnyInput
{
  NSDictionary *scroll = @{@"type": @"scroll", @"x": @10, @"y": @20, @"deltaX": @0, @"deltaY": @1,
                            @"duration": @150000};
  NSDictionary *wheel = @{@"type": @"wheel", @"id": @"wheel", @"actions": @[scroll]};
  NSDictionary *other = @{@"type": @"wheel", @"id": @"second", @"actions": @[scroll]};
  NSDictionary *move = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": @30, @"y": @50},
  ]};
  // Each motion fits separately, but the scroll setup pushes the sum over 300 seconds.
  for (NSArray *sources in @[@[wheel, other], @[wheel, move]]) {
    XCTAssertEqual([self pathsUntilFailure:1 actions:sources].count, 0);
  }
}

- (void)testMixedFailureReleasesOnlyOutstandingButtons
{
  NSDictionary *pause = @{@"type": @"pause"};
  NSArray *actions = @[
    @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
      @{@"type": @"pointerMove", @"x": @30, @"y": @50},
      @{@"type": @"pointerDown", @"button": @0}, pause, @{@"type": @"pointerUp", @"button": @0},
    ]},
    @{@"type": @"key", @"id": @"keys", @"actions": @[pause, pause, Down(@"a"), Up(@"a"), Down(@"b"), Up(@"b")]},
  ];
  // Fail the move, press, intervening key, release, or final key respectively.
  for (NSUInteger failAt = 1; failAt <= 5; failAt++) {
    NSArray<XCPointerEventPath *> *sent = [self pathsUntilFailure:failAt actions:actions];
    BOOL needsRelease = failAt >= 2 && failAt <= 4;
    XCTAssertEqual(sent.count, failAt + (needsRelease ? 1 : 0));
    if (needsRelease) {
      XCPointerEventPath *expected = [[XCPointerEventPath alloc] initForMouseEvents];
      [expected releaseButton:1 atOffset:0 clickCount:1];
      XCPointerEvent *last = sent.lastObject.pointerEvents.lastObject;
      XCPointerEvent *release = expected.pointerEvents.lastObject;
      XCTAssertEqual(last.eventType, release.eventType);
      XCTAssertEqual(last.buttonType, release.buttonType);
    }
  }
}

- (void)testAdjacentUnicodeTapsShareOneTextEvent
{
  [self assertItems:@[Down(@"🚀"), Up(@"🚀"), Down(@"e\u0301"), Up(@"e\u0301"), Down(@"日"), Up(@"日")]
               plan:@[@"text:🚀é日"]];
}

- (void)testUnicodeBatchesDoNotSplitSurrogatePairs
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < 15; i++) {
    [items addObjectsFromArray:@[Down(@"日"), Up(@"日")]];
  }
  [items addObjectsFromArray:@[Down(@"🚀"), Up(@"🚀"), Down(@"é"), Up(@"é")]];
  NSString *prefix = [@"" stringByPaddingToLength:15 withString:@"日" startingAtIndex:0];
  [self assertItems:items plan:@[[@"text:" stringByAppendingString:prefix], @"text:🚀é"]];
}

- (void)testUnicodeTapsRespectConcurrentNonePause
{
  NSDictionary *keyboard = @{@"type": @"key", @"id": @"keys", @"actions": @[
    Down(@"🚀"), Up(@"🚀"), Down(@"é"), Up(@"é"), Down(@"日"), Up(@"日")]};
  NSDictionary *clock = @{@"type": @"none", @"id": @"clock", @"actions": @[
    @{@"type": @"pause"}, @{@"type": @"pause", @"duration": @250}]};
  NSError *error = nil;
  NSArray *plan = [self planForActions:@[keyboard, clock] error:&error];
  XCTAssertEqualObjects(plan, (@[@"text:🚀", @"delay:0.25", @"text:é日"]), @"%@", error);
}

- (void)testUnicodeTapsRespectKeyAndPauseBoundaries
{
  NSString *shift = @"\uE008";
  NSString *held = [NSString stringWithFormat:@"mod:%@", @(XCUIKeyModifierShift)];
  [self assertItems:@[Down(@"日"), Up(@"日"), @{@"type": @"pause"}, Down(@"é"), Up(@"é"),
                      Down(@"a"), Up(@"a"), Down(@"日"), Up(@"日"),
                      Down(shift), Down(@"é"), Up(@"é"), Down(@"日"), Up(@"日"), Up(shift)]
               plan:@[@"text:日", @"delay:0", @"text:é", @"a@0", @"text:日",
                      held, @"text:é", @"text:日", @"mod:0"]];
  [self assertItems:@[Down(@"日"), Down(@"é"), Up(@"日"), Up(@"é")]
               plan:@[@"text:日", @"text:é"]];
}

- (void)testUnicodeKeysKeepTheirEntireComposedCharacter
{
  for (NSString *value in @[@"🚀", @"e\u0301", @"👩‍💻", @"日"]) {
    NSError *error = nil;
    NSArray *keys = @[Down(value), Up(value)];
    XCSynthesizedEventRecord *record = [self mixedRecordForKeys:keys error:&error];
    XCTAssertNotNil(record, @"%@", error);
    XCPointerEventPath *path = record.eventPaths.firstObject;
    XCPointerEvent *event = path.pointerEvents.firstObject;
    XCTAssertEqualObjects(event.string, value.precomposedStringWithCanonicalMapping);
    XCTAssertEqual(path.pointerEvents.count, 1);
  }
}

- (void)testMixedKeysUseThePressTickAndItsModifiers
{
  NSString *shift = @"\uE008";
  NSError *error = nil;
  NSArray *keys = @[Down(shift), Down(@"a"), Up(shift), Up(@"a")];
  XCSynthesizedEventRecord *record = [self mixedRecordForKeys:keys error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEventPath *path = record.eventPaths.firstObject;
  XCPointerEvent *event = path.pointerEvents.firstObject;
  XCTAssertEqualObjects(event.key, @"a");
  XCTAssertEqual(event.keyModifierFlags, XCUIKeyModifierShift);
  XCTAssertEqualWithAccuracy(event.offset, 0.1, 0.0001);
}

- (void)testMixedRepeatedKeyDownNeedsOneRelease
{
  NSError *error = nil;
  NSArray *keys = @[Down(@"a"), Down(@"a"), Up(@"a")];
  XCSynthesizedEventRecord *record = [self mixedRecordForKeys:keys error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertEqual(record.eventPaths.count, 1);
  XCPointerEventPath *path = record.eventPaths.firstObject;
  XCTAssertEqualObjects([path.pointerEvents valueForKey:@"key"], (@[@"a", @"a"]));
  XCPointerEvent *last = path.pointerEvents.lastObject;
  XCTAssertEqualWithAccuracy(last.offset, 0.1, 0.0001);
}

- (void)testMixedUnbalancedKeyActionsAreRejected
{
  for (NSArray *keys in @[@[Down(@"a")], @[Down(@"a"), Up(@"a"), Up(@"a")]]) {
    NSError *error = nil;
    XCTAssertNil([self mixedRecordForKeys:keys error:&error]);
    XCTAssertNotNil(error);
  }
}

- (void)testPlainKeysAreTypedOnKeyDown
{
  [self assertItems:@[Down(@"a"), Up(@"a"), Down(@"b"), Up(@"b")] plan:@[@"a@0", @"b@0"]];
}

- (void)testRepeatedKeyDownTypesTheKeyEachTime
{
  [self assertItems:@[Down(@"a"), Down(@"a"), Up(@"a")] plan:@[@"a@0", @"a@0"]];
}

- (void)testKeyUpOfReleasedKeyIsRejected
{
  [self assertItemsAreRejected:@[Down(@"a"), Down(@"a"), Up(@"a"), Up(@"a")] message:@"is not balanced"];
  [self assertItemsAreRejected:@[Down(@"a"), Up(@"a"), Up(@"b")] message:@"is not balanced"];
}

- (void)testKeyDownWithoutKeyUpIsRejected
{
  [self assertItemsAreRejected:@[Down(@"a"), Down(@"b"), Up(@"b")] message:@"must have a closing Key Up"];
}

- (void)testKeyIsTypedWithModifiersPressedAtKeyDown
{
  NSString *command = @"";
  NSUInteger flags = XCUIKeyModifierCommand;
  NSArray *expected = @[[NSString stringWithFormat:@"mod:%@", @(flags)],
                        [NSString stringWithFormat:@"a@%@", @(flags)],
                        @"mod:0"];
  // The order of the releases must not matter
  [self assertItems:@[Down(command), Down(@"a"), Up(command), Up(@"a")] plan:expected];
  [self assertItems:@[Down(command), Down(@"a"), Up(@"a"), Up(command)] plan:expected];
  // The modifier pressed after the key does not apply to it
  NSArray *late = @[@"a@0", [NSString stringWithFormat:@"mod:%@", @(flags)], @"mod:0"];
  [self assertItems:@[Down(@"a"), Down(command), Up(@"a"), Up(command)] plan:late];
}

- (void)testRepeatedModifierPressIsARepeat
{
  NSString *shift = @"";
  NSString *flags = [NSString stringWithFormat:@"mod:%@", @(XCUIKeyModifierShift)];
  [self assertItems:@[Down(shift), Down(shift), Up(shift), Down(@"a"), Up(@"a")]
               plan:@[flags, @"mod:0", @"a@0"]];
}

- (void)testNullKeyReleasesAllModifiers
{
  NSString *shift = @"";
  NSString *null = @"";
  NSString *held = [NSString stringWithFormat:@"mod:%@", @(XCUIKeyModifierShift)];
  NSArray *expected = @[held, @"mod:0", @"a@0"];
  // No closing key up for the released modifier is needed
  [self assertItems:@[Down(shift), Down(null), Up(null), Down(@"a"), Up(@"a")] plan:expected];
  // Repeated NULL keys release the modifiers pressed in between
  [self assertItems:@[Down(null), Down(shift), Down(null), Up(null), Down(@"a"), Up(@"a")] plan:expected];
  // The key up of the released modifier is still accepted
  [self assertItems:@[Down(shift), Down(null), Up(null), Down(@"a"), Up(@"a"), Up(shift)] plan:expected];
}

- (void)testNullKeyUpDoesNotReleaseModifiers
{
  NSString *shift = @"\uE008";
  NSString *null = @"\uE000";
  NSString *held = [NSString stringWithFormat:@"mod:%@", @(XCUIKeyModifierShift)];
  NSString *typed = [NSString stringWithFormat:@"a@%@", @(XCUIKeyModifierShift)];
  [self assertItems:@[Down(null), Down(shift), Up(null), Down(@"a"), Up(@"a"), Up(shift)]
               plan:@[held, typed, @"mod:0"]];
}

- (void)testPauseWithoutDurationIsAccepted
{
  [self assertItems:@[Down(@"a"), @{@"type": @"pause"}, Up(@"a")] plan:@[@"a@0", @"delay:0"]];
}

@end
