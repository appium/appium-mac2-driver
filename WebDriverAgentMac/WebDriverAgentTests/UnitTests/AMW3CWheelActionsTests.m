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

static NSDictionary<NSString *, id> *Scroll(NSNumber *x, NSNumber *y, NSNumber *dx, NSNumber *dy, NSNumber *duration)
{
  return @{@"type": @"scroll", @"x": x, @"y": y, @"deltaX": dx, @"deltaY": dy, @"duration": duration};
}

@interface AMW3CWheelActionsTests : XCTestCase
@end

@implementation AMW3CWheelActionsTests

- (nullable XCSynthesizedEventRecord *)recordForActions:(NSArray<NSDictionary<NSString *, id> *> *)actions
                                           synthesizer:(FBW3CActionsSynthesizer **)synthesizerOut
                                                 error:(NSError **)error
{
  FBW3CActionsSynthesizer *synthesizer = [[FBW3CActionsSynthesizer alloc] initWithActions:actions
                                                                           forApplication:(id)nil
                                                                             elementCache:nil
                                                                                    error:error];
  if (synthesizerOut) {
    *synthesizerOut = synthesizer;
  }
  return [synthesizer synthesizeWithError:error];
}

- (nullable XCSynthesizedEventRecord *)recordForItems:(NSArray<NSDictionary<NSString *, id> *> *)items
                                                error:(NSError **)error
{
  return [self recordForActions:@[@{@"type": @"wheel", @"id": @"wheel", @"actions": items}]
                    synthesizer:nil
                          error:error];
}

- (void)assertItemsAreRejected:(NSArray<NSDictionary<NSString *, id> *> *)items message:(NSString *)message
{
  NSError *error;
  XCTAssertNil([self recordForItems:items error:&error]);
  XCTAssertTrue([error.localizedDescription containsString:message], @"%@", error);
}

// Only the actual scroll events, without the moves of the cursor
- (NSArray<XCPointerEvent *> *)scrollEventsOfPath:(XCPointerEventPath *)path
{
  NSMutableArray<XCPointerEvent *> *result = [NSMutableArray array];
  for (XCPointerEvent *event in path.pointerEvents) {
    if (event.deltaVector.dx != 0 || event.deltaVector.dy != 0) {
      [result addObject:event];
    }
  }
  return result.copy;
}

