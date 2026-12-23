/**
 * Copyright (c) 2015-present, Facebook, Inc.
 * All rights reserved.
 *
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree. An additional grant
 * of patent rights can be found in the PATENTS file in the same directory.
 */

#import <Foundation/Foundation.h>

@class XCUIElement;

NS_ASSUME_NONNULL_BEGIN

@interface FBElementCache : NSObject

/**
 Stores the element in cache

 @param element element to store
 @return element's uuid
 */
- (NSString *)storeElement:(XCUIElement *)element;

/**
 Stores matches in result order and returns their UUIDs. If the number of
 matches exceeds the cache capacity, only the first matches that fit are
 stored and returned. A warning is logged when the result is truncated.
 */
- (NSArray<NSString *> *)storeElements:(NSArray<XCUIElement *> *)elements;

/**
 Returns cached element

 @param uuidStr uuid of the element to fetch
 @return element
 @throws FBStaleElementException if the found element is not present in DOM anymore
 @throws FBInvalidArgumentException if uuid is nil
 */
- (XCUIElement *)elementForUUID:(NSString *)uuidStr;

/**
 Deletes all previously cached objects
 */
- (void)reset;

@end

NS_ASSUME_NONNULL_END
