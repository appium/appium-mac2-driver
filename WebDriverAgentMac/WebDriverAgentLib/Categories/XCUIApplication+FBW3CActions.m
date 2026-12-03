/**
 * Copyright (c) 2015-present, Facebook, Inc.
 * All rights reserved.
 *
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree. An additional grant
 * of patent rights can be found in the PATENTS file in the same directory.
 */

#import "XCUIApplication+FBW3CActions.h"

#import "AMXCUIDeviceWrapper.h"
#import "FBBaseActionsSynthesizer.h"
#import "FBErrorBuilder.h"
#import "FBW3CActionsSynthesizer.h"
#import "XCSynthesizedEventRecord.h"

@implementation XCUIApplication (FBW3CActions)

- (BOOL)fb_performW3CActions:(NSArray *)actions
                elementCache:(FBElementCache *)elementCache
                       error:(NSError **)error
{
  FBW3CActionsSynthesizer *synthesizer = [[FBW3CActionsSynthesizer alloc] initWithActions:actions
                                                                            forApplication:self
                                                                              elementCache:elementCache
                                                                                     error:error];
  if (nil == synthesizer) {
    return NO;
  }
  if (synthesizer.isKeyOnly) {
    return [synthesizer performKeyActionsWithError:error];
  }
  if (synthesizer.isWheelOnly) {
    return [synthesizer performWheelActionsWithError:error];
  }
  XCSynthesizedEventRecord *eventRecord = [synthesizer synthesizeWithError:error];
  if (nil == eventRecord) {
    return NO;
  }
  // A record without events (the pauses only) is not synthesized
  if ((eventRecord.eventPaths.count > 0 || synthesizer.trailingDelay <= 0) &&
      ![AMXCUIDeviceWrapper.sharedDevice synthesizeEvent:eventRecord error:error]) {
    return NO;
  }
  if (synthesizer.trailingDelay > 0) {
    [NSThread sleepForTimeInterval:synthesizer.trailingDelay];
  }
  return YES;
}

@end