- (void)testScrollMovesTheCursorToThePositionFirst
{
  NSError *error;
  XCSynthesizedEventRecord *record = [self recordForItems:@[Scroll(@100, @200, @-20, @50, @50)] error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertEqual(1, record.eventPaths.count);
  XCPointerEventPath *path = record.eventPaths.firstObject;
  // XCTest moves the cursor first and scrolls 0.2s later
  XCPointerEvent *move = path.pointerEvents.firstObject;
  XCTAssertEqual(100, move.destination.x);
  XCTAssertEqual(200, move.destination.y);
  XCTAssertEqual(0, move.offset);
  NSArray<XCPointerEvent *> *scrolls = [self scrollEventsOfPath:path];
  XCTAssertEqual(1, scrolls.count);
  // The deltas are inverted, as XCTest scrolls in the opposite direction to W3C
  XCTAssertEqual(20, scrolls[0].deltaVector.dx);
  XCTAssertEqual(-50, scrolls[0].deltaVector.dy);
  XCTAssertEqualWithAccuracy(0.05, scrolls[0].duration, 0.0001);
  XCTAssertEqualWithAccuracy(0.2, scrolls[0].offset, 0.0001);
}

- (void)testPauseShiftsTheFollowingScroll
{
  NSError *error;
  XCSynthesizedEventRecord *record = [self recordForItems:@[@{@"type": @"pause", @"duration": @200},
                                                            Scroll(@10, @20, @5, @0, @30),
                                                            @{@"type": @"pause", @"duration": @100},
                                                            Scroll(@10, @20, @0, @7, @30)]
                                                    error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertEqual(1, record.eventPaths.count);
  NSArray<XCPointerEvent *> *scrolls = [self scrollEventsOfPath:record.eventPaths.firstObject];
  XCTAssertEqual(2, scrolls.count);
  XCTAssertEqualWithAccuracy(0.4, scrolls[0].offset, 0.0001);
  // 0.2 + 0.2 (cursor move) + 0.03 (scroll) + 0.1 (pause) + 0.2 (cursor move)
  XCTAssertEqualWithAccuracy(0.73, scrolls[1].offset, 0.0001);
  XCTAssertEqual(-7, scrolls[1].deltaVector.dy);
}

- (void)testEveryScrollMovesTheCursorFirst
{
  NSError *error;
  XCSynthesizedEventRecord *record = [self recordForItems:@[Scroll(@10, @20, @0, @1, @10),
                                                            Scroll(@30, @40, @0, @2, @10)]
                                                    error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEventPath *path = record.eventPaths.firstObject;
  NSArray<XCPointerEvent *> *scrolls = [self scrollEventsOfPath:path];
  XCTAssertEqual(2, scrolls.count);
  XCTAssertEqual(-1, scrolls[0].deltaVector.dy);
  XCTAssertEqual(-2, scrolls[1].deltaVector.dy);
  XCTAssertEqualWithAccuracy(0.41, scrolls[1].offset, 0.0001);
  XCTAssertGreaterThan(path.pointerEvents.count, 3);
}

- (void)testScrollsWithoutDurationDoNotOverlap
{
  NSError *error;
  XCSynthesizedEventRecord *record = [self recordForItems:@[Scroll(@10, @20, @0, @1, @0),
                                                            Scroll(@10, @20, @0, @2, @0)]
                                                    error:&error];
  XCTAssertNotNil(record, @"%@", error);
  NSArray<XCPointerEvent *> *scrolls = [self scrollEventsOfPath:record.eventPaths.firstObject];
  XCTAssertEqual(2, scrolls.count);
  XCTAssertGreaterThanOrEqual(scrolls[1].offset, scrolls[0].offset + scrolls[0].duration);
}

- (void)testInvalidScrollsAreRejected
{
  [self assertItemsAreRejected:@[@{@"type": @"scroll", @"x": @1, @"y": @1, @"deltaX": @1}]
                       message:@"must be integers"];
  [self assertItemsAreRejected:@[@{@"type": @"scroll", @"y": @1, @"deltaX": @1, @"deltaY": @1}]
                       message:@"'x' and 'y'"];
  [self assertItemsAreRejected:@[@{@"type": @"scroll", @"x": @1, @"y": @1, @"deltaX": @1, @"deltaY": @1,
                                   @"origin": @"pointer"}]
                       message:@"Unsupported origin"];
  [self assertItemsAreRejected:@[@{@"type": @"pointerMove", @"x": @1, @"y": @1}]
                       message:@"is not supported"];
  // pointerCancel must not silently drop the preceding item
  [self assertItemsAreRejected:@[Scroll(@1, @1, @0, @1, @0), @{@"type": @"pointerCancel"}, Scroll(@1, @1, @0, @2, @0)]
                       message:@"is not supported"];
}

- (void)testDuplicateSourceIdsAreRejectedEvenWhenOneSourceIsEmpty
{
  NSDictionary *empty = @{@"type": @"none", @"id": @"shared", @"actions": @[]};
  NSDictionary *other = @{@"type": @"none", @"id": @"shared", @"actions": @[@{@"type": @"pause"}]};
  for (NSArray *sources in @[@[empty, other], @[other, empty], @[empty, empty]]) {
    NSError *error = nil;
    XCTAssertNil([self recordForActions:sources synthesizer:nil error:&error]);
    XCTAssertNotNil(error);
  }
}

- (void)testPointerPausesBeforeAndAfterMovement
{
  NSDictionary *pause = @{@"type": @"pause", @"duration": @150};
  NSDictionary *move = @{@"type": @"pointerMove", @"x": @100, @"y": @200, @"duration": @50};
  NSArray *actions = @[@{@"type": @"pointer", @"id": @"mouse", @"actions": @[pause, pause, move, pause]}];
  NSError *error = nil;
  FBW3CActionsSynthesizer *synthesizer = nil;
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:&synthesizer error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEventPath *path = record.eventPaths.firstObject;
  NSPredicate *timed = [NSPredicate predicateWithFormat:@"duration > 0"];
  XCPointerEvent *event = [path.pointerEvents filteredArrayUsingPredicate:timed].firstObject;
  XCTAssertEqualWithAccuracy(event.offset, 0.3, 0.0001);
  for (XCPointerEvent *pointerEvent in path.pointerEvents) {
    XCTAssertGreaterThanOrEqual(pointerEvent.offset, 0.3 - 0.0001);
  }
  XCTAssertEqualWithAccuracy(synthesizer.trailingDelay, 0.15, 0.0001);
}

- (void)testConsecutiveMovesAfterPauseKeepMonotonicOffsets
{
  NSArray *actions = @[@{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pause", @"duration": @50},
    @{@"type": @"pointerMove", @"x": @50, @"y": @10},
    @{@"type": @"pointerMove", @"x": @60, @"y": @10, @"duration": @0},
    @{@"type": @"pointerDown", @"button": @0}, @{@"type": @"pointerUp", @"button": @0},
  ]}];
  NSError *error = nil;
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:nil error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEventPath *path = record.eventPaths.firstObject;
  XCPointerEvent *last = path.pointerEvents.lastObject;
  XCTAssertEqualWithAccuracy(last.offset, 0.054, 0.0001);
}

- (void)testPointerPausesDoNotCreateAPosition
{
  NSDictionary *pause = @{@"type": @"pause", @"duration": @150};
  NSArray *actions = @[@{@"type": @"pointer", @"id": @"mouse", @"actions": @[pause]}];
  NSError *error = nil;
  FBW3CActionsSynthesizer *synthesizer = nil;
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:&synthesizer error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertEqual(record.eventPaths.count, 0);
  XCTAssertEqualWithAccuracy(synthesizer.trailingDelay, 0.15, 0.0001);

  NSDictionary *relative = @{@"type": @"pointerMove", @"origin": @"pointer", @"x": @5, @"y": @10};
  NSArray *invalid = @[@{@"type": @"pointer", @"id": @"mouse", @"actions": @[pause, relative]}];
  XCTAssertNil([self recordForActions:invalid synthesizer:nil error:&error]);
  XCTAssertNotNil(error);
}

- (void)testNoneSourcesWaitForTheLongestPauseOfEachTickWithoutEvents
{
  NSArray *actions = @[
    @{@"type": @"none", @"id": @"first", @"actions": @[
      @{@"type": @"pause", @"duration": @200}, @{@"type": @"pause"}, @{@"type": @"pause", @"duration": @0}]},
    @{@"type": @"none", @"id": @"second", @"actions": @[
      @{@"type": @"pause", @"duration": @100}, @{@"type": @"pause", @"duration": @50}]},
  ];
  NSError *error = nil;
  FBW3CActionsSynthesizer *synthesizer = nil;
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:&synthesizer error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertEqual(record.eventPaths.count, 0);
  XCTAssertEqualWithAccuracy(synthesizer.trailingDelay, 0.25, 0.0001);
}

- (void)testStandaloneNoneSourceHonorsTheTimeBudget
{
  NSDictionary *clock = @{@"type": @"none", @"id": @"clock", @"actions": @[
    @{@"type": @"pause", @"duration": @300001}]};
  FBW3CActionsSynthesizer *synthesizer = nil;
  NSError *error = nil;
  XCTAssertNotNil([self recordForActions:@[clock] synthesizer:&synthesizer error:&error]);
  XCTAssertEqualWithAccuracy(synthesizer.trailingDelay, 300.001, 0.0001);
  XCTAssertFalse([synthesizer performActionsWithError:&error]);
  XCTAssertNotNil(error);
}

- (void)testNoneSourceSuppliesScrollDuration
{
  NSArray *actions = @[
    @{@"type": @"none", @"id": @"clock", @"actions": @[@{@"type": @"pause", @"duration": @250}]},
    @{@"type": @"wheel", @"id": @"wheel", @"actions": @[
      @{@"type": @"scroll", @"x": @10, @"y": @10, @"deltaX": @0, @"deltaY": @10}]},
  ];
  NSError *error = nil;
  FBW3CActionsSynthesizer *synthesizer = nil;
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:&synthesizer error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertTrue(synthesizer.isWheelOnly);
  XCTAssertEqual(record.eventPaths.count, 1);
  XCPointerEvent *scroll = [self scrollEventsOfPath:record.eventPaths.firstObject].firstObject;
  XCTAssertEqualWithAccuracy(scroll.duration, 0.25, 0.0001);
}

- (void)testNoneSourceRejectsMalformedPausesBeforeDispatch
{
  for (id item in @[@{@"type": @"pointerCancel"}, Scroll(@1, @1, @0, @1, @10), NSNull.null,
                    @{@"type": @"pause", @"duration": @YES}, @{@"type": @"pause", @"duration": @-1},
                    @{@"type": @"pause", @"duration": @2.5}, @{@"type": @"pause", @"duration": NSNull.null}]) {
    NSArray *actions = @[@{@"type": @"none", @"id": @"clock", @"actions": @[@{@"type": @"pause"}, item]}];
    NSError *error = nil;
    XCTAssertNil([self recordForActions:actions synthesizer:nil error:&error]);
    XCTAssertNotNil(error);
  }
}

- (void)testPauseOnlyWheelIsValid
{
  NSError *error;
  FBW3CActionsSynthesizer *synthesizer;
  XCSynthesizedEventRecord *record = [self recordForActions:@[@{@"type": @"wheel", @"id": @"wheel",
                                                                @"actions": @[@{@"type": @"pause", @"duration": @500}]}]
                                                synthesizer:&synthesizer
                                                      error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertEqual(0, record.eventPaths.count);
  XCTAssertTrue(synthesizer.isWheelOnly);
  XCTAssertEqualWithAccuracy(0.5, synthesizer.trailingDelay, 0.0001);
}

- (void)testTrailingPauseDelaysTheCompletion
{
  NSError *error;
  FBW3CActionsSynthesizer *synthesizer;
  XCSynthesizedEventRecord *record = [self recordForActions:@[@{@"type": @"wheel", @"id": @"wheel",
                                                                @"actions": @[Scroll(@1, @2, @0, @3, @100),
                                                                              @{@"type": @"pause", @"duration": @500}]}]
                                                synthesizer:&synthesizer
                                                      error:&error];
  XCTAssertNotNil(record, @"%@", error);
  // The scroll takes 0.2 + 0.1s, which is followed by the pause
  XCTAssertEqualWithAccuracy(0.5, synthesizer.trailingDelay, 0.0001);
}

- (void)testPauseOnlyWheelDoesNotRejectOtherSources
{
  NSError *error;
  FBW3CActionsSynthesizer *synthesizer;
  NSArray *actions = @[@{@"type": @"wheel", @"id": @"wheel", @"actions": @[@{@"type": @"pause", @"duration": @500}]},
                       @{@"type": @"pointer", @"id": @"mouse", @"actions": @[@{@"type": @"pointerMove", @"x": @10,
                                                                                 @"y": @10, @"duration": @100}]}];
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:&synthesizer error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertFalse(synthesizer.isWheelOnly);
  XCTAssertEqual(1, record.eventPaths.count);
  XCTAssertEqualWithAccuracy(0.4, synthesizer.trailingDelay, 0.0001);
}

- (void)testPointerMoveInheritsOnlyAnOmittedDuration
{
  NSDictionary *pause = @{@"type": @"pause", @"duration": @500};
  NSArray *actions = @[
    @{@"type": @"wheel", @"id": @"wheel", @"actions": @[pause, pause, pause]},
    @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
      @{@"type": @"pointerMove", @"x": @10, @"y": @10},
      @{@"type": @"pointerMove", @"x": @20, @"y": @10, @"duration": @0},
      @{@"type": @"pointerMove", @"x": @30, @"y": @10, @"duration": @1},
    ]},
  ];
  NSError *error = nil;
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:nil error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEventPath *path = record.eventPaths.lastObject;
  // XCTest also inserts instantaneous events at the ends of moves.
  NSPredicate *timed = [NSPredicate predicateWithFormat:@"duration > 0"];
  NSArray<XCPointerEvent *> *moves = [path.pointerEvents filteredArrayUsingPredicate:timed];
  XCTAssertEqual(moves.count, 3);
  if (moves.count == 3) {
    XCTAssertEqualWithAccuracy(moves[0].duration, 0.5, 0.0001);
    XCTAssertEqualWithAccuracy(moves[1].offset, 0.5, 0.0001);
    XCTAssertEqualWithAccuracy(moves[1].duration, 0.002, 0.0001);
    XCTAssertEqualWithAccuracy(moves[2].offset, 1.0, 0.0001);
    XCTAssertEqualWithAccuracy(moves[2].duration, 0.002, 0.0001);
  }
}

- (void)testButtonDurationsDoNotExtendConcurrentMoves
{
  NSDictionary *move = @{@"type": @"pointerMove", @"x": @10, @"y": @10};
  NSArray *actions = @[
    @{@"type": @"pointer", @"id": @"buttons", @"actions": @[
      move, @{@"type": @"pointerDown", @"duration": @500}, @{@"type": @"pointerUp", @"duration": @600},
    ]},
    @{@"type": @"pointer", @"id": @"motion", @"actions": @[@{@"type": @"pause"}, move, move]},
  ];
  NSError *error = nil;
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:nil error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEventPath *path = record.eventPaths.lastObject;
  NSArray *moves = [path.pointerEvents filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"duration > 0"]];
  XCTAssertEqualObjects([moves valueForKey:@"duration"], (@[@0.002, @0.002]));
  XCTAssertEqualObjects([moves valueForKey:@"offset"], (@[@0.002, @0.004]));
}

