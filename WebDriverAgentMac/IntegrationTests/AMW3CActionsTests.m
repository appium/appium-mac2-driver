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

#import "AMIntegrationTestCase.h"
#import "FBRunLoopSpinner.h"
#import "XCUIApplication+FBW3CActions.h"
#import "XCUIElement+AMEditable.h"


@interface AMW3CActionsTests : AMIntegrationTestCase
@end

@implementation AMW3CActionsTests

- (void)setUp
{
  [super setUp];
  static dispatch_once_t onceToken;
  dispatch_once(&onceToken, ^{
    [self launchApplication];
  });
  // A lost test app must not strand later cases or XCTest retries.
  if (self.testedApplication.state == XCUIApplicationStateNotRunning) {
    [self launchApplication];
  }
}

- (void)testErroneousGestures
{
  NSArray<NSArray<NSDictionary<NSString *, id> *> *> *invalidGestures =
  @[
    // Empty chain
    @[],

    // Chain element without 'actions' key
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
    },
    ],

    // Chain element without type
    @[@{
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"x": @100, @"y": @100},
        ],
    },
    ],

    // Chain element without id
    @[@{
        @"type": @"pointer",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"x": @100, @"y": @100},
        ],
    },
    ],

    // Chain element with empty id
    @[@{
        @"type": @"pointer",
        @"id": @"",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"x": @100, @"y": @100},
        ],
    },
    ],

    // Chain element with unsupported type
    @[@{
        @"type": @"key",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"x": @100, @"y": @100},
        ],
    },
    ],

    // Chain element with unsupported pointerType (non-default)
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"pen"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"x": @100, @"y": @100},
        ],
    },
    ],

    // Chain element with unsupported pointerType (non-default)
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"key"},
        @"actions": @[
            @{@"type": @"pause", @"duration": @1},
        ],
    },
    ],

    // Chain element without action item type
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"duration": @1, @"x": @1, @"y": @1},
            @{@"type": @"pointerDown"},
            @{@"type": @"pause", @"duration": @100},
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Chain element with single up action
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Chain element containing action item without y coordinate
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"x": @1},
            @{@"type": @"pointerDown"},
            @{@"type": @"pause", @"duration": @100},
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Chain element containing action item with an unknown type
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMoved", @"duration": @1, @"x": @1, @"y": @1},
            @{@"type": @"pointerDown"},
            @{@"type": @"pause", @"duration": @100},
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Chain element where pointerMove action item does not contain coordinates
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1},
            @{@"type": @"pointerDown"},
            @{@"type": @"pause", @"duration": @100},
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Chain element where pointerMove action item cannot use coordinates of the previous item
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"origin": @"pointer"},
            @{@"type": @"pointerDown"},
            @{@"type": @"pause", @"duration": @100},
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Chain element where action items contains negative duration
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"x": @1, @"y": @1},
            @{@"type": @"pointerDown"},
            @{@"type": @"pause", @"duration": @-100},
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Chain element where move duration is negative
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @-1, @"x": @1, @"y": @1},
            @{@"type": @"pointerDown"},
            @{@"type": @"pause", @"duration": @100},
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Chain element where action items start with an incorrect one, because the correct one is canceled
    @[@{
        @"type": @"pointer",
        @"id": @"finger1",
        @"parameters": @{@"pointerType": @"mouse"},
        @"actions": @[
            @{@"type": @"pointerMove", @"duration": @1, @"x": @1, @"y": @1},
            @{@"type": @"pointerCancel"},
            @{@"type": @"pointerDown"},
            @{@"type": @"pause", @"duration": @-100},
            @{@"type": @"pointerUp"},
        ],
    },
    ],

    // Keys are not balanced
    @[@{
      @"type": @"key",
      @"id": @"keyboard",
      @"actions": @[
        @{@"type": @"keyDown", @"value": @"n"},
        @{@"type": @"keyUp", @"value": @"n"},
        @{@"type": @"keyUp", @"value": @"b"},
      ],
    },
    ],

  ];

  for (NSArray<NSDictionary<NSString *, id> *> *invalidGesture in invalidGestures) {
    NSError *error;
    XCTAssertFalse([self.testedApplication fb_performW3CActions:invalidGesture
                                                   elementCache:nil
                                                          error:&error]);
    XCTAssertNotNil(error);
  }
}

- (void)restoreButtonsTabAfterTest
{
  __weak typeof(self) weakSelf = self;
  [self addTeardownBlock:^{
    if (weakSelf.testedApplication.state != XCUIApplicationStateNotRunning) {
      [weakSelf switchToButtonsTab];
    }
  }];
}

- (XCUIElement *)openActionsPad
{
  [self.testedApplication.radioButtons[@"Actions"].firstMatch click];
  [self restoreButtonsTabAfterTest];
  XCUIElement *pad = self.testedApplication.groups[@"actionsPad"].firstMatch;
  XCTAssertTrue([pad waitForExistenceWithTimeout:5]);
  [self.testedApplication.buttons[@"Reset events"].firstMatch click];
  XCTAssertEqualObjects(pad.value, @"[]");
  return pad;
}

