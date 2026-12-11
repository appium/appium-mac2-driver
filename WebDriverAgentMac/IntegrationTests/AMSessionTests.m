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

@interface AMStubFailingWindow : NSObject
@end

@implementation AMStubFailingWindow
- (id)snapshotWithError:(NSError **)error
{
  if (NULL != error) {
    *error = nil;
  }
  return [AMTokenlessSnapshot new];
}
@end

@interface AMStubRunningApplication : NSObject
@property (nonatomic) pid_t processIdentifier;
+ (instancetype)applicationWithPID:(pid_t)pid;
@end

@implementation AMStubRunningApplication
+ (instancetype)applicationWithPID:(pid_t)pid
{
  AMStubRunningApplication *app = [self new];
  app.processIdentifier = pid;
  return app;
}
@end

@interface AMStubWindowQuery : NSObject
@property (nonatomic, copy) NSArray<XCUIElement *> *matches;
- (NSArray<XCUIElement *> *)am_allMatches;
@end

@implementation AMStubWindowQuery
- (NSArray<XCUIElement *> *)am_allMatches
{
  return self.matches ?: @[];
}
@end

@interface AMStubApplication : NSObject
@property (nonatomic) int processID;
@property (nonatomic) id accessibilityElement;
@property (nonatomic, copy) NSString *am_bundleID;
@property (nonatomic, strong) id windows;
@end

@implementation AMStubApplication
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

- (void)testCGWindowIdReuseWithoutEmptyPollAndCGOnlyUpgrade
{
  NSError *error = nil;
  NSArray<NSString *> *firstWindow = @[@"xct-old-token", @"cgwindow:404"];
  NSArray<NSString *> *reusedWindow = @[@"xct-new-token", @"cgwindow:404"];
  NSArray<NSString *> *reusedCGOnly = @[@"cgwindow:404"];
  NSArray<NSString *> *oldTokenOnly = @[@"xct-old-token"];

  // Consecutive observations with no empty poll between them (miss count == 0):
  // a conflicting XCTest token must not inherit the previous window's handle.
  NSString *firstHandle = [self.session windowHandleForIdentities:firstWindow error:&error];
  XCTAssertNotNil(firstHandle);
  XCTAssertNil(error);

  NSString *secondHandle = [self.session windowHandleForIdentities:reusedWindow error:&error];
  XCTAssertNotNil(secondHandle);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(secondHandle, firstHandle);

  // The reused CGWindowID now resolves to the new window handle while the old token stays separate.
  NSString *cgLookup = [self.session windowHandleForIdentities:reusedCGOnly error:&error];
  XCTAssertEqualObjects(cgLookup, secondHandle);
  XCTAssertNil(error);
  NSString *oldLookup = [self.session windowHandleForIdentities:oldTokenOnly error:&error];
  XCTAssertEqualObjects(oldLookup, firstHandle);
  XCTAssertNil(error);

  // When two distinct XCTest tokens already have handles, observing the second token with the
  // first handle's reused CGWindowID must keep both handles separate rather than merging them.
  NSArray<NSString *> *windowA = @[@"xct-distinct-a", @"cgwindow:405"];
  NSArray<NSString *> *windowBOnly = @[@"xct-distinct-b"];
  NSArray<NSString *> *windowBWithReusedCG = @[@"xct-distinct-b", @"cgwindow:405"];
  NSString *handleA = [self.session windowHandleForIdentities:windowA error:&error];
  XCTAssertNotNil(handleA);
  XCTAssertNil(error);
  NSString *handleB = [self.session windowHandleForIdentities:windowBOnly error:&error];
  XCTAssertNotNil(handleB);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(handleA, handleB);
  NSString *resolvedB = [self.session windowHandleForIdentities:windowBWithReusedCG error:&error];
  XCTAssertEqualObjects(resolvedB, handleB);
  XCTAssertNil(error);
  XCTAssertEqualObjects([self.session canonicalWindowHandleForHandle:handleA], handleA);

  // A CG-only handle with no previously recorded XCTest token still adopts its first token,
  // and rejects a subsequent conflicting token without any empty poll.
  NSArray<NSString *> *cgOnlyInitial = @[@"cgwindow:406"];
  NSArray<NSString *> *firstObservedToken = @[@"xct-first-token-406", @"cgwindow:406"];
  NSArray<NSString *> *conflictingToken = @[@"xct-second-token-406", @"cgwindow:406"];
  NSString *cgHandle = [self.session windowHandleForIdentities:cgOnlyInitial error:&error];
  XCTAssertNotNil(cgHandle);
  XCTAssertNil(error);
  NSString *upgradedHandle = [self.session windowHandleForIdentities:firstObservedToken error:&error];
  XCTAssertEqualObjects(upgradedHandle, cgHandle);
  XCTAssertNil(error);
  NSString *replacedHandle = [self.session windowHandleForIdentities:conflictingToken error:&error];
  XCTAssertNotNil(replacedHandle);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(replacedHandle, cgHandle);
}

- (void)testWindowHandlePruningIsScopedToEnumeratedApplication
{
  NSError *error = nil;
  NSString *scopeA = @"pid:1001";
  NSString *scopeB = @"pid:2002";
  NSArray<NSString *> *appAWindow = @[@"xct-app-a-1", @"cgwindow:601"];
  NSArray<NSString *> *appBWindow = @[@"xct-app-b-1", @"cgwindow:602"];

  NSString *handleA = [self.session windowHandleForIdentities:appAWindow scope:scopeA error:&error];
  XCTAssertNotNil(handleA);
  XCTAssertNil(error);
  NSString *handleB = [self.session windowHandleForIdentities:appBWindow scope:scopeB error:&error];
  XCTAssertNotNil(handleB);
  XCTAssertNil(error);

  // Enumerating app B twice (even with an empty window list) must not prune app A's handles.
  NSSet<NSString *> *liveB = [NSSet setWithObject:handleB];
  [self.session pruneWindowHandlesWithLiveHandles:liveB scope:scopeB];
  [self.session pruneWindowHandlesWithLiveHandles:liveB scope:scopeB];

  NSString *handleAAfterAppBPolls = [self.session windowHandleForIdentities:appAWindow scope:scopeA error:&error];
  XCTAssertEqualObjects(handleAAfterAppBPolls, handleA);
  XCTAssertNil(error);

  // App B's own closed window is still pruned after two empty polls in scope B, while app A remains intact.
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set] scope:scopeB];
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set] scope:scopeB];

  NSString *handleAAfterAppBEmptyPolls = [self.session windowHandleForIdentities:appAWindow scope:scopeA error:&error];
  XCTAssertEqualObjects(handleAAfterAppBEmptyPolls, handleA);
  XCTAssertNil(error);

  NSString *handleBAfterPrune = [self.session windowHandleForIdentities:appBWindow scope:scopeB error:&error];
  XCTAssertNotNil(handleBAfterPrune);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(handleBAfterPrune, handleB);
}

