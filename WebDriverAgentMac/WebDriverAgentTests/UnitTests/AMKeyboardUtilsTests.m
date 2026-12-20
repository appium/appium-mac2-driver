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

#import "AMKeyboardUtils.h"

// The routing headers are not exported by the framework
@protocol AMKeysRoute <NSObject>
+ (id)handleKeys:(id)request;
@end

// Records the keys, which would be passed to XCTest
@interface AMKeysApplicationStub : NSObject
@property (nonatomic, readonly) NSMutableArray<NSString *> *typedKeys;
@end

@implementation AMKeysApplicationStub
- (instancetype)init
{
  if ((self = [super init])) {
    _typedKeys = [NSMutableArray array];
  }
  return self;
}

- (void)typeKey:(NSString *)key modifierFlags:(XCUIKeyModifierFlags)flags
{
  [self.typedKeys addObject:key];
}
@end

@interface AMKeysSessionStub : NSObject
@property (nonatomic) AMKeysApplicationStub *currentApplication;
@property (nonatomic, nullable) id elementCache;
@end

@implementation AMKeysSessionStub
@end

@interface AMKeyboardUtilsTests : XCTestCase
@end

@implementation AMKeyboardUtilsTests

- (void)assertKeyName:(NSString *)name suggests:(NSString *)suggestion
{
  NSString *message = AMUnknownKeyNameMessage(name);
  NSString *expected = [NSString stringWithFormat:@"Did you mean '%@'?", suggestion];
  XCTAssertTrue([message containsString:expected], @"%@", message);
}

// Calls the /wda/keys route handler and returns its response body
- (NSDictionary *)sendKeys:(NSArray<NSString *> *)keys toApplication:(AMKeysApplicationStub *)application
{
  AMKeysSessionStub *session = [AMKeysSessionStub new];
  session.currentApplication = application;
  NSObject *request = [NSClassFromString(@"FBRouteRequest") new];
  [request setValue:@{} forKey:@"parameters"];
  [request setValue:@{@"keys": keys} forKey:@"arguments"];
  [request setValue:session forKey:@"session"];
  Class<AMKeysRoute> commands = (Class<AMKeysRoute>)NSClassFromString(@"FBElementCommands");
  return [[commands handleKeys:request] valueForKey:@"dictionary"];
}

- (void)testKeysRouteResolvesAliases
{
  AMKeysApplicationStub *application = [AMKeysApplicationStub new];
  NSDictionary *body = [self sendKeys:@[@"a", @"Backspace"] toApplication:application];
  XCTAssertEqualObjects(body[@"value"], NSNull.null);
  XCTAssertEqualObjects(application.typedKeys, (@[@"a", XCUIKeyboardKeyDelete]));
}

- (void)testKeysRouteRejectsUnknownNames
{
  AMKeysApplicationStub *application = [AMKeysApplicationStub new];
  NSDictionary *body = [self sendKeys:@[@"escpae"] toApplication:application];
  XCTAssertEqualObjects(body[@"value"][@"error"], @"invalid argument");
  XCTAssertTrue([body[@"value"][@"message"] containsString:@"Did you mean 'escape'?"], @"%@", body);
  XCTAssertEqualObjects(application.typedKeys, @[]);
}

- (void)testFullKeyNames
{
  XCTAssertEqualObjects(AMKeyValueForName(@"XCUIKeyboardKeyEscape"), XCUIKeyboardKeyEscape);
}

- (void)testShortAliases
{
  XCTAssertEqualObjects(AMKeyValueForName(@"escape"), XCUIKeyboardKeyEscape);
  XCTAssertEqualObjects(AMKeyValueForName(@"esc"), XCUIKeyboardKeyEscape);
  XCTAssertEqualObjects(AMKeyValueForName(@"Delete"), XCUIKeyboardKeyDelete);
  XCTAssertEqualObjects(AMKeyValueForName(@"backspace"), XCUIKeyboardKeyDelete);
  XCTAssertEqualObjects(AMKeyValueForName(@"forwardDelete"), XCUIKeyboardKeyForwardDelete);
  XCTAssertEqualObjects(AMKeyValueForName(@"return"), XCUIKeyboardKeyReturn);
  XCTAssertEqualObjects(AMKeyValueForName(@"enter"), XCUIKeyboardKeyEnter);
  XCTAssertEqualObjects(AMKeyValueForName(@"up"), XCUIKeyboardKeyUpArrow);
  XCTAssertEqualObjects(AMKeyValueForName(@"F12"), XCUIKeyboardKeyF12);
}

- (void)testUnknownNames
{
  XCTAssertNil(AMKeyValueForName(@"a"));
  XCTAssertNil(AMKeyValueForName(@"foo"));
}

- (void)testValidKeysHaveNoError
{
  for (NSString *key in @[@"a", @"", @"😀", @"é", @"esc", @"XCUIKeyboardKeyTab"]) {
    XCTAssertNil(AMUnknownKeyNameMessage(key), @"%@", key);
  }
}

- (void)testSuggestions
{
  [self assertKeyName:@"escpae" suggests:@"escape"];
  [self assertKeyName:@"Retrun" suggests:@"return"];
  [self assertKeyName:@"bakspace" suggests:@"backspace"];
  [self assertKeyName:@"XCUIKeyboardKeyEscpae" suggests:@"XCUIKeyboardKeyEscape"];
}

- (void)testNoSuggestionForDistantNames
{
  for (NSString *key in @[@"foobar", @"xx", @"XCUIKeyboardKey"]) {
    NSString *message = AMUnknownKeyNameMessage(key);
    XCTAssertNotNil(message, @"%@", key);
    XCTAssertFalse([message containsString:@"Did you mean"], @"%@", message);
  }
}

@end