- (void)testButtonActionsIgnoreNonNumericDuration
{
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": @10, @"y": @10},
    @{@"type": @"pointerDown", @"duration": NSNull.null},
    @{@"type": @"pointerUp", @"duration": @{}},
  ]};
  NSError *error = nil;
  XCTAssertNotNil([self recordForActions:@[mouse] synthesizer:nil error:&error], @"%@", error);
}

- (void)testMalformedSourcesFailBeforeScheduling
{
  for (id source in @[NSNull.null, @{@"id": @"missing", @"actions": @[]},
                      @{@"type": @"invalid", @"id": @"unknown", @"actions": @[]},
                      @{@"type": @"key", @"id": @"k", @"actions": @[@{@"type": @"pause"}, @{@"type": @"pointerCancel"}]},
                      @{@"type": @"key", @"id": @"k", @"actions": NSNull.null},
                      @{@"type": @"pointer", @"id": @"m", @"actions": @[NSNull.null]},
                      @{@"type": @"wheel", @"id": @"w", @"actions": @[@{@"type": @1}]}]) {
    NSError *error = nil;
    FBW3CActionsSynthesizer *synthesizer = nil;
    XCTAssertNil([self recordForActions:@[source] synthesizer:&synthesizer error:&error]);
    XCTAssertNotNil(error);
    XCTAssertFalse([synthesizer performActionsWithError:&error]);
  }
}

