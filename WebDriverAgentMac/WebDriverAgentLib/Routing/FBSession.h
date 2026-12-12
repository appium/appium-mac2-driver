/**
 * Copyright (c) 2015-present, Facebook, Inc.
 * All rights reserved.
 *
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree. An additional grant
 * of patent rights can be found in the PATENTS file in the same directory.
 */

#import <XCTest/XCTest.h>

@class FBElementCache;

NS_ASSUME_NONNULL_BEGIN

/*! Exception used to notify about invalid class chain query */
extern NSString *const FINDER_BUNDLE_ID;

/**
 Class that represents testing session
 */
@interface FBSession : NSObject

/*! Application tested during that session */
@property (nonatomic, nonnull, readonly) XCUIApplication *currentApplication;

/*! Session's identifier */
@property (nonatomic, copy, readonly) NSString *identifier;

/*! Element cache related to that session */
@property (nonatomic, strong, readonly) FBElementCache *elementCache;

/*! Whether to avoid app under test killing on session termination */
@property (nonatomic) BOOL skipAppTermination;

/**
 * Whether to bound the lookup results by index.
 * By default this is disabled and bounding by accessibility is used.
 * Read https://stackoverflow.com/questions/49307513/meaning-of-allelementsboundbyaccessibilityelement
 * for more details on these two bounding methods.
 */
@property (nonatomic) BOOL boundElementsByIndex;

+ (nullable instancetype)activeSession;

/**
 Fetches session for given identifier.
 If identifier doesn't match activeSession identifier, will return nil.

 @param identifier Identifier for searched session
 @return session. Can return nil if session does not exists
 */
+ (nullable instancetype)sessionWithIdentifier:(NSString *)identifier;

/**
 Creates and saves new session for application

 @param application The application that we want to create session for
 @return new session
 */
+ (instancetype)initWithApplication:(nullable XCUIApplication *)application;

/**
 Kills application associated with that session and removes session
 */
- (void)kill;

/**
 Returns a stable, session-scoped W3C window handle for the given stable window identities
 (binding all provided identities to the same handle) within an optional process/application
 scope without storing any element in the LRU elementCache.

 @param identities Non-empty list of opaque stable window identity keys for a single window
 @param scope Optional process/application scope key used to isolate pruning across apps
 @param error Populated if no non-empty identity is provided
 @return A stable window handle string, or nil if no identity is available
 */
- (nullable NSString *)windowHandleForIdentities:(nullable NSArray<NSString *> *)identities
                                           scope:(nullable NSString *)scope
                                           error:(NSError **)error;

/**
 Returns a stable, session-scoped W3C window handle for the given stable window identities
 (binding all provided identities to the same handle) without storing any element in the
 LRU elementCache.

 @param identities Non-empty list of opaque stable window identity keys for a single window
 @param error Populated if no non-empty identity is provided
 @return A stable window handle string, or nil if no identity is available
 */
- (nullable NSString *)windowHandleForIdentities:(nullable NSArray<NSString *> *)identities
                                           error:(NSError **)error;

/**
 Returns a stable, session-scoped W3C window handle for the given stable window identity
 without storing any element in the LRU elementCache.

 @param identity Opaque stable window identity key (for example from AMWindowUtils)
 @param error Populated if identity is nil or empty
 @return A stable window handle string, or nil if identity is unavailable
 */
- (nullable NSString *)windowHandleForIdentity:(nullable NSString *)identity
                                         error:(NSError **)error;

/**
 Returns a stable, session-scoped W3C window handle for the given window element
 without storing the element in the LRU elementCache.

 @param window The window element to obtain a handle for
 @param error Populated if the window exists but no stable identity can be obtained
 @return A stable window handle string, or nil if the window no longer exists or cannot be identified
 */
- (nullable NSString *)windowHandleForWindow:(XCUIElement *)window
                                       error:(NSError **)error;

/**
 Resolves any aliased window handle (created when previously separate identities are
 later observed on the same window) to its canonical handle.

 @param handle A window handle previously returned by this session
 @return The canonical window handle, or handle unchanged if it is not aliased
 */
- (NSString *)canonicalWindowHandleForHandle:(NSString *)handle;

/**
 Updates liveness tracking for cached window handles within the given process/application
 scope and prunes entries in that scope that have been absent across multiple full window
 enumerations. Handles belonging to other scopes are left untouched.

 @param liveHandles The set of handles observed in the latest full window enumeration
 @param scope Optional process/application scope key (nil uses the default scope)
 */
- (void)pruneWindowHandlesWithLiveHandles:(NSSet<NSString *> *)liveHandles
                                    scope:(nullable NSString *)scope;

/**
 Updates liveness tracking for cached window handles in the default scope and prunes entries
 that have been absent across multiple full window enumerations.

 @param liveHandles The set of handles observed in the latest full window enumeration
 */
- (void)pruneWindowHandlesWithLiveHandles:(NSSet<NSString *> *)liveHandles;

/**
 Resolves stable window handles for pre-enumerated identity groups in the given scope,
 advancing miss counts and pruning only when no candidate window was skipped.

 @param identityGroups Ordered identity groups for the enumerated windows
 @param didSkipUnidentifiableWindow YES if at least one candidate window could not be
        identified during enumeration, suppressing miss-count advancement for this poll
 @param scope Optional process/application scope key
 @param error Populated if any identity group is empty/invalid
 @return Ordered array of deduplicated window handles, or nil on error
 */