- (NSArray<NSDictionary *> *)eventsFromPad:(XCUIElement *)pad
{
  NSError *error = nil;
  NSData *data = [pad.value dataUsingEncoding:NSUTF8StringEncoding];
  NSArray *events = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
  XCTAssertNotNil(events, @"%@", error);
  return events;
}

// XCTest can finish dispatch before the pad publishes its last event through
// accessibility. Keep measuring the native timestamps, not the polling time.
- (NSArray<NSDictionary *> *)eventsFromPad:(XCUIElement *)pad endingWith:(NSString *)type
{
  return [self eventsFromPad:pad endingWith:type minimumCount:1];
}

- (NSArray<NSDictionary *> *)eventsFromPad:(XCUIElement *)pad
                                endingWith:(NSString *)type
                              minimumCount:(NSUInteger)minimumCount
{
  NSError *error = nil;
  FBRunLoopSpinner *spinner = [[[FBRunLoopSpinner new] timeout:1] interval:0.05];
  NSArray *events = [spinner spinUntilNotNil:^id{
    NSArray *snapshot = [self eventsFromPad:pad];
    return snapshot.count >= minimumCount && [snapshot.lastObject[@"type"] isEqual:type] ? snapshot : nil;
  } error:&error];
  XCTAssertNotNil(events, @"Expected final event %@, got %@ (%@)", type, pad.value, error);
  return events;
}

- (void)testRecordedKeysAndScroll
{
  XCUIElement *pad = [self openActionsPad];
  // Use XCTest directly as the reference. The physical code for "a" is
  // 0 on ABC, but it can differ on other keyboard layouts.
  [pad typeKey:@"a" modifierFlags:XCUIKeyModifierNone];
  NSArray *reference = [self eventsFromPad:pad endingWith:@"keyUp"];
  XCTAssertEqualObjects([reference valueForKey:@"type"], (@[@"keyDown", @"keyUp"]), @"%@", reference);
  NSNumber *aKeyCode = reference.firstObject[@"keyCode"];
  XCTAssertNotNil(aKeyCode);
  [self.testedApplication.buttons[@"Reset events"].firstMatch click];
  XCTAssertEqualObjects(pad.value, @"[]");

  NSArray *keys = @[@{
    @"type": @"key", @"id": @"keyboard",
    @"actions": @[@{@"type": @"keyDown", @"value": @"a"}, @{@"type": @"keyUp", @"value": @"a"}],
  }];
  NSError *error = nil;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:keys elementCache:nil error:&error], @"%@", error);
  NSArray *events = [self eventsFromPad:pad endingWith:@"keyUp"];
  XCTAssertEqualObjects([events valueForKey:@"type"], (@[@"keyDown", @"keyUp"]), @"%@", events);
  XCTAssertEqualObjects(events.firstObject[@"keyCode"], aKeyCode, @"%@", events);
  XCTAssertEqualObjects(events.lastObject[@"keyCode"], aKeyCode, @"%@", events);

  CGRect frame = pad.frame;
  NSArray *wheel = @[@{
    @"type": @"wheel", @"id": @"wheel",
    @"actions": @[@{@"type": @"scroll", @"x": @(floor(CGRectGetMidX(frame))), @"y": @(floor(CGRectGetMidY(frame))),
                    @"deltaX": @0, @"deltaY": @100, @"duration": @100}],
  }];
  XCTAssertTrue([self.testedApplication fb_performW3CActions:wheel elementCache:nil error:&error], @"%@", error);
  NSPredicate *scroll = [NSPredicate predicateWithFormat:@"type == 'scroll' AND deltaY != 0"];
  NSArray *scrolls = [[self eventsFromPad:pad] filteredArrayUsingPredicate:scroll];
  XCTAssertGreaterThan(scrolls.count, 0);
  // W3C positive Y maps to negative native scroll deltas.
  for (NSDictionary *event in scrolls) {
    XCTAssertLessThan([event[@"deltaY"] doubleValue], 0.0, @"%@", scrolls);
  }
}

- (void)testNoneSourceDelaysMouseRelease
{
  XCUIElement *pad = [self openActionsPad];
  NSArray *actions = @[
    @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
      @{@"type": @"pointerMove", @"origin": pad, @"x": @0, @"y": @0},
      @{@"type": @"pointerDown", @"button": @0},
      @{@"type": @"pointerUp", @"button": @0},
    ]},
    @{@"type": @"none", @"id": @"clock", @"actions": @[
      @{@"type": @"pause"}, @{@"type": @"pause", @"duration": @250},
    ]},
  ];
  NSError *error = nil;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:actions elementCache:nil error:&error], @"%@", error);
  NSArray *events = [self eventsFromPad:pad endingWith:@"up"];
  XCTAssertEqualObjects([events valueForKey:@"type"], (@[@"down", @"up"]));
  // Allow for event timestamp quantization and delivery jitter.
  double heldMs = [events.lastObject[@"timeMs"] doubleValue] - [events.firstObject[@"timeMs"] doubleValue];
  XCTAssertGreaterThanOrEqual(heldMs, 200, @"%@", events);
}