- (void)testWindowHandleSurvivesSwitchingToAnotherApplication
{
  NSError *error = nil;
  NSString *testedAppBundleId = self.testedApplication.am_bundleID;
  NSString *originalHandleA = [self.session currentWindowHandleWithError:&error];
  XCTAssertNotNil(originalHandleA, @"%@", error);

  @try {
    [self.session launchApplicationWithBundleId:SETTINGS_BUNDLE_ID
                                           path:nil
                                      arguments:nil
                                    environment:nil];
    FBAssertWaitTillBecomesTrue([SETTINGS_BUNDLE_ID isEqualToString:self.session.currentApplication.am_bundleID]);

    error = nil;
    NSArray<NSString *> *settingsHandlesFirst = [self.session windowHandlesWithError:&error];
    XCTAssertNotNil(settingsHandlesFirst, @"%@", error);
    error = nil;
    NSArray<NSString *> *settingsHandlesSecond = [self.session windowHandlesWithError:&error];
    XCTAssertNotNil(settingsHandlesSecond, @"%@", error);

    [self.session activateApplicationWithBundleId:testedAppBundleId path:nil];
    FBAssertWaitTillBecomesTrue([testedAppBundleId isEqualToString:self.session.currentApplication.am_bundleID]);

    error = nil;
    NSString *reactivatedHandleA = [self.session currentWindowHandleWithError:&error];
    XCTAssertEqualObjects(reactivatedHandleA, originalHandleA, @"%@", error);
    error = nil;
    NSArray<NSString *> *reactivatedHandlesA = [self.session windowHandlesWithError:&error];
    XCTAssertNotNil(reactivatedHandlesA, @"%@", error);
    XCTAssertTrue([reactivatedHandlesA containsObject:originalHandleA],
                  @"%@ missing %@", reactivatedHandlesA, originalHandleA);
  } @finally {
    [self.session terminateApplicationWithBundleId:SETTINGS_BUNDLE_ID path:nil];
    [self.session activateApplicationWithBundleId:testedAppBundleId path:nil];
  }
}

- (void)testPartialEnumerationSkipsPruningUntilReadRecovers
{
  // Verify AMWindowUtils reports skipped unidentifiable candidates alongside identifiable windows.
  XCUIElement *realWindow = [AMWindowUtils mainWindowOfApplication:self.testedApplication];
  XCTAssertNotNil(realWindow);

  AMStubFailingWindow *failingWindow = [AMStubFailingWindow new];
  NSArray<XCUIElement *> *mixedWindows = @[realWindow, (XCUIElement *)failingWindow];
  BOOL didSkip = NO;
  NSError *error = nil;
  NSArray<NSArray<NSString *> *> *partialGroups =
    [AMWindowUtils windowIdentityGroupsForWindows:mixedWindows
                      didSkipUnidentifiableWindow:&didSkip
                                            error:&error];
  XCTAssertNotNil(partialGroups, @"%@", error);
  XCTAssertNil(error);
  XCTAssertEqual(partialGroups.count, 1UL);
  XCTAssertTrue(didSkip);

  NSArray<XCUIElement *> *completeWindows = @[realWindow];
  didSkip = YES;
  error = nil;
  NSArray<NSArray<NSString *> *> *completeGroups =
    [AMWindowUtils windowIdentityGroupsForWindows:completeWindows
                      didSkipUnidentifiableWindow:&didSkip
                                            error:&error];
  XCTAssertNotNil(completeGroups, @"%@", error);
  XCTAssertNil(error);
  XCTAssertEqual(completeGroups.count, 1UL);
  XCTAssertFalse(didSkip);

  // Verify FBSession keeps the skipped window's handle intact across consecutive partial polls.
  NSString *scope = @"pid:3003";
  NSArray<NSString *> *win1 = @[@"xct-partial-1", @"cgwindow:701"];
  NSArray<NSString *> *win2 = @[@"xct-partial-2", @"cgwindow:702"];
  NSArray<NSArray<NSString *> *> *bothGroups = @[win1, win2];
  NSArray<NSArray<NSString *> *> *onlyWin1Groups = @[win1];

  NSArray<NSString *> *initialHandles = [self.session windowHandlesForIdentityGroups:bothGroups
                                                         didSkipUnidentifiableWindow:NO
                                                                               scope:scope
                                                                               error:&error];
  XCTAssertEqual(initialHandles.count, 2UL);
  XCTAssertNil(error);
  NSString *handle1 = initialHandles[0];
  NSString *handle2 = initialHandles[1];

  // Inject two consecutive identity-read failures for win2: win1 is still returned, win2 is not pruned.
  NSArray<NSString *> *partialFirst = [self.session windowHandlesForIdentityGroups:onlyWin1Groups
                                                       didSkipUnidentifiableWindow:YES
                                                                             scope:scope
                                                                             error:&error];
  NSArray<NSString *> *expectedOnlyWin1 = @[handle1];
  XCTAssertEqualObjects(partialFirst, expectedOnlyWin1);
  XCTAssertNil(error);

  NSArray<NSString *> *partialSecond = [self.session windowHandlesForIdentityGroups:onlyWin1Groups
                                                        didSkipUnidentifiableWindow:YES
                                                                              scope:scope
                                                                              error:&error];
  XCTAssertEqualObjects(partialSecond, expectedOnlyWin1);
  XCTAssertNil(error);

  // Once reading recovers, win2 retains its original UUID.
  NSArray<NSString *> *recoveredHandles = [self.session windowHandlesForIdentityGroups:bothGroups
                                                           didSkipUnidentifiableWindow:NO
                                                                                 scope:scope
                                                                                 error:&error];
  NSArray<NSString *> *expectedBoth = @[handle1, handle2];
  XCTAssertEqualObjects(recoveredHandles, expectedBoth);
  XCTAssertNil(error);

  // Control: two complete enumerations missing win2 still prune it.
  NSArray<NSString *> *completeMissFirst = [self.session windowHandlesForIdentityGroups:onlyWin1Groups
                                                            didSkipUnidentifiableWindow:NO
                                                                                  scope:scope
                                                                                  error:&error];
  XCTAssertEqualObjects(completeMissFirst, expectedOnlyWin1);
  XCTAssertNil(error);
  NSArray<NSString *> *completeMissSecond = [self.session windowHandlesForIdentityGroups:onlyWin1Groups
                                                             didSkipUnidentifiableWindow:NO
                                                                                   scope:scope
                                                                                   error:&error];
  XCTAssertEqualObjects(completeMissSecond, expectedOnlyWin1);
  XCTAssertNil(error);
  NSArray<NSString *> *reappearedHandles = [self.session windowHandlesForIdentityGroups:bothGroups
                                                            didSkipUnidentifiableWindow:NO
                                                                                  scope:scope
                                                                                  error:&error];
  XCTAssertEqual(reappearedHandles.count, 2UL);
  XCTAssertEqualObjects(reappearedHandles[0], handle1);
  XCTAssertNotEqualObjects(reappearedHandles[1], handle2);
}