- (void)testInvalidPauseIsReportedBeforeMoveDurationInheritance
{
  NSDictionary *move = @{@"type": @"pointerMove", @"x": @10, @"y": @10};
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[move]};
  NSDictionary *pause = @{@"type": @"pause", @"duration": @250.5};
  for (NSString *source in @[@"key", @"pointer"]) {
    NSArray *items = [source isEqual:@"pointer"] ? @[move, pause] : @[pause];
    NSDictionary *other = @{@"type": source, @"id": @"other", @"actions": items};
    NSArray *actions = @[mouse, other];
    NSError *error = nil;
    XCTAssertNil([self recordForActions:actions synthesizer:nil error:&error]);
    XCTAssertTrue([error.localizedDescription containsString:@"pause"], @"%@", error);
  }
}

- (void)testPointerMoveInheritsKeyPauseWithoutWheel
{
  NSArray *actions = @[
    @{@"type": @"key", @"id": @"keyboard", @"actions": @[@{@"type": @"pause", @"duration": @250}]},
    @{@"type": @"pointer", @"id": @"mouse", @"actions": @[@{@"type": @"pointerMove", @"x": @10, @"y": @10}]},
  ];
  NSError *error = nil;
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:nil error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEventPath *path = record.eventPaths.lastObject;
  NSPredicate *timed = [NSPredicate predicateWithFormat:@"duration > 0"];
  XCPointerEvent *move = [path.pointerEvents filteredArrayUsingPredicate:timed].firstObject;
  XCTAssertEqualWithAccuracy(move.duration, 0.25, 0.0001);
}