- (void)testRecordedMouseClick
{
  XCUIElement *pad = [self openActionsPad];
  NSArray *gesture = @[@{
    @"type": @"pointer", @"id": @"mouse", @"parameters": @{@"pointerType": @"mouse"},
    @"actions": @[
      @{@"type": @"pause", @"duration": @50},
      @{@"type": @"pointerMove", @"origin": pad, @"x": @-30, @"y": @0},
      @{@"type": @"pointerMove", @"origin": @"pointer", @"duration": @0, @"x": @30, @"y": @0},
      @{@"type": @"pointerDown", @"button": @0},
      @{@"type": @"pause", @"duration": @150},
      @{@"type": @"pointerUp", @"button": @0},
    ],
  }];
  NSError *error = nil;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:gesture elementCache:nil error:&error], @"%@", error);
  NSArray *events = [self eventsFromPad:pad endingWith:@"up"];
  XCTAssertEqualObjects([events valueForKey:@"type"], (@[@"down", @"up"]));
  XCTAssertEqualObjects(events.firstObject[@"button"], @0);
  XCTAssertEqualWithAccuracy([events.firstObject[@"x"] doubleValue], CGRectGetWidth(pad.frame) / 2, 2);
  XCTAssertEqualWithAccuracy([events.firstObject[@"y"] doubleValue], CGRectGetHeight(pad.frame) / 2, 2);
  XCTAssertGreaterThan([events.lastObject[@"timeMs"] doubleValue], [events.firstObject[@"timeMs"] doubleValue]);
  [self.testedApplication.buttons[@"Reset events"].firstMatch click];
  XCTAssertEqualObjects(pad.value, @"[]");
}

- (void)testClick
{
  [self switchToButtonsTab];
  XCUIElement *checkbox = self.testedApplication.checkBoxes.firstMatch;
  NSNumber *value = checkbox.value;

  NSArray<NSDictionary<NSString *, id> *> *gesture =
  @[@{
      @"type": @"pointer",
      @"id": @"finger1",
      @"parameters": @{@"pointerType": @"mouse"},
      @"actions": @[
          @{@"type": @"pointerMove", @"duration": @10, @"origin": checkbox, @"x": @0, @"y": @0},
          @{@"type": @"pointerDown"},
          @{@"type": @"pause", @"duration": @100},
          @{@"type": @"pointerUp"},
      ],
  },
  ];
  NSError *error;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:gesture
                                                elementCache:nil
                                                       error:&error]);
  XCTAssertNil(error);
  XCTAssertTrue([checkbox.value boolValue] != [value boolValue]);
}

- (void)testRightClick
{
  [self switchToButtonsTab];
  XCUIElement *checkbox = self.testedApplication.checkBoxes.firstMatch;
  NSNumber *value = checkbox.value;

  NSArray<NSDictionary<NSString *, id> *> *gesture =
  @[@{
      @"type": @"pointer",
      @"id": @"finger1",
      @"parameters": @{@"pointerType": @"mouse"},
      @"actions": @[
          @{@"type": @"pointerMove", @"duration": @10, @"origin": checkbox, @"x": @0, @"y": @0},
          @{@"type": @"pointerDown", @"button": @2},
          @{@"type": @"pause", @"duration": @100},
          @{@"type": @"pointerUp", @"button": @2},
      ],
  },
  ];
  NSError *error;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:gesture
                                                elementCache:nil
                                                       error:&error]);
  XCTAssertNil(error);
  XCTAssertTrue([checkbox.value boolValue] == [value boolValue]);
}

- (void)performShiftedKeys
{
  NSArray<NSDictionary<NSString *, id> *> *gesture =
  @[@{
    @"type": @"key",
    @"id": @"keyboard",
    @"actions": @[
      @{@"type": @"keyDown", @"value": @"\uE008"},
      @{@"type": @"pause", @"duration": @500},
      @{@"type": @"keyDown", @"value": @"n"},
      @{@"type": @"keyUp", @"value": @"n"},
      @{@"type": @"keyDown", @"value": @"b"},
      @{@"type": @"keyUp", @"value": @"b"},
      @{@"type": @"keyDown", @"value": @"a"},
      @{@"type": @"keyUp", @"value": @"a"},
      @{@"type": @"pause", @"duration": @500},
      @{@"type": @"keyUp", @"value": @"\uE008"},
    ],
  },
  ];
  NSError *error = nil;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:gesture elementCache:nil error:&error], @"%@", error);
}

- (XCUIElement *)focusEmptyRomanKeyField
{
  [self openActionsPad];
  XCUIElement *edit = self.testedApplication.textFields[@"romanKeyInput"].firstMatch;
  [edit click];
  NSError *error = nil;
  XCTAssertTrue([edit am_clearTextWithError:&error], @"%@", error);
  XCTAssertEqualObjects(edit.value, @"");
  return edit;
}

