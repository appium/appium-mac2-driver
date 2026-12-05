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
// Keep a handle alive across one missed enumeration (e.g. during window animations or
// transient visibility transitions) before pruning closed windows and stale CGWindowIDs.
static const NSUInteger AM_WINDOW_HANDLE_PRUNE_THRESHOLD = 2;

static BOOL AMIsCGWindowIdentity(NSString *identity)
{
  return [identity hasPrefix:@"cgwindow:"];
}

@interface FBSession ()
@property (nonatomic, nullable) XCUIApplication *testedApplication;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *windowHandleMap;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *windowHandleAliases;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *windowHandleMissCounts;
@property (nonatomic, copy, nullable) NSString *activeWindowHandle;
@end

@implementation FBSession

- (instancetype)init
{
  if ((self = [super init])) {
    _windowHandleMap = [NSMutableDictionary dictionary];
    _windowHandleAliases = [NSMutableDictionary dictionary];
    _windowHandleMissCounts = [NSMutableDictionary dictionary];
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
    [self.windowHandleAliases removeAllObjects];
    [self.windowHandleMissCounts removeAllObjects];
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

- (NSString *)resolvedCanonicalHandleLocked:(NSString *)handle
{
  NSString *current = handle;
  NSUInteger maxHops = self.windowHandleAliases.count;
  for (NSUInteger i = 0; i < maxHops; i++) {
    NSString *next = self.windowHandleAliases[current];
    if (nil == next || [next isEqualToString:current]) {
      break;
    }
    current = next;
  }
  return current;
}

- (NSString *)canonicalWindowHandleForHandle:(NSString *)handle
{
  @synchronized (self) {
    return [self resolvedCanonicalHandleLocked:handle];
  }
}

- (void)pruneWindowHandlesWithLiveHandles:(NSSet<NSString *> *)liveHandles
{
  @synchronized (self) {
    NSMutableSet<NSString *> *canonicalLiveHandles = [NSMutableSet setWithCapacity:liveHandles.count];
    for (NSString *handle in liveHandles) {
      NSString *canonical = [self resolvedCanonicalHandleLocked:handle];
      [canonicalLiveHandles addObject:canonical];
      self.windowHandleMissCounts[canonical] = @0;
    }

    NSMutableSet<NSString *> *trackedHandles = [NSMutableSet setWithArray:self.windowHandleMap.allValues];
    [trackedHandles addObjectsFromArray:self.windowHandleMissCounts.allKeys];

    NSMutableSet<NSString *> *prunedHandles = [NSMutableSet set];
    for (NSString *handle in trackedHandles) {
      if ([canonicalLiveHandles containsObject:handle]) {
        continue;
      }
      NSUInteger misses = self.windowHandleMissCounts[handle].unsignedIntegerValue + 1;
      if (misses >= AM_WINDOW_HANDLE_PRUNE_THRESHOLD) {
        [prunedHandles addObject:handle];
      } else {
        self.windowHandleMissCounts[handle] = @(misses);
      }
    }

    if (0 == prunedHandles.count) {
      return;
    }

    NSMutableArray<NSString *> *identityKeysToRemove = [NSMutableArray array];
    [self.windowHandleMap enumerateKeysAndObjectsUsingBlock:^(NSString *identity, NSString *handle, BOOL * __unused stop) {
      if ([prunedHandles containsObject:handle]) {
        [identityKeysToRemove addObject:identity];
      }
    }];
    [self.windowHandleMap removeObjectsForKeys:identityKeysToRemove];

    NSMutableArray<NSString *> *aliasKeysToRemove = [NSMutableArray array];
    [self.windowHandleAliases enumerateKeysAndObjectsUsingBlock:^(NSString *alias, NSString *target, BOOL * __unused stop) {
      if ([prunedHandles containsObject:alias] || [prunedHandles containsObject:target]) {
        [aliasKeysToRemove addObject:alias];
      }
    }];
    [self.windowHandleAliases removeObjectsForKeys:aliasKeysToRemove];

    [self.windowHandleMissCounts removeObjectsForKeys:prunedHandles.allObjects];

    if (nil != self.activeWindowHandle && [prunedHandles containsObject:self.activeWindowHandle]) {
      self.activeWindowHandle = nil;
    }
  }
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
    BOOL hasFreshNonCGIdentity = NO;
    for (NSString *identity in validIdentities) {
      if (!AMIsCGWindowIdentity(identity) && nil == self.windowHandleMap[identity]) {
        hasFreshNonCGIdentity = YES;
        break;
      }
    }

    NSMutableArray<NSString *> *matchedHandles = [NSMutableArray array];
    for (NSString *identity in validIdentities) {
      NSString *existingHandle = self.windowHandleMap[identity];
      if (nil == existingHandle) {
        continue;
      }
      NSString *canonical = [self resolvedCanonicalHandleLocked:existingHandle];
      // Do not attach a new window (fresh XCTest token) to a stale handle whose CGWindowID
      // was reused after the previous window disappeared from the window list.
      if (AMIsCGWindowIdentity(identity)
          && hasFreshNonCGIdentity
          && self.windowHandleMissCounts[canonical].unsignedIntegerValue > 0) {
        continue;
      }
      if (![matchedHandles containsObject:canonical]) {
        [matchedHandles addObject:canonical];
      }
    }

    NSString *handle = matchedHandles.firstObject ?: [[NSUUID UUID] UUIDString];
    for (NSUInteger i = 1; i < matchedHandles.count; i++) {
      NSString *losingHandle = matchedHandles[i];
      self.windowHandleAliases[losingHandle] = handle;
      for (NSString *aliasKey in self.windowHandleAliases.allKeys) {
        if ([self.windowHandleAliases[aliasKey] isEqualToString:losingHandle]) {
          self.windowHandleAliases[aliasKey] = handle;
        }
      }
      for (NSString *identityKey in self.windowHandleMap.allKeys) {
        if ([self.windowHandleMap[identityKey] isEqualToString:losingHandle]) {
          self.windowHandleMap[identityKey] = handle;
        }
      }
      [self.windowHandleMissCounts removeObjectForKey:losingHandle];
      if ([self.activeWindowHandle isEqualToString:losingHandle]) {
        self.activeWindowHandle = handle;
      }
    }

    for (NSString *identity in validIdentities) {
      self.windowHandleMap[identity] = handle;
    }
    self.windowHandleMissCounts[handle] = @0;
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
  [self pruneWindowHandlesWithLiveHandles:[NSSet setWithArray:handles]];
  return handles.copy;
}

- (nullable NSString *)currentWindowHandleWithError:(NSError **)error
{
  NSError *windowError = nil;
  NSArray<NSString *> *mainIdentities = [AMWindowUtils mainWindowIdentitiesOfApplication:self.currentApplication
                                                                                   error:&windowError];
  if (nil != mainIdentities) {
    NSString *handle = [self windowHandleForIdentities:mainIdentities error:error];
    if (nil != handle) {
      @synchronized (self) {
        self.activeWindowHandle = handle;
      }
      return handle;
    }
    return nil;
  }
  if (nil != windowError) {
    if (NULL != error) {
      *error = windowError;
    }
    return nil;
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
    NSString *canonicalActive = nil != self.activeWindowHandle
      ? [self resolvedCanonicalHandleLocked:self.activeWindowHandle]
      : nil;
    if (nil != canonicalActive && [handles containsObject:canonicalActive]) {
      self.activeWindowHandle = canonicalActive;
      return canonicalActive;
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
