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

- (nullable XCSynthesizedEventRecord *)recordForItems:(NSArray<NSDictionary<NSString *, id> *> *)items
                                                error:(NSError **)error
{
  NSArray *actions = @[@{@"type": @"wheel", @"id": @"wheel", @"actions": items}];
  FBW3CActionsSynthesizer *synthesizer = [[FBW3CActionsSynthesizer alloc] initWithActions:actions
                                                                           forApplication:(id)nil
                                                                             elementCache:nil
                                                                                    error:error];
  return [synthesizer synthesizeWithError:error];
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
  XCSynthesizedEventRecord *record = [self recordForItems:@[Scroll(@100, @200, @-20, @50.4, @50)] error:&error];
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
  // The deltas are rounded and inverted, as XCTest scrolls in the opposite direction to W3C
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
                       message:@"must be numbers"];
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
  [self assertItemsAreRejected:@[@{@"type": @"pause", @"duration": @500}]
                       message:@"at least one 'scroll' item"];
}

@end