- (void)testKeys
{
  XCUIElement *edit = [self focusEmptyRomanKeyField];
  [self performShiftedKeys];
  XCTAssertEqualObjects(edit.value, @"NBA");
}

- (void)testRecordedShiftedKeys
{
  XCUIElement *pad = [self openActionsPad];
  [self performShiftedKeys];
  NSArray *expected = @[@"flagsChanged", @"keyDown", @"keyUp", @"keyDown", @"keyUp",
                        @"keyDown", @"keyUp", @"flagsChanged"];
  // The opening Shift press also emits flagsChanged.
  NSArray *events = [self eventsFromPad:pad endingWith:@"flagsChanged" minimumCount:expected.count];
  XCTAssertEqualObjects([events valueForKey:@"type"], expected, @"%@", events);
  for (NSDictionary *event in events) {
    BOOL shifted = ([event[@"modifiers"] unsignedIntegerValue] & NSEventModifierFlagShift) != 0;
    XCTAssertEqual(shifted, event != events.lastObject, @"%@", events);
  }
  // Physical codes depend on the keyboard layout. Expect three distinct
  // keys, each released before the next press.
  NSMutableSet *codes = [NSMutableSet set];
  for (NSUInteger i = 1; i + 1 < events.count; i += 2) {
    [codes addObject:events[i][@"keyCode"]];
    XCTAssertEqualObjects(events[i][@"keyCode"], events[i + 1][@"keyCode"], @"%@", events);
  }
  XCTAssertEqual(codes.count, 3U, @"%@", events);
}

- (void)testScrollAtDifferentTargetAfterOpeningMove
{
  XCUIElement *pad = [self openActionsPad];
  CGRect frame = pad.frame;
  double midX = floor(CGRectGetMidX(frame));
  double midY = floor(CGRectGetMidY(frame));
  for (NSNumber *shift in @[@90, @(-90)]) {
    [self.testedApplication.buttons[@"Reset events"].firstMatch click];
    double mouseX = midX - shift.doubleValue;
    double wheelX = midX + shift.doubleValue;
    NSArray *sources = @[
      @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
        @{@"type": @"pointerMove", @"x": @(mouseX), @"y": @(midY - 50), @"duration": shift.intValue > 0 ? @100 : @0},
        @{@"type": @"pointerDown", @"button": @0},
        @{@"type": @"pointerUp", @"button": @0},
      ]},
      @{@"type": @"wheel", @"id": @"wheel", @"actions": @[
        @{@"type": @"scroll", @"x": @(wheelX), @"y": @(midY + 50),
          @"deltaX": @0, @"deltaY": @(-80), @"duration": @200},
      ]},
    ];
    NSError *error = nil;
    XCTAssertTrue([self.testedApplication fb_performW3CActions:sources elementCache:nil error:&error], @"%@", error);
    NSArray *events = [self eventsFromPad:pad endingWith:@"up"];
    NSArray *scrolls = [events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"type == 'scroll'"]];
    NSArray *buttons = [events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"type != 'scroll'"]];
    XCTAssertEqualObjects([buttons valueForKey:@"type"], (@[@"down", @"up"]));
    XCTAssertEqualWithAccuracy([[scrolls valueForKeyPath:@"@sum.deltaY"] doubleValue], 80, 1);
    XCTAssertLessThan([scrolls.lastObject[@"timeMs"] doubleValue], [buttons.firstObject[@"timeMs"] doubleValue]);
    for (NSDictionary *event in events) {
      BOOL scroll = [event[@"type"] isEqual:@"scroll"];
      XCTAssertEqualWithAccuracy([event[@"x"] doubleValue], (scroll ? wheelX : mouseX) - CGRectGetMinX(frame), 2);
      XCTAssertEqualWithAccuracy([event[@"y"] doubleValue], midY + (scroll ? 50 : -50) - CGRectGetMinY(frame), 2);
    }
  }
}

// A wheel-only sequence has no button release to mark completion. XCTest
// can return while the last scroll samples are still missing from the AX
// snapshot. Poll the recording without sending the gesture again.
- (NSArray<NSDictionary *> *)scrollEventsFromPad:(XCUIElement *)pad
                                         deltaX:(double)deltaX
                                         deltaY:(double)deltaY
{
  FBRunLoopSpinner *spinner = [[[FBRunLoopSpinner new] timeout:1] interval:0.05];
  NSPredicate *scroll = [NSPredicate predicateWithFormat:@"type == 'scroll'"];
  __block NSArray *events;
  [spinner spinUntilTrue:^BOOL{
    events = [[self eventsFromPad:pad] filteredArrayUsingPredicate:scroll];
    return fabs([[events valueForKeyPath:@"@sum.deltaX"] doubleValue] - deltaX) <= 1
      && fabs([[events valueForKeyPath:@"@sum.deltaY"] doubleValue] - deltaY) <= 1;
  }];
  return events;
}