- (void)testPointerRejectsInvalidButtonsBeforeDispatch
{
  NSDictionary *move = @{@"type": @"pointerMove", @"x": @10, @"y": @20};
  for (id button in @[@3, @(-1), @1.5, @YES, @"2", NSNull.null, @[], @{}, @4294967296]) {
    for (NSString *type in @[@"pointerDown", @"pointerUp"]) {
      NSArray *actions = @[@{@"type": @"pointer", @"id": @"mouse", @"actions": @[
        move, @{@"type": type, @"button": button},
      ]}];
      NSError *error = nil;
      XCTAssertNil([self recordForActions:actions synthesizer:nil error:&error], @"%@", actions);
      XCTAssertTrue([error.localizedDescription containsString:@"button"], @"%@", error);
    }
  }
}

- (void)testPointerRejectsNonIntegerCoordinates
{
  for (id value in @[@YES, @"10", @0.5, NSNull.null, @[], @{}, @(INFINITY), @(NAN), @9007199254740992]) {
    for (NSString *axis in @[@"x", @"y"]) {
      NSMutableDictionary *move = [@{@"type": @"pointerMove", @"x": @10, @"y": @20} mutableCopy];
      move[axis] = value;
      NSArray *actions = @[@{@"type": @"pointer", @"id": @"mouse", @"actions": @[move]}];
      NSError *error = nil;
      XCTAssertNil([self recordForActions:actions synthesizer:nil error:&error], @"%@", actions);
      XCTAssertTrue([error.localizedDescription containsString:@"integers"], @"%@", error);
    }
  }
}