- (nullable NSArray<NSString *> *)windowHandlesForIdentityGroups:(NSArray<NSArray<NSString *> *> *)identityGroups
                                     didSkipUnidentifiableWindow:(BOOL)didSkipUnidentifiableWindow
                                                           scope:(nullable NSString *)scope
                                                           error:(NSError **)error;

/**
 Resolves stable window handles for pre-enumerated identity groups in the given scope.
 When enumeration is incomplete (e.g. XCTest fallback), optional WindowServer live CGWindowID
 identities allow reclaiming confirmed-closed windows while preserving minimized handles;
 when CGWindowID confirmation is unavailable, unseen handles in the scope are bounded by an
 LRU cap to prevent unbounded growth during sustained fallback.
 */
- (nullable NSArray<NSString *> *)windowHandlesForIdentityGroups:(NSArray<NSArray<NSString *> *> *)identityGroups
                                     didSkipUnidentifiableWindow:(BOOL)didSkipUnidentifiableWindow
                                                           scope:(nullable NSString *)scope
                                          liveCGWindowIdentities:(nullable NSSet<NSString *> *)liveCGWindowIdentities
                                                           error:(NSError **)error;

/**
 Resolves the current W3C window handle from pre-enumerated main-window identities and fallback
 identity groups. Only clears the remembered active handle on an empty list when enumeration is
 complete (didSkipUnidentifiableWindow == NO). Periodically reconciles cached handles in the scope
 on the main-window fast path so clients that only query GET /window still reclaim closed handles.
 */
- (nullable NSString *)currentWindowHandleForMainIdentities:(nullable NSArray<NSString *> *)mainIdentities
                                             identityGroups:(nullable NSArray<NSArray<NSString *> *> *)identityGroups
                                didSkipUnidentifiableWindow:(BOOL)didSkipUnidentifiableWindow
                                                      scope:(nullable NSString *)scope
                                     liveCGWindowIdentities:(nullable NSSet<NSString *> *)liveCGWindowIdentities
                                                      error:(NSError **)error;

/**
 Returns the number of tracked window handles currently retained for the given scope
 (nil checks the default scope). Intended for diagnostics and tests.
 */
- (NSUInteger)trackedWindowHandleCountForScope:(nullable NSString *)scope;

/**
 Returns the current W3C window handle for the active application, preserving the handle
 when the window is minimized and no visible windows remain.
 Returns nil without populating error if the application has no open windows.

 @param error Populated if an open window cannot be stably identified
 @return Current window handle string, or nil if there are no open windows or on error
 */
- (nullable NSString *)currentWindowHandleWithError:(NSError **)error;

/**
 Returns stable W3C window handles for all open windows of the active application,
 including minimized windows, in order without duplicates.

 @param error Populated if an open window cannot be stably identified
 @return Array of window handle strings, or nil on error
 */
- (nullable NSArray<NSString *> *)windowHandlesWithError:(NSError **)error;

/**
 Launch an application with given bundle identifier in scope of current session.

 @param bundleIdentifier Valid bundle identifier of the application to be launched
 @param path Full path to the app bundle
 @param arguments The optional array of application command line arguments. The arguments are going to be applied if the application was not running before.
 @param environment The optional dictionary of environment variables for the application, which is going to be executed. The environment variables are going to be applied if the application was not running before.
 @return The application instance
 @throws FBApplicationMethodNotSupportedException if the method is not supported with the current XCTest SDK
 */
- (XCUIApplication *)launchApplicationWithBundleId:(nullable NSString *)bundleIdentifier
                                              path:(nullable NSString *)path
                                         arguments:(nullable NSArray<NSString *> *)arguments
                                       environment:(nullable NSDictionary <NSString *, NSString *> *)environment;

/**
 Activate an application with given bundle identifier in scope of current session.
 !This method is only available since Xcode9 SDK

 @param bundleIdentifier Valid bundle identifier of the application to be activated
 @param path Full path to the app bundle
 @return The application instance
 @throws FBApplicationMethodNotSupportedException if the method is not supported with the current XCTest SDK
 */
- (XCUIApplication *)activateApplicationWithBundleId:(nullable NSString *)bundleIdentifier
                                                path:(nullable NSString *)path;

/**
 Terminate an application with the given bundle id. The application should be previously
 executed by launchApplicationWithBundleId method or passed to the init method.

 @param bundleIdentifier Valid bundle identifier of the application to be terminated
 @param path Full path to the app bundle
 @return Either YES if the app has been successfully terminated or NO if it was not running
 */
- (BOOL)terminateApplicationWithBundleId:(nullable NSString *)bundleIdentifier
                                    path:(nullable NSString *)path;

/**
 Get the state of the particular application in scope of the current session.
 !This method is only returning reliable results since Xcode9 SDK

 @param bundleIdentifier Valid bundle identifier of the application to get the state from
 @param path Full path to the app bundle
 @return Application state as integer number. See
         https://developer.apple.com/documentation/xctest/xcuiapplicationstate?language=objc
         for more details on possible enum values
 */
- (NSUInteger)applicationStateWithBundleId:(nullable NSString *)bundleIdentifier
                                      path:(nullable NSString *)path;

@end

NS_ASSUME_NONNULL_END