- (void)testWheelTargetsAndDurations
{
  XCUIElement *pad = [self openActionsPad];
  CGRect frame = pad.frame;
  double center = floor(CGRectGetMidX(frame));
  NSNumber *y = @(floor(CGRectGetMidY(frame)));
  for (NSNumber *distance in @[@0, @180]) {
    [self.testedApplication.buttons[@"Reset events"].firstMatch click];
    double left = center - distance.doubleValue / 2;
    double right = center + distance.doubleValue / 2;
    NSArray *sources = @[
      @{@"type": @"wheel", @"id": @"horizontal", @"actions": @[
        @{@"type": @"scroll", @"x": @(left), @"y": y, @"deltaX": @120, @"deltaY": @0, @"duration": @500},
      ]},
      @{@"type": @"wheel", @"id": @"vertical", @"actions": @[
        @{@"type": @"scroll", @"x": @(right), @"y": y, @"deltaX": @0, @"deltaY": @(-80), @"duration": @200},
      ]},
    ];
    NSError *error = nil;
    XCTAssertTrue([self.testedApplication fb_performW3CActions:sources elementCache:nil error:&error], @"%@", error);
    NSArray *events = [self scrollEventsFromPad:pad deltaX:-120 deltaY:80];
    NSArray *horizontal = [events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"deltaX != 0"]];
    NSArray *vertical = [events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"deltaY != 0"]];
    XCTAssertEqualWithAccuracy([[horizontal valueForKeyPath:@"@sum.deltaX"] doubleValue], -120, 1);
    XCTAssertEqualWithAccuracy([[vertical valueForKeyPath:@"@sum.deltaY"] doubleValue], 80, 1);
    for (NSDictionary *event in horizontal) {
      XCTAssertEqualWithAccuracy([event[@"x"] doubleValue], left - CGRectGetMinX(frame), 2);
    }
    for (NSDictionary *event in vertical) {
      XCTAssertEqualWithAccuracy([event[@"x"] doubleValue], right - CGRectGetMinX(frame), 2);
    }
    double endX = [horizontal.lastObject[@"timeMs"] doubleValue];
    double startY = [vertical.firstObject[@"timeMs"] doubleValue];
    if (distance.doubleValue == 0) {
      NSPredicate *both = [NSPredicate predicateWithFormat:@"deltaX != 0 AND deltaY != 0"];
      XCTAssertGreaterThan([events filteredArrayUsingPredicate:both].count, 0);
      // Allow for coalesced native events on the two axes.
      XCTAssertGreaterThan(endX - [vertical.lastObject[@"timeMs"] doubleValue], 200);
    } else {
      XCTAssertGreaterThan(startY, endX);
    }
  }
}

- (void)testSameTickWheelAxes
{
  XCUIElement *pad = [self openActionsPad];
  CGRect frame = pad.frame;
  NSNumber *x = @(floor(CGRectGetMidX(frame)));
  NSNumber *y = @(floor(CGRectGetMidY(frame)));
  NSArray *sources = @[
    @{@"type": @"wheel", @"id": @"horizontal", @"actions": @[
      @{@"type": @"scroll", @"x": x, @"y": y, @"deltaX": @120, @"deltaY": @0, @"duration": @400},
    ]},
    @{@"type": @"wheel", @"id": @"vertical", @"actions": @[
      @{@"type": @"scroll", @"x": x, @"y": y, @"deltaX": @0, @"deltaY": @(-80)},
    ]},
  ];
  NSError *error = nil;
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"x": x, @"y": y, @"duration": @100},
    @{@"type": @"pointerDown", @"button": @0},
    @{@"type": @"pointerUp", @"button": @0},
  ]};
  for (NSArray *sequence in @[sources, [@[mouse] arrayByAddingObjectsFromArray:sources]]) {
    [self.testedApplication.buttons[@"Reset events"].firstMatch click];
    XCTAssertTrue([self.testedApplication fb_performW3CActions:sequence elementCache:nil error:&error], @"%@", error);
    NSArray *events = sequence.count == 3
      ? [self eventsFromPad:pad endingWith:@"up"]
      : [self scrollEventsFromPad:pad deltaX:-120 deltaY:80];
    NSArray *scrolls = [events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"type == 'scroll'"]];
    XCTAssertGreaterThan(scrolls.count, 0);
    XCTAssertEqualWithAccuracy([[scrolls valueForKeyPath:@"@sum.deltaX"] doubleValue], -120, 1);
    XCTAssertEqualWithAccuracy([[scrolls valueForKeyPath:@"@sum.deltaY"] doubleValue], 80, 1);
    NSPredicate *diagonal = [NSPredicate predicateWithFormat:@"deltaX != 0 AND deltaY != 0"];
    XCTAssertGreaterThan([scrolls filteredArrayUsingPredicate:diagonal].count, 0);
    if (sequence.count == 3) {
      NSPredicate *buttons = [NSPredicate predicateWithFormat:@"type != 'scroll'"];
      NSArray *click = [events filteredArrayUsingPredicate:buttons];
      XCTAssertEqualObjects([click valueForKey:@"type"], (@[@"down", @"up"]));
      XCTAssertEqualObjects(events.lastObject[@"type"], @"up");
      XCTAssertEqualWithAccuracy([click.firstObject[@"x"] doubleValue], CGRectGetWidth(frame) / 2, 2);
      XCTAssertEqualWithAccuracy([click.firstObject[@"y"] doubleValue], CGRectGetHeight(frame) / 2, 2);
    }
  }
}

