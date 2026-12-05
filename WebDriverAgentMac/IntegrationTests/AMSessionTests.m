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
#import "AMWindowUtils.h"
#import "FBElementCache.h"
#import "FBExceptions.h"
#import "FBSession.h"
#import "FBTestMacros.h"
#import "XCUIApplication+AMHelpers.h"

@interface AMTokenlessAccessibilityElement : NSObject
@end

@implementation AMTokenlessAccessibilityElement
- (NSData *)_token
{
  return nil;
}
@end

@interface AMTokenlessSnapshot : NSObject
@end

@implementation AMTokenlessSnapshot
- (id)_accessibilityElement
{
  return [AMTokenlessAccessibilityElement new];
}
@end

@interface AMThrowingTokenSnapshot : NSObject
@end

@implementation AMThrowingTokenSnapshot
- (id)valueForKey:(NSString *)key
{
  @throw [NSException exceptionWithName:NSUndefinedKeyException reason:@"token unavailable" userInfo:nil];
}
@end

@interface AMSessionTests : AMIntegrationTestCase
@property (nonatomic) FBSession *session;
@end


static NSString *const SETTINGS_BUNDLE_ID = @"com.apple.systempreferences";

@implementation AMSessionTests

- (void)setUp
{
  [super setUp];
  [self launchApplication];
  self.session = [FBSession initWithApplication:self.testedApplication];
}

- (void)tearDown
{
  [self.session kill];
  [super tearDown];
}

- (void)testNewSessionOverridesThePreviousOne
{
  NSString *oldId = self.session.identifier;
  FBSession *newSession = [FBSession initWithApplication:nil];
  XCTAssertNotEqualObjects(oldId, newSession.identifier);
  XCTAssertEqual(FBSession.activeSession, newSession);
  XCTAssertNil([FBSession sessionWithIdentifier:oldId]);
  // Killing the stale session must not drop the active one
  [self.session kill];
  XCTAssertEqual(FBSession.activeSession, newSession);
  [newSession kill];
  XCTAssertNil(FBSession.activeSession);
}

- (void)testSettingsAppCanBeOpenedInScopeOfTheCurrentSession
{
  [self.session launchApplicationWithBundleId:SETTINGS_BUNDLE_ID
                                         path:nil
                                    arguments:nil
                                  environment:nil];
  XCTAssertEqualObjects(SETTINGS_BUNDLE_ID, self.session.currentApplication.am_bundleID);
  XCTAssertEqual([self.session applicationStateWithBundleId:SETTINGS_BUNDLE_ID path:nil],
                 XCUIApplicationStateRunningForeground);
  [self.session activateApplicationWithBundleId:self.testedApplication.am_bundleID path:nil];
  XCTAssertEqualObjects(self.testedApplication.am_bundleID, self.session.currentApplication.am_bundleID);
  XCTAssertEqual([self.session applicationStateWithBundleId:self.testedApplication.am_bundleID path:nil],
                 XCUIApplicationStateRunningForeground);
}

- (void)testSettingsAppCanBeReopenedInScopeOfTheCurrentSession
{
  [self.session launchApplicationWithBundleId:SETTINGS_BUNDLE_ID
                                         path:nil
                                    arguments:nil
                                  environment:nil];
  FBAssertWaitTillBecomesTrue([SETTINGS_BUNDLE_ID isEqualToString:self.session.currentApplication.am_bundleID]);
  XCTAssertTrue([self.session terminateApplicationWithBundleId:SETTINGS_BUNDLE_ID path:nil]);
  XCUIApplication *app = self.session.currentApplication;
  FBAssertWaitTillBecomesTrue([FINDER_BUNDLE_ID isEqualToString:app.am_bundleID]);
  [self.session launchApplicationWithBundleId:SETTINGS_BUNDLE_ID
                                         path:nil
                                    arguments:nil
                                  environment:nil];
  XCTAssertEqualObjects(SETTINGS_BUNDLE_ID, self.session.currentApplication.am_bundleID);
}