- (void)testInvalidPointerMoveDurations
{
  for (id duration in @[@-1, @2.5, @YES, @"10", NSNull.null]) {
    NSArray *actions = @[@{@"type": @"pointer", @"id": @"mouse", @"actions": @[
      @{@"type": @"pointerMove", @"x": @10, @"y": @10, @"duration": duration},
    ]}];
    NSError *error = nil;
    XCTAssertNil([self recordForActions:actions synthesizer:nil error:&error]);
    XCTAssertNotNil(error);
  }
}

- (void)testPointerWaitsForTheScrollInTheSameTick
{
  NSError *error;
  // The scroll starts 0.2s into the second tick and lasts 0.1s, while the pointer only pauses for 0.1s there
  NSArray *actions = @[@{@"type": @"wheel", @"id": @"wheel", @"actions": @[@{@"type": @"pause", @"duration": @10},
                                                                           Scroll(@10, @20, @0, @5, @100)]},
                       @{@"type": @"pointer", @"id": @"mouse", @"actions": @[@{@"type": @"pointerMove", @"x": @1,
                                                                                @"y": @1, @"duration": @10},
                                                                              @{@"type": @"pause", @"duration": @100},
                                                                              @{@"type": @"pointerMove", @"x": @300,
                                                                                @"y": @300, @"duration": @50}]}];
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:nil error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCTAssertEqual(2, record.eventPaths.count);
  XCPointerEventPath *scrollPath = record.eventPaths.firstObject;
  XCPointerEvent *scroll = [self scrollEventsOfPath:scrollPath].firstObject;
  XCPointerEventPath *pointerPath = record.eventPaths.lastObject;
  XCPointerEvent *move = nil;
  for (XCPointerEvent *event in pointerPath.pointerEvents) {
    if (event.destination.x == 300) {
      move = event;
    }
  }
  XCTAssertNotNil(move);
  XCTAssertGreaterThanOrEqual(move.offset, scroll.offset + scroll.duration - 0.0001);
}

- (void)testMalformedLaterScrollIsRejectedBeforeAnyDispatch
{
  NSError *error;
  FBW3CActionsSynthesizer *synthesizer;
  NSArray *actions = @[@{@"type": @"wheel", @"id": @"wheel",
                         @"actions": @[Scroll(@1, @1, @0, @1, @0),
                                       @{@"type": @"scroll", @"x": @1, @"y": @1, @"deltaX": @1}]}];
  [self recordForActions:actions synthesizer:&synthesizer error:&error];
  NSDate *start = [NSDate date];
  XCTAssertFalse([synthesizer performActionsWithError:&error]);
  XCTAssertTrue([error.localizedDescription containsString:@"must be integers"], @"%@", error);
  // The first scroll alone would take 0.2s
  XCTAssertLessThan(-[start timeIntervalSinceNow], 0.15);
}

