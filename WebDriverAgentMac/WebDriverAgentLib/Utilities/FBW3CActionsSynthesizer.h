/**
 * Copyright (c) 2015-present, Facebook, Inc.
 * All rights reserved.
 *
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree. An additional grant
 * of patent rights can be found in the PATENTS file in the same directory.
 */

#import "FBBaseActionsSynthesizer.h"

NS_ASSUME_NONNULL_BEGIN

@interface FBW3CActionsSynthesizer : FBBaseActionsSynthesizer

/*! YES if the actions consist of one keyboard and optional none sources */
@property (readonly, nonatomic) BOOL isKeyOnly;

/**
 Performs the actions as a sequence of single-key event records, which keeps the modifiers pressed
 for the time between their key down and key up. Only applicable if `isKeyOnly` is YES.
 */
- (BOOL)performKeyActionsWithError:(NSError **)error;

/*! YES if the actions consist of wheel sources and optional none sources */
@property (readonly, nonatomic) BOOL isWheelOnly;

/**
 Performs the actions tick by tick, so each scroll resolves the element origin right before it starts.
 Only applicable if `isWheelOnly` is YES.
 */
- (BOOL)performWheelActionsWithError:(NSError **)error;

/**
 Performs the actions of any kind, using the dedicated way for the key-only and wheel-only requests.
 The total duration of the actions must not exceed the 5 minutes timeout.
 */
- (BOOL)performActionsWithError:(NSError **)error;

/*! The time in seconds to wait after the synthesized record, so the trailing pauses are respected */
@property (readonly, nonatomic) NSTimeInterval trailingDelay;

@end

NS_ASSUME_NONNULL_END