- (void)testProcessIdentifierFallbackReturnsZeroWhenBundleIdIsAmbiguous
{
  AMStubRunningApplication *app101 = [AMStubRunningApplication applicationWithPID:101];
  AMStubRunningApplication *app202 = [AMStubRunningApplication applicationWithPID:202];
  NSArray *ambiguousMatches = @[app101, app202];
  NSArray *singleMatch = @[app202];
  NSArray *noMatches = @[];

  AMStubApplication *stubApp = [AMStubApplication new];
  stubApp.processID = 0;
  stubApp.accessibilityElement = nil;
  stubApp.am_bundleID = @"com.example.multi-instance";

  // Multiple instances sharing the bundle ID must return 0 instead of picking firstObject (101).
  pid_t ambiguousPid = [AMWindowUtils processIdentifierOfApplication:(XCUIApplication *)stubApp
                                                 runningApplications:ambiguousMatches];
  XCTAssertEqual(ambiguousPid, (pid_t)0);

  // Zero running matches returns 0.
  pid_t emptyPid = [AMWindowUtils processIdentifierOfApplication:(XCUIApplication *)stubApp
                                             runningApplications:noMatches];
  XCTAssertEqual(emptyPid, (pid_t)0);

  // Exactly one running match succeeds.
  pid_t uniquePid = [AMWindowUtils processIdentifierOfApplication:(XCUIApplication *)stubApp
                                              runningApplications:singleMatch];
  XCTAssertEqual(uniquePid, (pid_t)202);

  // Direct processID lookup still wins even when multiple instances share the bundle ID.
  stubApp.processID = 202;
  pid_t directPid = [AMWindowUtils processIdentifierOfApplication:(XCUIApplication *)stubApp
                                              runningApplications:ambiguousMatches];
  XCTAssertEqual(directPid, (pid_t)202);
}

- (void)testXCTestFallbackMarksEnumerationIncompleteAndPreservesMinimizedHandle
{
  XCUIElement *realWindow = [AMWindowUtils mainWindowOfApplication:self.testedApplication];
  XCTAssertNotNil(realWindow);

  NSError *error = nil;
  NSArray<NSString *> *visibleIdentities = [AMWindowUtils windowIdentitiesForWindow:realWindow error:&error];
  XCTAssertNotNil(visibleIdentities, @"%@", error);
  XCTAssertNil(error);

  NSString *scope = @"pid:4004";
  NSArray<NSString *> *minimizedIdentities = @[@"xct-minimized-token-880", @"cgwindow:881"];
  NSArray<NSArray<NSString *> *> *allGroups = @[visibleIdentities, minimizedIdentities];

  NSArray<NSString *> *initialHandles = [self.session windowHandlesForIdentityGroups:allGroups
                                                         didSkipUnidentifiableWindow:NO
                                                                               scope:scope
                                                                               error:&error];
  XCTAssertEqual(initialHandles.count, 2UL);
  XCTAssertNil(error);
  NSString *visibleHandle = initialHandles[0];
  NSString *minimizedHandle = initialHandles[1];

  // Configure a stub application whose AXWindows lookup returns nil so enumeration falls back
  // to the XCTest hierarchy (which omits minimized windows even when every visible window succeeds).
  AMStubWindowQuery *windowQuery = [AMStubWindowQuery new];
  windowQuery.matches = @[realWindow];
  AMStubApplication *stubApp = [AMStubApplication new];
  stubApp.processID = 0;
  stubApp.accessibilityElement = nil;
  stubApp.am_bundleID = nil;
  stubApp.windows = windowQuery;

  // Simulate two consecutive unavailable AXWindows reads returning only the visible window.
  for (NSUInteger poll = 0; poll < 2; poll++) {
    BOOL isIncomplete = NO;
    error = nil;
    NSArray<NSArray<NSString *> *> *fallbackGroups =
      [AMWindowUtils windowIdentityGroupsOfApplication:(XCUIApplication *)stubApp
                           didSkipUnidentifiableWindow:&isIncomplete
                                                 error:&error];
    XCTAssertNotNil(fallbackGroups, @"%@", error);
    XCTAssertNil(error);
    XCTAssertEqual(fallbackGroups.count, 1UL);
    XCTAssertTrue(isIncomplete);

    NSArray<NSString *> *fallbackHandles = [self.session windowHandlesForIdentityGroups:fallbackGroups
                                                            didSkipUnidentifiableWindow:isIncomplete
                                                                                  scope:scope
                                                                                  error:&error];
    NSArray<NSString *> *expectedVisibleOnly = @[visibleHandle];
    XCTAssertEqualObjects(fallbackHandles, expectedVisibleOnly);
    XCTAssertNil(error);
  }

  // Also verify fallback marks empty visible lists (e.g. all windows minimized) as incomplete.
  windowQuery.matches = @[];
  BOOL emptyFallbackIncomplete = NO;
  error = nil;
  NSArray<NSArray<NSString *> *> *emptyFallbackGroups =
    [AMWindowUtils windowIdentityGroupsOfApplication:(XCUIApplication *)stubApp
                         didSkipUnidentifiableWindow:&emptyFallbackIncomplete
                                               error:&error];
  XCTAssertNotNil(emptyFallbackGroups, @"%@", error);
  XCTAssertNil(error);
  XCTAssertEqual(emptyFallbackGroups.count, 0UL);
  XCTAssertTrue(emptyFallbackIncomplete);

  NSArray<NSString *> *emptyFallbackHandles = [self.session windowHandlesForIdentityGroups:emptyFallbackGroups
                                                               didSkipUnidentifiableWindow:emptyFallbackIncomplete
                                                                                     scope:scope
                                                                                     error:&error];
  XCTAssertEqualObjects(emptyFallbackHandles, @[]);
  XCTAssertNil(error);

  // Restoring the original minimized window token after AXWindows recovers keeps the same UUID.
  NSArray<NSString *> *restoredHandles = [self.session windowHandlesForIdentityGroups:allGroups
                                                          didSkipUnidentifiableWindow:NO
                                                                                scope:scope
                                                                                error:&error];
  NSArray<NSString *> *expectedRestored = @[visibleHandle, minimizedHandle];
  XCTAssertEqualObjects(restoredHandles, expectedRestored);
  XCTAssertNil(error);
}