- (void)testTwoWheelsInOneTick
{
  XCUIElement *pad = [self openActionsPad];
  NSMutableArray *sources = [NSMutableArray array];
  for (NSNumber *delta in @[@100, @(-100)]) {
    [sources addObject:@{@"type": @"wheel", @"id": delta.stringValue, @"actions": @[
      @{@"type": @"scroll", @"x": @(floor(CGRectGetMidX(pad.frame))), @"y": @(floor(CGRectGetMidY(pad.frame))),
        @"deltaX": @0, @"deltaY": delta, @"duration": @100},
    ]}];
  }
  NSError *error = nil;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:sources elementCache:nil error:&error], @"%@", error);
  NSArray *events = [self eventsFromPad:pad];
  XCTAssertGreaterThan([events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"deltaY > 0"]].count, 0);
  XCTAssertGreaterThan([events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"deltaY < 0"]].count, 0);
}

- (void)testInvalidButtonDoesNotClick
{
  XCUIElement *pad = [self openActionsPad];
  NSArray *actions = @[@{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"origin": pad, @"x": @0, @"y": @0},
    @{@"type": @"pointerDown", @"button": @3},
    @{@"type": @"pointerUp", @"button": @3},
  ]}];
  NSError *error = nil;
  XCTAssertFalse([self.testedApplication fb_performW3CActions:actions elementCache:nil error:&error]);
  XCTAssertNotNil(error);
  XCTAssertEqualObjects([self eventsFromPad:pad], @[]);
}

- (void)testKeyPrecedesSimultaneousScroll
{
  XCUIElement *pad = [self openActionsPad];
  CGRect frame = pad.frame;
  NSArray *sources = @[
    @{@"type": @"wheel", @"id": @"wheel", @"actions": @[
      @{@"type": @"scroll", @"x": @(floor(CGRectGetMidX(frame))), @"y": @(floor(CGRectGetMidY(frame))),
        @"deltaX": @0, @"deltaY": @100, @"duration": @200},
    ]},
    @{@"type": @"key", @"id": @"keyboard", @"actions": @[
      @{@"type": @"keyDown", @"value": @"a"}, @{@"type": @"keyUp", @"value": @"a"},
    ]},
  ];
  NSError *error = nil;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:sources elementCache:nil error:&error], @"%@", error);
  NSArray *types = [[self eventsFromPad:pad] valueForKey:@"type"];
  XCTAssertTrue([types containsObject:@"scroll"], @"%@", types);
  XCTAssertLessThan([types indexOfObject:@"keyDown"], [types indexOfObject:@"scroll"]);
}

- (void)testKeySharesDragStartInEitherSourceOrder
{
  XCUIElement *pad = [self openActionsPad];
  NSDictionary *pause = @{@"type": @"pause"};
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"origin": pad, @"x": @0, @"y": @0},
    @{@"type": @"pointerDown", @"button": @0},
    @{@"type": @"pointerMove", @"origin": @"pointer", @"x": @80, @"y": @0, @"duration": @500},
    @{@"type": @"pointerUp", @"button": @0},
  ]};
  NSDictionary *keyboard = @{@"type": @"key", @"id": @"keyboard", @"actions": @[
    pause, pause, @{@"type": @"keyDown", @"value": @"a"}, @{@"type": @"keyUp", @"value": @"a"},
  ]};
  for (NSArray *sources in @[@[mouse, keyboard], @[keyboard, mouse]]) {
    [self.testedApplication.buttons[@"Reset events"].firstMatch click];
    NSError *error = nil;
    XCTAssertTrue([self.testedApplication fb_performW3CActions:sources elementCache:nil error:&error], @"%@", error);
    NSArray *events = [self eventsFromPad:pad endingWith:@"up"];
    NSArray *types = [events valueForKey:@"type"];
    NSUInteger key = [types indexOfObject:@"keyDown"];
    NSUInteger drag = [types indexOfObject:@"drag"];
    XCTAssertTrue(key != NSNotFound && drag != NSNotFound, @"%@", types);
    if (key == NSNotFound || drag == NSNotFound) {
      return;
    }
    double start = [events.firstObject[@"timeMs"] doubleValue];
    double keyDelay = [events[key][@"timeMs"] doubleValue] - start;
    double held = [events.lastObject[@"timeMs"] doubleValue] - start;
    XCTAssertLessThan(keyDelay, 250, @"Key arrived %.1f ms into a 500 ms drag", keyDelay);
    XCTAssertEqualObjects(types.firstObject, @"down");
    XCTAssertEqualObjects(types.lastObject, @"up");
    XCTAssertLessThan(key, drag);
    XCTAssertGreaterThanOrEqual(held, 450);
  }
}