- (void)testMainAppCanBeReactivatedInScopeOfTheCurrentSession
{
  [self.session launchApplicationWithBundleId:SETTINGS_BUNDLE_ID
                                         path:nil
                                    arguments:nil
                                  environment:nil];
  XCTAssertEqualObjects(SETTINGS_BUNDLE_ID, self.session.currentApplication.am_bundleID);
  [self.session activateApplicationWithBundleId:self.testedApplication.am_bundleID path:nil];
  XCTAssertEqualObjects(self.testedApplication.am_bundleID, self.session.currentApplication.am_bundleID);
}

- (void)testMainAppCanBeRestartedInScopeOfTheCurrentSession
{
  NSString *testedAppBundleId = self.testedApplication.am_bundleID;
  NSString *testedAppPath = self.testedApplication.am_path;
  XCTAssertTrue([self.session terminateApplicationWithBundleId:testedAppBundleId path:nil]);
  XCTAssertEqualObjects(FINDER_BUNDLE_ID, self.session.currentApplication.am_bundleID);
  [self.session launchApplicationWithBundleId:testedAppBundleId
                                         path:testedAppPath
                                    arguments:nil
                                  environment:nil];
  XCTAssertEqualObjects(testedAppBundleId, self.session.currentApplication.am_bundleID);
  XCTAssertEqualObjects(testedAppPath, self.session.currentApplication.am_path);
}

- (void)testWindowHandleErrorsWhenTokenIsUnavailable
{
  NSError *error = nil;
  XCTAssertNil([AMWindowUtils windowIdentityForSnapshot:[AMTokenlessSnapshot new] error:&error]);
  XCTAssertEqualObjects(error.domain, AMWindowErrorDomain);
  XCTAssertEqual(error.code, AMWindowErrorFailure);

  error = nil;
  XCTAssertNil([AMWindowUtils windowIdentityForSnapshot:[AMThrowingTokenSnapshot new] error:&error]);
  XCTAssertEqualObjects(error.domain, AMWindowErrorDomain);
  XCTAssertEqual(error.code, AMWindowErrorFailure);

  error = nil;
  XCTAssertNil([self.session windowHandleForIdentity:nil error:&error]);
  XCTAssertEqualObjects(error.domain, AMWindowErrorDomain);
  XCTAssertEqual(error.code, AMWindowErrorFailure);

  error = nil;
  XCTAssertNil([self.session windowHandleForIdentity:@"" error:&error]);
  XCTAssertEqualObjects(error.domain, AMWindowErrorDomain);
  XCTAssertEqual(error.code, AMWindowErrorFailure);

  error = nil;
  NSString *firstHandle = [self.session windowHandleForIdentity:@"stable-token-a" error:&error];
  XCTAssertNotNil(firstHandle);
  XCTAssertNil(error);
  XCTAssertEqualObjects(firstHandle, [self.session windowHandleForIdentity:@"stable-token-a" error:&error]);
  XCTAssertNil(error);
  NSString *secondHandle = [self.session windowHandleForIdentity:@"stable-token-b" error:&error];
  XCTAssertNotNil(secondHandle);
  XCTAssertNotEqualObjects(firstHandle, secondHandle);
  XCTAssertThrowsSpecificNamed([self.session.elementCache elementForUUID:firstHandle],
                               NSException,
                               FBStaleElementException);
}