- (void)testCGOnlyHandleRetainsGracePeriodForFirstTokenAfterSingleMissedPoll
{
  NSError *error = nil;
  NSArray<NSString *> *cgOnly = @[@"cgwindow:880"];
  NSArray<NSString *> *firstTokenWithCG = @[@"xct-first-token-880", @"cgwindow:880"];
  NSArray<NSString *> *conflictingTokenWithCG = @[@"xct-second-token-880", @"cgwindow:880"];

  // 1. Window initially observed only via CGWindowID.
  NSString *originalHandle = [self.session windowHandleForIdentities:cgOnly error:&error];
  XCTAssertNotNil(originalHandle);
  XCTAssertNil(error);

  // 2. Single missed poll keeps the CG-only handle within its one-poll grace period.
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set]];

  // 3. First observed XCTest token binds to the cached CG-only handle rather than allocating a new UUID.
  NSString *upgradedHandle = [self.session windowHandleForIdentities:firstTokenWithCG error:&error];
  XCTAssertEqualObjects(upgradedHandle, originalHandle);
  XCTAssertNil(error);

  // Once a token has been recorded, a single missed poll followed by a different token is rejected.
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set]];
  NSString *reusedHandle = [self.session windowHandleForIdentities:conflictingTokenWithCG error:&error];
  XCTAssertNotNil(reusedHandle);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(reusedHandle, originalHandle);

  // Control: two consecutive missed polls still prune a CG-only handle.
  NSArray<NSString *> *prunedCGOnly = @[@"cgwindow:882"];
  NSArray<NSString *> *prunedFirstToken = @[@"xct-first-token-882", @"cgwindow:882"];
  NSString *prunedOriginalHandle = [self.session windowHandleForIdentities:prunedCGOnly error:&error];
  XCTAssertNotNil(prunedOriginalHandle);
  XCTAssertNil(error);
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set]];
  [self.session pruneWindowHandlesWithLiveHandles:[NSSet set]];
  NSString *afterTwoMissesHandle = [self.session windowHandleForIdentities:prunedFirstToken error:&error];
  XCTAssertNotNil(afterTwoMissesHandle);
  XCTAssertNil(error);
  XCTAssertNotEqualObjects(afterTwoMissesHandle, prunedOriginalHandle);
}

- (void)testIncompleteEmptyFallbackPreservesSelectedMinimizedCurrentHandle
{
  NSError *error = nil;
  NSString *scope = @"pid:5005";
  NSArray<NSString *> *windowA = @[@"xct-min-a", @"cgwindow:901"];
  NSArray<NSString *> *windowB = @[@"xct-min-b", @"cgwindow:902"];
  NSArray<NSArray<NSString *> *> *bothWindows = @[windowA, windowB];

  // Register both windows and select B as the active/current window.
  NSArray<NSString *> *initialHandles = [self.session windowHandlesForIdentityGroups:bothWindows
                                                         didSkipUnidentifiableWindow:NO
                                                                               scope:scope
                                                                               error:&error];
  XCTAssertEqual(initialHandles.count, 2UL);
  XCTAssertNil(error);
  NSString *handleA = initialHandles[0];
  NSString *handleB = initialHandles[1];

  NSString *selectedB = [self.session currentWindowHandleForMainIdentities:windowB
                                                            identityGroups:nil
                                               didSkipUnidentifiableWindow:NO
                                                                     scope:scope
                                                    liveCGWindowIdentities:nil
                                                                     error:&error];
  XCTAssertEqualObjects(selectedB, handleB);
  XCTAssertNil(error);

  // WindowServer still reports both A and B live; an incomplete AX read returning only A
  // must keep B listed in handles and preserve B as the current handle.
  NSSet<NSString *> *bothLiveCG = [NSSet setWithObjects:@"cgwindow:901", @"cgwindow:902", nil];
  NSArray<NSString *> *partialOnlyAHandles = [self.session windowHandlesForIdentityGroups:@[windowA]
                                                              didSkipUnidentifiableWindow:YES
                                                                                    scope:scope
                                                                   liveCGWindowIdentities:bothLiveCG
                                                                                    error:&error];
  NSArray<NSString *> *expectedBoth = @[handleA, handleB];
  XCTAssertEqualObjects(partialOnlyAHandles, expectedBoth);
  XCTAssertNil(error);

  NSString *currentDuringPartialOnlyA = [self.session currentWindowHandleForMainIdentities:nil
                                                                            identityGroups:@[windowA]
                                                               didSkipUnidentifiableWindow:YES
                                                                                     scope:scope
                                                                    liveCGWindowIdentities:bothLiveCG
                                                                                     error:&error];
  XCTAssertEqualObjects(currentDuringPartialOnlyA, handleB);
  XCTAssertNil(error);

  // Both windows are minimized and one AXWindows read fails, falling back to an empty XCTest list;
  // because WindowServer still confirms both CGWindowIDs live, both remain listed and B stays current.
  NSArray<NSString *> *emptyPartialHandles = [self.session windowHandlesForIdentityGroups:@[]
                                                              didSkipUnidentifiableWindow:YES
                                                                                    scope:scope
                                                                   liveCGWindowIdentities:bothLiveCG
                                                                                    error:&error];
  XCTAssertEqual(emptyPartialHandles.count, 2UL);
  XCTAssertEqualObjects([NSSet setWithArray:emptyPartialHandles], [NSSet setWithArray:expectedBoth]);
  XCTAssertNil(error);

  NSString *duringFailedRead = [self.session currentWindowHandleForMainIdentities:nil
                                                                   identityGroups:@[]
                                                      didSkipUnidentifiableWindow:YES
                                                                            scope:scope
                                                           liveCGWindowIdentities:bothLiveCG
                                                                            error:&error];
  XCTAssertEqualObjects(duringFailedRead, handleB);
  XCTAssertNil(error);

  // Once AXWindows recovers with both minimized windows, handles keep their UUIDs and B remains current.
  NSArray<NSString *> *recoveredHandles = [self.session windowHandlesForIdentityGroups:bothWindows
                                                           didSkipUnidentifiableWindow:NO
                                                                                 scope:scope
                                                                                 error:&error];
  XCTAssertEqualObjects(recoveredHandles, expectedBoth);
  XCTAssertNil(error);

  NSString *recoveredCurrent = [self.session currentWindowHandleForMainIdentities:nil
                                                                   identityGroups:bothWindows
                                                      didSkipUnidentifiableWindow:NO
                                                                            scope:scope
                                                           liveCGWindowIdentities:nil
                                                                            error:&error];
  XCTAssertEqualObjects(recoveredCurrent, handleB);
  XCTAssertNil(error);

  // Control: a complete empty enumeration confirms there are no open windows and clears saved selection.
  NSString *afterCompleteEmpty = [self.session currentWindowHandleForMainIdentities:nil
                                                                     identityGroups:@[]
                                                        didSkipUnidentifiableWindow:NO
                                                                              scope:scope
                                                             liveCGWindowIdentities:nil
                                                                              error:&error];
  XCTAssertNil(afterCompleteEmpty);
  XCTAssertNil(error);

  NSString *currentAfterReset = [self.session currentWindowHandleForMainIdentities:nil
                                                                    identityGroups:bothWindows
                                                       didSkipUnidentifiableWindow:NO
                                                                             scope:scope
                                                            liveCGWindowIdentities:nil
                                                                             error:&error];
  XCTAssertEqualObjects(currentAfterReset, handleA);
  XCTAssertNil(error);
}

