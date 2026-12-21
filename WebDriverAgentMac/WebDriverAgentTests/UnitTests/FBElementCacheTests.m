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
  NSArray *elements = [self elementsWithCount:1001];
  RouteResponse *response = [RouteResponse new];
  [FBResponseWithCachedElements(elements, cache) dispatchWithResponse:response];
  NSArray *matches = [NSJSONSerialization JSONObjectWithData:response.responseData options:0 error:nil][@"value"];
  XCTAssertEqual(matches.count, elements.count);
  XCTAssertEqual([NSSet setWithArray:matches].count, elements.count);
  for (NSUInteger i = 0; i < 1000; i++) {
    XCTAssertEqual([cache elementForUUID:FBExtractElement(matches[i])], elements[i]);
  }
  XCTAssertThrowsSpecificNamed([cache elementForUUID:FBExtractElement(matches.lastObject)],
                               NSException, FBStaleElementException);
}

- (void)testFullBatchEvictsItsLastMatchFirst
{
  FBElementCache *cache = [FBElementCache new];
  NSArray *elements = [self elementsWithCount:1000];
  NSArray<NSString *> *ids = [cache storeElements:elements];
  XCTAssertEqual(ids.count, elements.count);
  [cache storeElement:elements.lastObject];
  XCTAssertThrowsSpecificNamed([cache elementForUUID:ids.lastObject], NSException, FBStaleElementException);
  XCTAssertEqual([cache elementForUUID:ids.firstObject], elements.firstObject);
}

@end