- (void)testTooLongPausesAreRejectedInBothRoutes
{
  NSArray *wheel = @[@{@"type": @"wheel", @"id": @"wheel",
                       @"actions": @[Scroll(@1, @1, @0, @1, @0), @{@"type": @"pause", @"duration": @400000}]}];
  NSArray *mixed = @[wheel.firstObject,
                     @{@"type": @"pointer", @"id": @"mouse", @"actions": @[@{@"type": @"pointerMove", @"x": @10,
                                                                               @"y": @10, @"duration": @100}]}];
  for (NSArray *actions in @[wheel, mixed]) {
    NSError *error;
    FBW3CActionsSynthesizer *synthesizer = [[FBW3CActionsSynthesizer alloc] initWithActions:actions
                                                                             forApplication:(id)nil
                                                                               elementCache:nil
                                                                                      error:&error];
    NSDate *start = [NSDate date];
    XCTAssertFalse([synthesizer performActionsWithError:&error]);
    XCTAssertTrue([error.localizedDescription containsString:@"seconds timeout"], @"%@", error);
    XCTAssertLessThan(-[start timeIntervalSinceNow], 0.15);
  }
}

- (void)testKeyPauseDelaysTheScroll
{
  NSError *error;
  NSArray *actions = @[@{@"type": @"key", @"id": @"keyboard",
                         @"actions": @[@{@"type": @"pause", @"duration": @500},
                                       @{@"type": @"keyDown", @"value": @"a"},
                                       @{@"type": @"keyUp", @"value": @"a"}]},
                       @{@"type": @"wheel", @"id": @"wheel",
                         @"actions": @[@{@"type": @"pause", @"duration": @10}, Scroll(@1, @2, @0, @3, @100)]}];
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:nil error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEventPath *wheelPath = nil;
  for (XCPointerEventPath *path in record.eventPaths) {
    if ([self scrollEventsOfPath:path].count > 0) {
      wheelPath = path;
    }
  }
  XCTAssertNotNil(wheelPath);
  // The scroll belongs to the second tick, which starts when the key pause is over
  XCTAssertGreaterThanOrEqual([self scrollEventsOfPath:wheelPath].firstObject.offset, 0.7 - 0.0001);
}

- (void)testOnlyIntegersAreAccepted
{
  NSDictionary *valid = @{@"type": @"scroll", @"x": @1, @"y": @2, @"deltaX": @3, @"deltaY": @4, @"duration": @5};
  for (NSString *key in @[@"x", @"y", @"deltaX", @"deltaY"]) {
    for (id value in @[@"10", @YES, @1.5, [NSNull null]]) {
      NSMutableDictionary *item = valid.mutableCopy;
      item[key] = value;
      [self assertItemsAreRejected:@[item] message:@"must be integers"];
    }
  }
  for (id value in @[@"500", @YES, @1.5, @-1, [NSNull null]]) {
    NSMutableDictionary *item = valid.mutableCopy;
    item[@"duration"] = value;
    [self assertItemsAreRejected:@[item] message:@"Duration must be"];
    [self assertItemsAreRejected:@[Scroll(@1, @1, @0, @1, @0), @{@"type": @"pause", @"duration": value}]
                         message:@"Duration must be"];
  }
}

- (void)testScrollInheritsTheDurationOfItsTick
{
  NSError *error;
  NSArray *actions = @[@{@"type": @"key", @"id": @"keyboard",
                         @"actions": @[@{@"type": @"pause", @"duration": @500}]},
                       @{@"type": @"wheel", @"id": @"wheel",
                         @"actions": @[@{@"type": @"scroll", @"x": @1, @"y": @2, @"deltaX": @0, @"deltaY": @3}]}];
  XCSynthesizedEventRecord *record = [self recordForActions:actions synthesizer:nil error:&error];
  XCTAssertNotNil(record, @"%@", error);
  XCPointerEvent *scroll = nil;
  for (XCPointerEventPath *path in record.eventPaths) {
    scroll = [self scrollEventsOfPath:path].firstObject ?: scroll;
  }
  XCTAssertEqualWithAccuracy(0.5, scroll.duration, 0.0001);
  // An explicit zero is not inherited
  record = [self recordForItems:@[Scroll(@1, @2, @0, @3, @0)] error:&error];
  XCTAssertEqualWithAccuracy(0.002, [self scrollEventsOfPath:record.eventPaths.firstObject].firstObject.duration, 0.0001);
}

@end