- (void)testSustainedFallbackReclaimsClosedWindowsWhilePreservingOmittedHandles
{
  NSError *error = nil;

  // Verify liveCGWindowIdentitiesOfApplication returns nil when PID cannot be resolved
  // and returns a set for the running tested application.
  AMStubApplication *pidlessApp = [AMStubApplication new];
  pidlessApp.processID = 0;
  pidlessApp.accessibilityElement = nil;
  pidlessApp.am_bundleID = nil;
  XCTAssertNil([AMWindowUtils liveCGWindowIdentitiesOfApplication:(XCUIApplication *)pidlessApp]);
  NSSet<NSString *> *testedAppCGIds = [AMWindowUtils liveCGWindowIdentitiesOfApplication:self.testedApplication];
  XCTAssertNotNil(testedAppCGIds);

  // 1. Sustained fallback with WindowServer CGWindowID liveness:
  //    one minimized window stays alive across 300 transient windows + two empty polls,
  //    while all 300 confirmed-closed windows are reclaimed.
  NSString *cgScope = @"pid:6006";
  NSArray<NSString *> *minimizedWindow = @[@"xct-sustained-min", @"cgwindow:9900"];
  NSArray<NSString *> *firstClosedWindow = @[@"xct-sustained-0", @"cgwindow:10000"];
  NSArray<NSString *> *lastClosedWindow = @[@"xct-sustained-299", @"cgwindow:10299"];

  NSString *minimizedHandle = [self.session windowHandleForIdentities:minimizedWindow scope:cgScope error:&error];
  XCTAssertNotNil(minimizedHandle);
  XCTAssertNil(error);

  NSString *firstClosedHandle = nil;
  NSString *lastClosedHandle = nil;
  for (NSUInteger i = 0; i < 300; i++) {
    NSString *tokenId = [NSString stringWithFormat:@"xct-sustained-%lu", (unsigned long)i];
    NSString *cgId = [NSString stringWithFormat:@"cgwindow:%lu", (unsigned long)(10000 + i)];
    NSArray<NSArray<NSString *> *> *groups = @[@[tokenId, cgId]];
    NSSet<NSString *> *liveCG = [NSSet setWithObjects:@"cgwindow:9900", cgId, nil];
    NSArray<NSString *> *handles = [self.session windowHandlesForIdentityGroups:groups
                                                    didSkipUnidentifiableWindow:YES
                                                                          scope:cgScope
                                                         liveCGWindowIdentities:liveCG
                                                                          error:&error];
    XCTAssertEqual(handles.count, 2UL);
    XCTAssertTrue([handles containsObject:minimizedHandle]);
    XCTAssertNil(error);
    if (0 == i) {
      firstClosedHandle = handles.firstObject;
    } else if (299 == i) {
      lastClosedHandle = handles.firstObject;
    }
  }

  NSSet<NSString *> *onlyMinimizedCG = [NSSet setWithObject:@"cgwindow:9900"];
  NSArray<NSString *> *expectedMinimizedOnly = @[minimizedHandle];
  for (NSUInteger poll = 0; poll < 2; poll++) {
    NSArray<NSString *> *empty = [self.session windowHandlesForIdentityGroups:@[]
                                                  didSkipUnidentifiableWindow:YES
                                                                        scope:cgScope
                                                       liveCGWindowIdentities:onlyMinimizedCG
                                                                        error:&error];
    XCTAssertEqualObjects(empty, expectedMinimizedOnly);
    XCTAssertNil(error);
  }

  XCTAssertEqual([self.session trackedWindowHandleCountForScope:cgScope], 1UL);
  NSString *minimizedAfterSustained = [self.session windowHandleForIdentities:minimizedWindow scope:cgScope error:&error];
  XCTAssertEqualObjects(minimizedAfterSustained, minimizedHandle);
  XCTAssertNil(error);

  NSString *reopenedFirst = [self.session windowHandleForIdentities:firstClosedWindow scope:cgScope error:&error];
  XCTAssertNotEqualObjects(reopenedFirst, firstClosedHandle);
  XCTAssertNil(error);
  NSString *reopenedLast = [self.session windowHandleForIdentities:lastClosedWindow scope:cgScope error:&error];
  XCTAssertNotEqualObjects(reopenedLast, lastClosedHandle);
  XCTAssertNil(error);

  // 2. Sustained fallback without CGWindowID confirmation (token-only windows):
  //    retained state stays bounded (at most 64 unseen handles, including any protected active handle)
  //    while the active handle and recently omitted handles are preserved.
  NSString *tokenOnlyScope = @"pid:6007";
  NSArray<NSString *> *activeUnconfirmed = @[@"xct-unconfirmed-active"];
  NSString *activeTokenHandle = [self.session currentWindowHandleForMainIdentities:activeUnconfirmed
                                                                    identityGroups:nil
                                                       didSkipUnidentifiableWindow:NO
                                                                             scope:tokenOnlyScope
                                                            liveCGWindowIdentities:nil
                                                                             error:&error];
  XCTAssertNotNil(activeTokenHandle);
  XCTAssertNil(error);

  NSString *oldestTokenHandle = nil;
  NSString *newestTokenHandle = nil;
  for (NSUInteger i = 0; i < 300; i++) {
    NSString *tokenId = [NSString stringWithFormat:@"xct-unconfirmed-%lu", (unsigned long)i];
    NSArray<NSString *> *handles = [self.session windowHandlesForIdentityGroups:@[@[tokenId]]
                                                    didSkipUnidentifiableWindow:YES
                                                                          scope:tokenOnlyScope
                                                         liveCGWindowIdentities:nil
                                                                          error:&error];
    XCTAssertEqual(handles.count, 1UL);
    XCTAssertNil(error);
    // At most 1 currently visible handle + 1 newly omitted in grace period + 64 sustained unseen (incl. active).
    XCTAssertLessThanOrEqual([self.session trackedWindowHandleCountForScope:tokenOnlyScope], 66UL);
    if (0 == i) {
      oldestTokenHandle = handles.firstObject;
    } else if (299 == i) {
      newestTokenHandle = handles.firstObject;
    }
  }
  for (NSUInteger poll = 0; poll < 2; poll++) {
    NSArray<NSString *> *empty = [self.session windowHandlesForIdentityGroups:@[]
                                                  didSkipUnidentifiableWindow:YES
                                                                        scope:tokenOnlyScope
                                                       liveCGWindowIdentities:nil
                                                                        error:&error];
    XCTAssertEqualObjects(empty, @[]);
    XCTAssertNil(error);
  }

  XCTAssertLessThanOrEqual([self.session trackedWindowHandleCountForScope:tokenOnlyScope], 64UL);
  NSString *activeAfterEmpty = [self.session windowHandleForIdentities:activeUnconfirmed
                                                                 scope:tokenOnlyScope
                                                                 error:&error];
  XCTAssertEqualObjects(activeAfterEmpty, activeTokenHandle);
  XCTAssertNil(error);
  NSString *newestAfterEmpty = [self.session windowHandleForIdentities:@[@"xct-unconfirmed-299"]
                                                                 scope:tokenOnlyScope
                                                                 error:&error];
  XCTAssertEqualObjects(newestAfterEmpty, newestTokenHandle);
  XCTAssertNil(error);
  NSString *oldestAfterEmpty = [self.session windowHandleForIdentities:@[@"xct-unconfirmed-0"]
                                                                 scope:tokenOnlyScope
                                                                 error:&error];
  XCTAssertNotEqualObjects(oldestAfterEmpty, oldestTokenHandle);
  XCTAssertNil(error);
}

