/**
 * Copyright (c) 2015-present, Facebook, Inc.
 * All rights reserved.
 *
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree. An additional grant
 * of patent rights can be found in the PATENTS file in the same directory.
 */

#import "FBSession.h"
#import "FBSession-Private.h"

#import <objc/runtime.h>

#import "FBConfiguration.h"
#import "FBElementCache.h"
#import "FBExceptions.h"
#import "FBMacros.h"
#import "XCUIApplication+AMHelpers.h"
#import "FBScreenRecordingContainer.h"
#import "FBScreenRecordingPromise.h"
#import "AMWindowUtils.h"
#import "AMVideoRecorder.h"
#import "AMGatekeeperUtils.h"

NSString *const FINDER_BUNDLE_ID = @"com.apple.finder";

@interface FBSession ()
@property (nonatomic, nullable) XCUIApplication *testedApplication;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *windowHandleMap;
@property (nonatomic, copy, nullable) NSString *activeWindowHandle;
@end

@implementation FBSession

- (instancetype)init
{
  if ((self = [super init])) {
    _windowHandleMap = [NSMutableDictionary dictionary];
  }
  return self;
}

static FBSession *_activeSession = nil;

+ (instancetype)activeSession
{
  return _activeSession;
}

+ (void)markSessionActive:(FBSession *)session
{
  [_activeSession kill];
  _activeSession = session;
}

+ (instancetype)sessionWithIdentifier:(NSString *)identifier
{
  if (!identifier) {
    return nil;
  }
  if (![identifier isEqualToString:_activeSession.identifier]) {
    return nil;
  }
  return _activeSession;
}

+ (instancetype)initWithApplication:(XCUIApplication *)application
{
  FBSession *session = [FBSession new];
  session.identifier = [[NSUUID UUID] UUIDString];
  session.testedApplication = application;
  session.elementCache = [FBElementCache new];
  [FBSession markSessionActive:session];
  return session;
}

- (void)kill
{
  if (!self.skipAppTermination
      && nil != self.testedApplication
      && self.testedApplication.state > XCUIApplicationStateNotRunning
      && ![self.testedApplication.am_bundleID isEqualToString:FINDER_BUNDLE_ID]) {
    [self.testedApplication terminate];
  }
  self.testedApplication = nil;
  [self.elementCache reset];
  @synchronized (self) {
    [self.windowHandleMap removeAllObjects];
    self.activeWindowHandle = nil;
  }
  // The recording belongs to the active session, so a stale one must not touch it
  if (_activeSession != self) {
    return;
  }
  FBScreenRecordingContainer *screenRecordingContainer = FBScreenRecordingContainer.sharedInstance;
  NSUUID *videoRecordingId = screenRecordingContainer.screenRecordingPromise.identifier;
  if (nil != videoRecordingId) {
    NSError *error;
    if (![AMVideoRecorder.sharedInstance stopScreenRecordingWithUUID:videoRecordingId error:&error]) {
      NSLog(@"Could not stop the active video recording. Original error: %@", error.description);
    }
  }
  if (nil != screenRecordingContainer.screenRecordingPromise) {
    [screenRecordingContainer reset];
  }
  _activeSession = nil;
}

- (nullable NSString *)windowHandleForIdentities:(nullable NSArray<NSString *> *)identities
                                           error:(NSError **)error
{
  NSMutableArray<NSString *> *validIdentities = [NSMutableArray array];
  for (id identity in identities) {
    if ([identity isKindOfClass:NSString.class] && [(NSString *)identity length] > 0) {
      [validIdentities addObject:identity];
    }
  }
  if (0 == validIdentities.count) {
    if (NULL != error) {
      *error = [NSError errorWithDomain:AMWindowErrorDomain
                                   code:AMWindowErrorFailure
                               userInfo:@{NSLocalizedDescriptionKey: @"Cannot determine a stable window identifier"}];
    }
    return nil;
  }
  @synchronized (self) {
    NSString *handle = nil;
    for (NSString *identity in validIdentities) {
      NSString *existingHandle = self.windowHandleMap[identity];
      if (nil != existingHandle) {
        handle = existingHandle;
        break;
      }
    }
    if (nil == handle) {
      handle = [[NSUUID UUID] UUIDString];
    }
    for (NSString *identity in validIdentities) {
      self.windowHandleMap[identity] = handle;
    }
    return handle;
  }
}

- (nullable NSString *)windowHandleForIdentity:(nullable NSString *)identity
                                         error:(NSError **)error
{
  return [self windowHandleForIdentities:(nil != identity ? @[identity] : nil) error:error];
}

- (nullable NSString *)windowHandleForWindow:(XCUIElement *)window
                                       error:(NSError **)error
{
  NSArray<NSString *> *identities = [AMWindowUtils windowIdentitiesForWindow:window error:error];
  if (nil == identities) {
    return nil;
  }
  return [self windowHandleForIdentities:identities error:error];
}

- (nullable NSArray<NSString *> *)windowHandlesWithError:(NSError **)error
{
  NSArray<NSArray<NSString *> *> *identityGroups = [AMWindowUtils windowIdentityGroupsOfApplication:self.currentApplication
                                                                                              error:error];
  if (nil == identityGroups) {
    return nil;
  }
  NSMutableArray<NSString *> *handles = [NSMutableArray arrayWithCapacity:identityGroups.count];
  for (NSArray<NSString *> *identities in identityGroups) {
    NSString *handle = [self windowHandleForIdentities:identities error:error];
    if (nil == handle) {
      return nil;
    }
    if (![handles containsObject:handle]) {
      [handles addObject:handle];
    }
  }
  return handles.copy;
}