- (void)testMixedRelativeDragInheritsTickDuration
{
  XCUIElement *pad = [self openActionsPad];
  NSDictionary *pause = @{@"type": @"pause"};
  NSArray *actions = @[
    @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
      @{@"type": @"pointerMove", @"origin": pad, @"x": @0, @"y": @0},
      @{@"type": @"pointerDown", @"button": @0},
      @{@"type": @"pointerMove", @"origin": @"pointer", @"x": @(-80), @"y": @0},
      @{@"type": @"pointerUp", @"button": @0},
    ]},
    @{@"type": @"key", @"id": @"keyboard", @"actions": @[
      pause, pause, @{@"type": @"pause", @"duration": @300},
      @{@"type": @"keyDown", @"value": @"a"}, @{@"type": @"keyUp", @"value": @"a"},
    ]},
  ];
  NSError *error = nil;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:actions elementCache:nil error:&error], @"%@", error);
  NSArray *events = [self eventsFromPad:pad endingWith:@"keyUp"];
  NSArray *drags = [events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"type == 'drag'"]];
  XCTAssertGreaterThan(drags.count, 1);
  XCTAssertEqualObjects(events.firstObject[@"type"], @"down");
  NSPredicate *nonDrag = [NSPredicate predicateWithFormat:@"type != 'drag'"];
  XCTAssertEqualObjects([[events filteredArrayUsingPredicate:nonDrag] valueForKey:@"type"],
                        (@[@"down", @"up", @"keyDown", @"keyUp"]));
  double startX = [events.firstObject[@"x"] doubleValue];
  double startY = [events.firstObject[@"y"] doubleValue];
  for (NSDictionary *drag in drags) {
    double x = [drag[@"x"] doubleValue];
    XCTAssertGreaterThanOrEqual(x, startX - 82);
    XCTAssertLessThanOrEqual(x, startX + 2);
    XCTAssertEqualWithAccuracy([drag[@"y"] doubleValue], startY, 2);
  }
  XCTAssertEqualWithAccuracy([drags.lastObject[@"x"] doubleValue], startX - 80, 2);
  // Allow for event timestamp quantization and delivery jitter.
  XCTAssertGreaterThanOrEqual([drags.lastObject[@"timeMs"] doubleValue] - [events.firstObject[@"timeMs"] doubleValue], 240);
}

- (void)testInterleavedMouseAndKeys
{
  XCUIElement *pad = [self openActionsPad];
  NSDictionary *pause = @{@"type": @"pause", @"duration": @100};
  NSDictionary *mouse = @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
    @{@"type": @"pointerMove", @"origin": pad, @"x": @0, @"y": @0, @"duration": @100},
    @{@"type": @"pointerDown", @"button": @0}, pause, @{@"type": @"pointerUp", @"button": @0}]};
  NSDictionary *keys = @{@"type": @"key", @"id": @"k", @"actions": @[
    pause, pause, @{@"type": @"keyDown", @"value": @"b"}, @{@"type": @"keyUp", @"value": @"b"}]};
  for (NSArray *sequence in @[@[mouse, keys], @[keys, mouse]]) {
    [self.testedApplication.buttons[@"Reset events"].firstMatch click];
    NSError *error = nil;
    BOOL success = [self.testedApplication fb_performW3CActions:sequence elementCache:nil error:&error];
    XCTAssertTrue(success, @"%@", error);
    NSArray *events = [self eventsFromPad:pad endingWith:@"up"];
    XCTAssertEqualObjects([events valueForKey:@"type"], (@[@"down", @"keyDown", @"keyUp", @"up"]), @"%@", events);
    XCTAssertEqualObjects(events.firstObject[@"x"], events.lastObject[@"x"], @"%@", events);
    XCTAssertEqualObjects(events.firstObject[@"y"], events.lastObject[@"y"], @"%@", events);
  }
}

- (void)testComposedKeyInput
{
  [self switchToEditsTab];
  XCUIElement *edit = self.testedApplication.textFields.firstMatch;
  [edit click];
  NSError *error = nil;
  XCTAssertTrue([edit am_clearTextWithError:&error], @"%@", error);
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *value in @[@"🚀", @"e\u0301", @"日"]) {
    [items addObject:@{@"type": @"keyDown", @"value": value}];
    [items addObject:@{@"type": @"keyUp", @"value": value}];
  }
  NSArray *actions = @[@{@"type": @"key", @"id": @"keyboard", @"actions": items}];
  XCTAssertTrue([self.testedApplication fb_performW3CActions:actions elementCache:nil error:&error], @"%@", error);
  XCTAssertEqualObjects([edit.value precomposedStringWithCanonicalMapping], @"🚀é日");
}