- (void)testTransientIncompleteReadPreservesAll65TokenOnlyHandlesDuringGracePeriod
{
  NSError *error = nil;
  NSString *scope = @"pid:6008";
  NSMutableArray<NSArray<NSString *> *> *all65Groups = [NSMutableArray arrayWithCapacity:65];
  for (NSUInteger i = 0; i < 65; i++) {
    [all65Groups addObject:@[[NSString stringWithFormat:@"xct-grace-token-%lu", (unsigned long)i]]];
  }

  // Read 1: register 65 open token-only windows.
  NSArray<NSString *> *initialHandles = [self.session windowHandlesForIdentityGroups:all65Groups
                                                         didSkipUnidentifiableWindow:NO
                                                                               scope:scope
                                                                               error:&error];
  XCTAssertEqual(initialHandles.count, 65UL);
  XCTAssertNil(error);

  // Read 2: a single empty incomplete read must keep all 65 newly omitted handles in grace period.
  NSArray<NSString *> *duringEmptyIncomplete = [self.session windowHandlesForIdentityGroups:@[]
                                                                didSkipUnidentifiableWindow:YES
                                                                                      scope:scope
                                                                     liveCGWindowIdentities:nil
                                                                                      error:&error];
  XCTAssertEqualObjects(duringEmptyIncomplete, @[]);
  XCTAssertNil(error);
  XCTAssertEqual([self.session trackedWindowHandleCountForScope:scope], 65UL);

  // Read 3: supplying the same 65 tokens again restores every original UUID unchanged.
  NSArray<NSString *> *recoveredHandles = [self.session windowHandlesForIdentityGroups:all65Groups
                                                           didSkipUnidentifiableWindow:NO
                                                                                 scope:scope
                                                                                 error:&error];
  XCTAssertEqualObjects(recoveredHandles, initialHandles);
  XCTAssertNil(error);

  // Control: two consecutive empty incomplete reads exhaust the grace period and enforce the 64-handle cap.
  for (NSUInteger poll = 0; poll < 2; poll++) {
    NSArray<NSString *> *empty = [self.session windowHandlesForIdentityGroups:@[]
                                                  didSkipUnidentifiableWindow:YES
                                                                        scope:scope
                                                       liveCGWindowIdentities:nil
                                                                        error:&error];
    XCTAssertEqualObjects(empty, @[]);
    XCTAssertNil(error);
  }
  XCTAssertEqual([self.session trackedWindowHandleCountForScope:scope], 64UL);
}