- (void)testWindowHandleAssociatesMultipleIdentities
{
  NSError *error = nil;
  XCTAssertNil([self.session windowHandleForIdentities:nil error:&error]);
  XCTAssertEqualObjects(error.domain, AMWindowErrorDomain);
  XCTAssertEqual(error.code, AMWindowErrorFailure);

  error = nil;
  XCTAssertNil([self.session windowHandleForIdentities:@[@""] error:&error]);
  XCTAssertEqualObjects(error.domain, AMWindowErrorDomain);
  XCTAssertEqual(error.code, AMWindowErrorFailure);

  // Register both XCTest token and CGWindowID identities for a visible window,
  // then simulate falling back to only CGWindowID after minimization.
  error = nil;
  NSString *handle = [self.session windowHandleForIdentities:@[@"xct-token-1", @"cgwindow:101"] error:&error];
  XCTAssertNotNil(handle);
  XCTAssertNil(error);
  XCTAssertEqualObjects(handle, [self.session windowHandleForIdentities:@[@"cgwindow:101"] error:&error]);
  XCTAssertNil(error);
  XCTAssertEqualObjects(handle, [self.session windowHandleForIdentity:@"xct-token-1" error:&error]);
  XCTAssertNil(error);

  // Reverse direction: initially seen only via AX fallback, then resolved with both identities.
  error = nil;
  NSString *reverseHandle = [self.session windowHandleForIdentities:@[@"cgwindow:202"] error:&error];
  XCTAssertNotNil(reverseHandle);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(handle, reverseHandle);
  NSString *resolvedReverseHandle = [self.session windowHandleForIdentities:@[@"xct-token-2", @"cgwindow:202"]
                                                                      error:&error];
  XCTAssertEqualObjects(reverseHandle, resolvedReverseHandle);
  XCTAssertNil(error);
  XCTAssertEqualObjects(reverseHandle, [self.session windowHandleForIdentity:@"xct-token-2" error:&error]);
  XCTAssertNil(error);
}

- (void)testWindowHandleMergesConflictingHandlesWithAlias
{
  NSError *error = nil;
  NSArray<NSString *> *axOnly = @[@"cgwindow:303"];
  NSArray<NSString *> *tokenOnly = @[@"xct-token-3"];
  NSArray<NSString *> *combined = @[@"xct-token-3", @"cgwindow:303"];

  NSString *axHandle = [self.session windowHandleForIdentities:axOnly error:&error];
  XCTAssertNotNil(axHandle);
  XCTAssertNil(error);

  NSString *tokenHandle = [self.session windowHandleForIdentities:tokenOnly error:&error];
  XCTAssertNotNil(tokenHandle);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(axHandle, tokenHandle);

  NSString *mergedHandle = [self.session windowHandleForIdentities:combined error:&error];
  XCTAssertEqualObjects(mergedHandle, tokenHandle);
  XCTAssertNil(error);

  // The losing handle stays resolvable via canonicalWindowHandleForHandle: rather than becoming orphaned.
  NSString *resolvedAxHandle = [self.session canonicalWindowHandleForHandle:axHandle];
  XCTAssertEqualObjects(resolvedAxHandle, tokenHandle);
  NSString *lookupAfterMerge = [self.session windowHandleForIdentities:axOnly error:&error];
  XCTAssertEqualObjects(lookupAfterMerge, tokenHandle);
  XCTAssertNil(error);
}

- (void)testWindowHandlePruningAndCGWindowIdReuse
{
  NSError *error = nil;
  NSArray<NSString *> *firstWindow = @[@"xct-token-4", @"cgwindow:404"];
  NSArray<NSString *> *reusedCGWindow = @[@"xct-token-5", @"cgwindow:404"];
  NSArray<NSString *> *secondTokenOnly = @[@"xct-token-5"];

  NSString *firstHandle = [self.session windowHandleForIdentities:firstWindow error:&error];
  XCTAssertNotNil(firstHandle);
  XCTAssertNil(error);

  // One missed enumeration keeps the handle stable for transient transitions.
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set]];
  NSString *afterTransientMiss = [self.session windowHandleForIdentities:firstWindow error:&error];
  XCTAssertEqualObjects(afterTransientMiss, firstHandle);
  XCTAssertNil(error);

  // After the window disappears once, a brand-new XCTest token reusing the same CGWindowID
  // must receive a new handle instead of inheriting the closed window's handle.
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set]];
  NSString *secondHandle = [self.session windowHandleForIdentities:reusedCGWindow error:&error];
  XCTAssertNotNil(secondHandle);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(secondHandle, firstHandle);

  // Two consecutive missed enumerations prune closed window entries so the map does not grow unbounded.
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set]];
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set]];
  NSString *afterPrune = [self.session windowHandleForIdentities:secondTokenOnly error:&error];
  XCTAssertNotNil(afterPrune);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(afterPrune, secondHandle);
}

@end