- (nullable NSString *)currentWindowHandleWithError:(NSError **)error
{
  XCUIElement *window = [AMWindowUtils mainWindowOfApplication:self.currentApplication];
  if (nil != window) {
    NSError *windowError = nil;
    NSString *handle = [self windowHandleForWindow:window error:&windowError];
    if (nil != handle) {
      @synchronized (self) {
        self.activeWindowHandle = handle;
      }
      return handle;
    }
    if (nil != windowError) {
      if (NULL != error) {
        *error = windowError;
      }
      return nil;
    }
  }

  NSArray<NSString *> *handles = [self windowHandlesWithError:error];
  if (nil == handles) {
    return nil;
  }
  @synchronized (self) {
    if (0 == handles.count) {
      self.activeWindowHandle = nil;
      return nil;
    }
    if (nil != self.activeWindowHandle && [handles containsObject:self.activeWindowHandle]) {
      return self.activeWindowHandle;
    }
    NSString *resolvedHandle = handles.firstObject;
    self.activeWindowHandle = resolvedHandle;
    return resolvedHandle;
  }
}

- (XCUIApplication *)currentApplication
{
  if (nil != self.testedApplication) {
    if (self.testedApplication.state <= XCUIApplicationStateNotRunning) {
      NSString *description = @"The application under test is not running, possibly crashed";
      @throw [NSException exceptionWithName:FBApplicationCrashedException reason:description userInfo:nil];
    }
    return self.testedApplication;
  }
  return [[XCUIApplication alloc] initWithBundleIdentifier:FINDER_BUNDLE_ID];
}

- (XCUIApplication *)launchApplicationWithBundleId:(nullable NSString *)bundleIdentifier
                                              path:(nullable NSString *)path
                                         arguments:(nullable NSArray<NSString *> *)arguments
                                       environment:(nullable NSDictionary <NSString *, NSString *> *)environment
{
  XCUIApplication *app = [self applicationWithBundleId:bundleIdentifier orPath:path];
  if (app.state <= XCUIApplicationStateNotRunning) {
    [self.class assertLaunchIsNotBlockedForBundleId:bundleIdentifier path:path];
    app.launchArguments = arguments ?: @[];
    app.launchEnvironment = environment ?: @{};
    [app launch];
  } else {
    [app activate];
  }
  self.testedApplication = app;
  return app;
}

- (XCUIApplication *)activateApplicationWithBundleId:(nullable NSString *)bundleIdentifier
                                                path:(nullable NSString *)path
{
  BOOL isCurrentApp = [self isCurrentApplicationForBundleId:bundleIdentifier orPath:path];
  XCUIApplication *app = isCurrentApp
    ? self.testedApplication
    : [self applicationWithBundleId:bundleIdentifier orPath:path];
  if (app.state <= XCUIApplicationStateNotRunning) {
    [self.class assertLaunchIsNotBlockedForBundleId:bundleIdentifier path:path];
  }
  [app activate];
  if (!isCurrentApp) {
    self.testedApplication = app;
  }
  return app;
}

- (BOOL)terminateApplicationWithBundleId:(nullable NSString *)bundleIdentifier
                                    path:(nullable NSString *)path
{
  BOOL isCurrentApp = [self isCurrentApplicationForBundleId:bundleIdentifier orPath:path];
  XCUIApplication *app = isCurrentApp
    ? self.testedApplication
    : [self applicationWithBundleId:bundleIdentifier orPath:path];
  BOOL result = NO;
  if (app.state > XCUIApplicationStateNotRunning) {
    [app terminate];
    result = YES;
  }
  if (isCurrentApp) {
    self.testedApplication = nil;
  }
  return result;
}

- (NSUInteger)applicationStateWithBundleId:(nullable NSString *)bundleIdentifier
                                      path:(nullable NSString *)path
{
  XCUIApplication *app = [self isCurrentApplicationForBundleId:bundleIdentifier orPath:path]
    ? self.testedApplication
    : [self applicationWithBundleId:bundleIdentifier orPath:path];
  return app.state;
}

- (BOOL)isCurrentApplicationForBundleId:(nullable NSString *)bundleId
                                 orPath:(nullable NSString *)path
{
  if (nil == self.testedApplication) {
    return NO;
  }
  if (nil != path) {
    NSURL *appUrl = [NSURL fileURLWithPath:self.testedApplication.am_path].URLByStandardizingPath;
    NSURL *expectedUrl = [NSURL fileURLWithPath:path].URLByStandardizingPath;
    return [appUrl.path compare:expectedUrl.path] == NSOrderedSame;
  }
  return nil != bundleId && [self.testedApplication.am_bundleID isEqualToString:bundleId];
}

+ (void)assertLaunchIsNotBlockedForBundleId:(nullable NSString *)bundleId path:(nullable NSString *)path
{
  NSString *reason = [AMGatekeeperUtils blockingReasonForAppWithBundleId:bundleId path:path];
  if (nil != reason) {
    @throw [NSException exceptionWithName:FBApplicationBlockedException reason:reason userInfo:@{}];
  }
}

- (XCUIApplication *)applicationWithBundleId:(nullable NSString *)bundleId
                                      orPath:(nullable NSString *)path
{
  if (nil == bundleId && nil == path) {
    @throw [NSException exceptionWithName:FBInvalidArgumentException
                                   reason:@"Either app bundle identifier or app path must be provided"
                                 userInfo:@{}];
  }
  return nil != path
    ? [[XCUIApplication alloc] initWithURL:[NSURL fileURLWithPath:(id)path]]
    : [[XCUIApplication alloc] initWithBundleIdentifier:(id)bundleId];
}

@end