- (void)testIncompleteEmptyReadDoesNotConsumeCompletePruningGracePeriod
{
  NSError *error = nil;
  NSString *scope = @"pid:6009";
  NSArray<NSString *> *tokenOnlyWindow = @[@"xct-incomplete-complete-seq"];
  NSArray<NSArray<NSString *> *> *singleGroup = @[tokenOnlyWindow];

  // Register one token-only window.
  NSArray<NSString *> *initialHandles = [self.session windowHandlesForIdentityGroups:singleGroup
                                                         didSkipUnidentifiableWindow:NO
                                                                               scope:scope
                                                                               error:&error];
  XCTAssertEqual(initialHandles.count, 1UL);
  XCTAssertNil(error);
  NSString *originalHandle = initialHandles.firstObject;

  // Supply an incomplete empty read, then a complete empty read, then the original token.
  // The inconclusive incomplete read must not count toward complete-read two-miss pruning.
  NSArray<NSString *> *incompleteEmpty = [self.session windowHandlesForIdentityGroups:@[]
                                                          didSkipUnidentifiableWindow:YES
                                                                                scope:scope
                                                               liveCGWindowIdentities:nil
                                                                                error:&error];
  XCTAssertEqualObjects(incompleteEmpty, @[]);
  XCTAssertNil(error);

  NSArray<NSString *> *completeEmpty = [self.session windowHandlesForIdentityGroups:@[]
                                                        didSkipUnidentifiableWindow:NO
                                                                              scope:scope
                                                             liveCGWindowIdentities:nil
                                                                              error:&error];
  XCTAssertEqualObjects(completeEmpty, @[]);
  XCTAssertNil(error);

  NSArray<NSString *> *recoveredHandles = [self.session windowHandlesForIdentityGroups:singleGroup
                                                           didSkipUnidentifiableWindow:NO
                                                                                 scope:scope
                                                                                 error:&error];
  NSArray<NSString *> *expectedOriginal = @[originalHandle];
  XCTAssertEqualObjects(recoveredHandles, expectedOriginal);
  XCTAssertNil(error);

  // Even multiple consecutive incomplete empty reads followed by one complete empty read
  // still preserve the UUID until two complete misses occur.
  for (NSUInteger poll = 0; poll < 3; poll++) {
    NSArray<NSString *> *repeatedIncomplete = [self.session windowHandlesForIdentityGroups:@[]
                                                               didSkipUnidentifiableWindow:YES
                                                                                     scope:scope
                                                                    liveCGWindowIdentities:nil
                                                                                     error:&error];
    XCTAssertEqualObjects(repeatedIncomplete, @[]);
    XCTAssertNil(error);
  }
  NSArray<NSString *> *singleCompleteAfterRepeated = [self.session windowHandlesForIdentityGroups:@[]
                                                                      didSkipUnidentifiableWindow:NO
                                                                                            scope:scope
                                                                           liveCGWindowIdentities:nil
                                                                                            error:&error];
  XCTAssertEqualObjects(singleCompleteAfterRepeated, @[]);
  XCTAssertNil(error);

  NSArray<NSString *> *recoveredAfterRepeated = [self.session windowHandlesForIdentityGroups:singleGroup
                                                                 didSkipUnidentifiableWindow:NO
                                                                                       scope:scope
                                                                                       error:&error];
  XCTAssertEqualObjects(recoveredAfterRepeated, expectedOriginal);
  XCTAssertNil(error);

  // Control: two consecutive complete empty reads still prune the token-only window.
  for (NSUInteger poll = 0; poll < 2; poll++) {
    NSArray<NSString *> *empty = [self.session windowHandlesForIdentityGroups:@[]
                                                  didSkipUnidentifiableWindow:NO
                                                                        scope:scope
                                                       liveCGWindowIdentities:nil
                                                                        error:&error];
    XCTAssertEqualObjects(empty, @[]);
    XCTAssertNil(error);
  }
  NSArray<NSString *> *afterCompletePrune = [self.session windowHandlesForIdentityGroups:singleGroup
                                                             didSkipUnidentifiableWindow:NO
                                                                                   scope:scope
                                                                                   error:&error];
  XCTAssertEqual(afterCompletePrune.count, 1UL);
  XCTAssertNotEqualObjects(afterCompletePrune.firstObject, originalHandle);
  XCTAssertNil(error);
}

