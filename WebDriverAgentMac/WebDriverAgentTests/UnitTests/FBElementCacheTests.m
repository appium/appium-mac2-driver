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

#import "AMSettings.h"
#import "FBElementCache.h"
#import "FBExceptions.h"
#import "FBProtocolHelpers.h"
#import "FBResponsePayload.h"
#import "RouteResponse.h"

@interface AMCachedElementStub : NSObject
@end

@implementation AMCachedElementStub
- (id)snapshotWithError:(NSError **)error
{
  return self;
}
@end

@interface FBElementCacheTests : XCTestCase
@end

@implementation FBElementCacheTests

- (NSArray *)elementsWithCount:(NSUInteger)count
{
  NSMutableArray *elements = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++) {
    [elements addObject:[AMCachedElementStub new]];
  }
  return elements;
}

- (void)testOversizedResponseKeepsFirstMatchesInOrder
{
  FBElementCache *cache = [FBElementCache new];
  NSArray *elements = [self elementsWithCount:1025];
  RouteResponse *response = [RouteResponse new];
  [FBResponseWithCachedElements(elements, cache) dispatchWithResponse:response];
  NSArray *matches = [NSJSONSerialization JSONObjectWithData:response.responseData options:0 error:nil][@"value"];
  XCTAssertEqual(matches.count, 1024);
  XCTAssertEqual([NSSet setWithArray:matches].count, matches.count);
  for (NSUInteger i = 0; i < matches.count; i++) {
    XCTAssertEqual([cache elementForUUID:FBExtractElement(matches[i])], elements[i]);
  }
}

- (void)testFullBatchEvictsItsLastMatchFirst
{
  FBElementCache *cache = [FBElementCache new];
  NSArray *elements = [self elementsWithCount:1024];
  NSArray<NSString *> *ids = [cache storeElements:elements];
  XCTAssertEqual(ids.count, elements.count);
  [cache storeElement:elements.lastObject];
  XCTAssertThrowsSpecificNamed([cache elementForUUID:ids.lastObject], NSException, FBStaleElementException);
  XCTAssertEqual([cache elementForUUID:ids.firstObject], elements.firstObject);
}

- (void)testOverflowPolicyIsTruncateByDefault
{
  XCTAssertEqualObjects([FBElementCache new].overflowPolicy, AM_ELEMENTS_CACHE_OVERFLOW_POLICY_TRUNCATE);
}

- (void)testThrowPolicyRejectsOversizedResponse
{
  FBElementCache *cache = [FBElementCache new];
  cache.overflowPolicy = AM_ELEMENTS_CACHE_OVERFLOW_POLICY_THROW;
  XCTAssertThrowsSpecificNamed([cache storeElements:[self elementsWithCount:1025]],
                               NSException, FBInvalidArgumentException);
}

- (void)testThrowPolicyAcceptsFullBatch
{
  FBElementCache *cache = [FBElementCache new];
  cache.overflowPolicy = AM_ELEMENTS_CACHE_OVERFLOW_POLICY_THROW;
  NSArray *elements = [self elementsWithCount:1024];
  NSArray<NSString *> *ids = [cache storeElements:elements];
  XCTAssertEqual(ids.count, elements.count);
  XCTAssertEqual([cache elementForUUID:ids.lastObject], elements.lastObject);
}

@end