- (void)testMixedKeysUseShiftAtKeyDown
{
  XCUIElement *edit = [self focusEmptyRomanKeyField];
  NSError *error = nil;
  NSDictionary *pause = @{@"type": @"pause", @"duration": @100};
  NSArray *actions = @[
    @{@"type": @"pointer", @"id": @"mouse", @"actions": @[
      @{@"type": @"pointerMove", @"origin": edit, @"x": @0, @"y": @0}, pause, pause, pause,
    ]},
    @{@"type": @"key", @"id": @"keyboard", @"actions": @[
      @{@"type": @"keyDown", @"value": @"\uE008"},
      @{@"type": @"keyDown", @"value": @"a"},
      @{@"type": @"keyUp", @"value": @"\uE008"},
      @{@"type": @"keyUp", @"value": @"a"},
    ]},
  ];
  XCTAssertTrue([self.testedApplication fb_performW3CActions:actions elementCache:nil error:&error], @"%@", error);
  XCTAssertEqualObjects(edit.value, @"A");
}

- (void)testKeysWithEmptyActions
{
  [self switchToEditsTab];
  XCUIElement *edit = self.testedApplication.textFields.firstMatch;
  [edit click];
  NSError *clearError;
  XCTAssertTrue([edit am_clearTextWithError:&clearError]);
  XCTAssertNil(clearError);

  NSArray<NSDictionary<NSString *, id> *> *gesture =
  @[@{
    @"type": @"key",
    @"id": @"keyboard",
    @"actions": @[],
  },
  ];
  NSError *error;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:gesture
                                                elementCache:nil
                                                       error:&error]);
  XCTAssertNil(error);
  XCTAssertEqualObjects(edit.value, @"");
}

- (void)testWheelScroll
{
  [self switchToWebViewTab];
  // The other tests expect the Buttons tab
  [self restoreButtonsTabAfterTest];
  NSPredicate *predicate = [NSPredicate predicateWithFormat:@"label BEGINSWITH 'scrollY:' OR value BEGINSWITH 'scrollY:'"];
  XCUIElement *readout = [self.testedApplication.staticTexts matchingPredicate:predicate].firstMatch;
  XCTAssertTrue([readout waitForExistenceWithTimeout:10]);
  // The page keeps its scroll position between the runs
  NSInteger initialY = 0, initialX = 0;
  XCTAssertTrue([self parseReadoutOf:readout y:&initialY x:&initialX]);

  CGRect frame = self.testedApplication.windows.firstMatch.frame;
  NSArray<NSDictionary<NSString *, id> *> *gesture =
  @[@{
    @"type": @"wheel",
    @"id": @"wheel",
    @"actions": @[
      @{@"type": @"scroll", @"x": @(CGRectGetMidX(frame)), @"y": @(CGRectGetMidY(frame)),
        @"deltaX": @50, @"deltaY": @100, @"duration": @100},
      @{@"type": @"pause", @"duration": @100},
    ],
  },
  ];
  NSError *error;
  XCTAssertTrue([self.testedApplication fb_performW3CActions:gesture
                                                elementCache:nil
                                                       error:&error]);
  XCTAssertNil(error);

  // Positive deltas scroll the page down and to the right, as defined by W3C
  NSInteger y = initialY, x = initialX;
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5];
  do {
    [self parseReadoutOf:readout y:&y x:&x];
    if (y != initialY || x != initialX) {
      break;
    }
    [NSThread sleepForTimeInterval:0.2];
  } while ([deadline timeIntervalSinceNow] > 0);
  XCTAssertEqual(y, initialY + 100);
  XCTAssertEqual(x, initialX + 50);
}

- (void)testWheelTrailingPauseDelaysTheCompletion
{
  [self switchToWebViewTab];
  [self restoreButtonsTabAfterTest];
  CGRect frame = self.testedApplication.windows.firstMatch.frame;
  NSArray<NSDictionary<NSString *, id> *> *gesture =
  @[@{
    @"type": @"wheel",
    @"id": @"wheel",
    @"actions": @[
      @{@"type": @"scroll", @"x": @(CGRectGetMidX(frame)), @"y": @(CGRectGetMidY(frame)),
        @"deltaX": @0, @"deltaY": @10, @"duration": @100},
      @{@"type": @"pause", @"duration": @1000},
    ],
  },
  ];
  NSError *error;
  NSDate *start = [NSDate date];
  XCTAssertTrue([self.testedApplication fb_performW3CActions:gesture
                                                elementCache:nil
                                                       error:&error]);
  XCTAssertNil(error);
  // The cursor move and the scroll take 0.3s, the pause follows them
  XCTAssertGreaterThanOrEqual(-[start timeIntervalSinceNow], 1.3);
}

- (BOOL)parseReadoutOf:(XCUIElement *)readout y:(NSInteger *)y x:(NSInteger *)x
{
  NSScanner *scanner = [NSScanner scannerWithString:[self readoutTextOf:readout]];
  return [scanner scanString:@"scrollY:" intoString:nil] && [scanner scanInteger:y]
    && [scanner scanString:@"scrollX:" intoString:nil] && [scanner scanInteger:x];
}

- (NSString *)readoutTextOf:(XCUIElement *)element
{
  return element.label.length > 0 ? element.label : [NSString stringWithFormat:@"%@", element.value];
}

@end