- (void)testCurrentWindowOnlyPathPeriodicallyReconcilesClosedHandles
{
  NSError *error = nil;

  // 1. Current-window-only path without CGWindowID or full-enumeration input:
  //    replacing the sole open window 300 times stays bounded rather than retaining all 300 entries.
  NSString *unconfirmedScope = @"pid:6010";
  NSString *firstUnconfirmedHandle = nil;
  NSString *lastUnconfirmedHandle = nil;
  for (NSUInteger i = 0; i < 300; i++) {
    NSArray<NSString *> *identities = @[
      [NSString stringWithFormat:@"xct-cur-only-%lu", (unsigned long)i],
      [NSString stringWithFormat:@"cgwindow:%lu", (unsigned long)(11000 + i)],
    ];
    NSString *handle = [self.session currentWindowHandleForMainIdentities:identities
                                                           identityGroups:nil
                                              didSkipUnidentifiableWindow:NO
                                                                    scope:unconfirmedScope
                                                   liveCGWindowIdentities:nil
                                                                    error:&error];
    XCTAssertNotNil(handle);
    XCTAssertNil(error);
    if (0 == i) {
      firstUnconfirmedHandle = handle;
    } else if (299 == i) {
      lastUnconfirmedHandle = handle;
    }
  }
  XCTAssertLessThanOrEqual([self.session trackedWindowHandleCountForScope:unconfirmedScope], 96UL);
  NSString *recheckedLastUnconfirmed = [self.session windowHandleForIdentities:@[@"xct-cur-only-299", @"cgwindow:11299"]
                                                                         scope:unconfirmedScope
                                                                         error:&error];
  XCTAssertEqualObjects(recheckedLastUnconfirmed, lastUnconfirmedHandle);
  XCTAssertNil(error);
  NSString *recheckedFirstUnconfirmed = [self.session windowHandleForIdentities:@[@"xct-cur-only-0", @"cgwindow:11000"]
                                                                          scope:unconfirmedScope
                                                                          error:&error];
  XCTAssertNotEqualObjects(recheckedFirstUnconfirmed, firstUnconfirmedHandle);
  XCTAssertNil(error);

  // 2. Current-window-only path with WindowServer live CGWindowID confirmation:
  //    reclaims closed handles while preserving an open non-main / minimized window across 300 replacements.
  NSString *cgScope = @"pid:6011";
  NSArray<NSString *> *backgroundWindow = @[@"xct-cur-cg-bg", @"cgwindow:11900"];
  NSString *backgroundHandle = [self.session windowHandleForIdentities:backgroundWindow scope:cgScope error:&error];
  XCTAssertNotNil(backgroundHandle);
  XCTAssertNil(error);

  NSString *firstCGHandle = nil;
  NSString *lastCGHandle = nil;
  NSArray<NSString *> *lastCGIdentities = nil;
  NSSet<NSString *> *lastLiveCG = nil;
  for (NSUInteger i = 0; i < 300; i++) {
    NSString *tokenId = [NSString stringWithFormat:@"xct-cur-cg-%lu", (unsigned long)i];
    NSString *cgId = [NSString stringWithFormat:@"cgwindow:%lu", (unsigned long)(12000 + i)];
    NSArray<NSString *> *identities = @[tokenId, cgId];
    NSSet<NSString *> *liveCG = [NSSet setWithObjects:@"cgwindow:11900", cgId, nil];
    NSString *handle = [self.session currentWindowHandleForMainIdentities:identities
                                                           identityGroups:nil
                                              didSkipUnidentifiableWindow:NO
                                                                    scope:cgScope
                                                   liveCGWindowIdentities:liveCG
                                                                    error:&error];
    XCTAssertNotNil(handle);
    XCTAssertNil(error);
    if (0 == i) {
      firstCGHandle = handle;
    } else if (299 == i) {
      lastCGHandle = handle;
      lastCGIdentities = identities;
      lastLiveCG = liveCG;
    }
  }
  XCTAssertLessThanOrEqual([self.session trackedWindowHandleCountForScope:cgScope], 33UL);
  // Two reconciliation intervals on the final window reclaim all remaining closed handles.
  for (NSUInteger i = 0; i < 32; i++) {
    NSString *steady = [self.session currentWindowHandleForMainIdentities:lastCGIdentities
                                                           identityGroups:nil
                                              didSkipUnidentifiableWindow:NO
                                                                    scope:cgScope
                                                   liveCGWindowIdentities:lastLiveCG
                                                                    error:&error];
    XCTAssertEqualObjects(steady, lastCGHandle);
    XCTAssertNil(error);
  }
  XCTAssertEqual([self.session trackedWindowHandleCountForScope:cgScope], 2UL);
  NSString *recheckedBackground = [self.session windowHandleForIdentities:backgroundWindow
                                                                    scope:cgScope
                                                                    error:&error];
  XCTAssertEqualObjects(recheckedBackground, backgroundHandle);
  XCTAssertNil(error);
  NSArray<NSString *> *firstCGWindow = @[@"xct-cur-cg-0", @"cgwindow:12000"];
  NSString *recheckedFirstCG = [self.session windowHandleForIdentities:firstCGWindow
                                                                 scope:cgScope
                                                                 error:&error];
  XCTAssertNotEqualObjects(recheckedFirstCG, firstCGHandle);
  XCTAssertNil(error);

  // 3. Current-window-only path with periodic full-enumeration reconciliation (AX available):
  //    reclaims closed token-only handles while preserving an open non-main token-only window.
  NSString *fullReconcileScope = @"pid:6012";
  NSArray<NSString *> *bgTokenWindow = @[@"xct-cur-full-bg"];
  NSString *bgTokenHandle = [self.session windowHandleForIdentities:bgTokenWindow
                                                              scope:fullReconcileScope
                                                              error:&error];
  XCTAssertNotNil(bgTokenHandle);
  XCTAssertNil(error);

  NSString *firstFullHandle = nil;
  NSString *lastFullHandle = nil;
  NSArray<NSString *> *lastFullIdentities = nil;
  NSArray<NSArray<NSString *> *> *lastFullGroups = nil;
  for (NSUInteger i = 0; i < 300; i++) {
    NSArray<NSString *> *identities = @[[NSString stringWithFormat:@"xct-cur-full-%lu", (unsigned long)i]];
    NSArray<NSArray<NSString *> *> *groups = @[identities, bgTokenWindow];
    NSString *handle = [self.session currentWindowHandleForMainIdentities:identities
                                                           identityGroups:groups
                                              didSkipUnidentifiableWindow:NO
                                                                    scope:fullReconcileScope
                                                   liveCGWindowIdentities:nil
                                                                    error:&error];
    XCTAssertNotNil(handle);
    XCTAssertNil(error);
    if (0 == i) {
      firstFullHandle = handle;
    } else if (299 == i) {
      lastFullHandle = handle;
      lastFullIdentities = identities;
      lastFullGroups = groups;
    }
  }
  XCTAssertLessThanOrEqual([self.session trackedWindowHandleCountForScope:fullReconcileScope], 33UL);
  for (NSUInteger i = 0; i < 32; i++) {
    NSString *steady = [self.session currentWindowHandleForMainIdentities:lastFullIdentities
                                                           identityGroups:lastFullGroups
                                              didSkipUnidentifiableWindow:NO
                                                                    scope:fullReconcileScope
                                                   liveCGWindowIdentities:nil
                                                                    error:&error];
    XCTAssertEqualObjects(steady, lastFullHandle);
    XCTAssertNil(error);
  }
  XCTAssertEqual([self.session trackedWindowHandleCountForScope:fullReconcileScope], 2UL);
  NSString *recheckedBgToken = [self.session windowHandleForIdentities:bgTokenWindow
                                                                 scope:fullReconcileScope
                                                                 error:&error];
  XCTAssertEqualObjects(recheckedBgToken, bgTokenHandle);
  XCTAssertNil(error);
  NSArray<NSString *> *firstFullWindow = @[@"xct-cur-full-0"];
  NSString *recheckedFirstFull = [self.session windowHandleForIdentities:firstFullWindow
                                                                   scope:fullReconcileScope
                                                                   error:&error];
  XCTAssertNotEqualObjects(recheckedFirstFull, firstFullHandle);
  XCTAssertNil(error);
}

@end
