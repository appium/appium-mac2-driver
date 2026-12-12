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

NS_ASSUME_NONNULL_BEGIN

extern NSString *const AMWindowErrorDomain;

typedef NS_ENUM(NSInteger, AMWindowErrorCode) {
  /** One of the arguments is invalid */
  AMWindowErrorInvalidArgument = 1,
  /** The window could not be changed, for example because the Accessibility permission is missing */
  AMWindowErrorFailure,
  /** The window does not exist anymore or there is no such window */
  AMWindowErrorNotFound,
};

extern NSString *const AMWindowStateNormal;
extern NSString *const AMWindowStateMinimized;
extern NSString *const AMWindowStateMaximized;
extern NSString *const AMWindowStateFullscreen;

/**
 Inspects and changes application windows. Does not depend on the HTTP layer or sessions.

 Whenever possible, windows are inspected and changed through the accessibility interface of XCTest,
 which does not need the Accessibility permission: the window attributes, the minimized windows,
 minimizing, entering and leaving the fullscreen mode and restoring minimized windows.
 If this is not possible, the Accessibility API is used, which requires the process to be trusted.
 Moving and resizing windows always needs the Accessibility permission.
 */
@interface AMWindowUtils : NSObject

/**
 Whether the XCTest accessibility interface is used (YES by default). If it is turned off, only
 the Accessibility API is used. Intended for tests.
 */
@property (class, nonatomic) BOOL usesUnprivilegedRoutes;

/**
 @returns Windows of the given application
 */
+ (NSArray<XCUIElement *> *)windowsOfApplication:(XCUIApplication *)application;

/**
 @returns The window flagged as main, then the focused one, then the first one. Nil if there are no windows
 */
+ (nullable XCUIElement *)mainWindowOfApplication:(XCUIApplication *)application;

/**
 Describes the window. The result contains:
 title, rect (global coordinates), displayId (the display with the biggest part of the window)
 and the isMain, isFocused, isMinimized, isFullscreen, isMovable, isResizable traits.
 isMovable and isResizable are NSNull if the Accessibility permission is not granted,
 and all the traits are NSNull if the window cannot be read at all.

 @returns The window info or nil if the element does not exist anymore
 */
+ (nullable NSDictionary<NSString *, id> *)infoForWindow:(XCUIElement *)window;

/**
 Changes the state and/or geometry of the window.

 @param window the window element
 @param application the application that owns the window
 @param arguments any of: state (normal, minimized, maximized, fullscreen), x, y, width, height
 and displayId. Coordinates are global, or relative to the display if displayId is set.
 minimized and fullscreen states cannot be combined with the geometry, and maximized can only be
 combined with displayId. The geometry (including maximized) needs the Accessibility permission.
 @param error AMWindowErrorInvalidArgument, AMWindowErrorFailure or AMWindowErrorNotFound
 (the element does not exist anymore, for example because the window has been minimized)
 @returns The updated window info in the infoForWindow: format or nil in case of failure
 */
+ (nullable NSDictionary<NSString *, id> *)adjustWindow:(XCUIElement *)window
                                          inApplication:(XCUIApplication *)application
                                          withArguments:(NSDictionary<NSString *, id> *)arguments
                                                  error:(NSError **)error;

/**
 Same as adjustWindow:inApplication:withArguments:error: for the first minimized window of the application.
 Minimized windows cannot be addressed by elements, because they are not a part of the element hierarchy.

 @returns The updated window info or nil in case of failure. AMWindowErrorNotFound is returned
 if there are no minimized windows
 */
+ (nullable NSDictionary<NSString *, id> *)adjustMinimizedWindowOfApplication:(XCUIApplication *)application
                                                                withArguments:(NSDictionary<NSString *, id> *)arguments
                                                                        error:(NSError **)error;

/**
 @returns The number of minimized windows of the application
 */
+ (NSUInteger)minimizedWindowsCountOfApplication:(XCUIApplication *)application;

/**
 Returns all available stable opaque identity strings for the given window snapshot
 (for example both the XCTest accessibility token hash and the CGWindowID when available).
 Populates error with AMWindowErrorFailure if neither identity can be obtained.

 @returns Non-empty array of stable window identity strings, or nil on failure
 */
+ (nullable NSArray<NSString *> *)windowIdentitiesForSnapshot:(id)snapshot error:(NSError **)error;

/**
 Returns a stable opaque identity string for the given window snapshot.
 Populates error with AMWindowErrorFailure if neither the accessibility token nor
 the CGWindowID can be obtained.

 @returns A stable window identity string, or nil on failure
 */
+ (nullable NSString *)windowIdentityForSnapshot:(id)snapshot error:(NSError **)error;

/**
 Returns all available stable opaque identity strings for the given window element.
 Populates error with the snapshot error if taking a snapshot fails, or with
 AMWindowErrorFailure if the window exists but cannot be stably identified.

 @returns Non-empty array of stable window identity strings, or nil if unavailable
 */
+ (nullable NSArray<NSString *> *)windowIdentitiesForWindow:(XCUIElement *)window error:(NSError **)error;

/**
 Returns a stable opaque identity string for the given window element.
 Populates error with the snapshot error if taking a snapshot fails, or with
 AMWindowErrorFailure if the window exists but cannot be stably identified.

 @returns A stable window identity string, or nil if unavailable
 */
+ (nullable NSString *)windowIdentityForWindow:(XCUIElement *)window error:(NSError **)error;

/**
 Returns all available stable opaque identity strings for the main visible window
 of the application without taking a redundant snapshot of the chosen window.
 Returns nil without setting error if the application has no visible windows.

 @returns Non-empty array of stable window identity strings, or nil if no visible window exists or on error
 */
+ (nullable NSArray<NSString *> *)mainWindowIdentitiesOfApplication:(XCUIApplication *)application
                                                              error:(NSError **)error;

/**
 Resolves the process identifier for the given application, using direct XCTest
 lookups first and falling back to bundle-ID matching only when there is a single
 matching running instance. Returns 0 if the PID cannot be determined unambiguously.
 */
+ (pid_t)processIdentifierOfApplication:(XCUIApplication *)application;

/**
 Resolves the process identifier for the given application, optionally supplying the
 candidate running applications for the bundle-ID fallback (intended for tests).
 */
+ (pid_t)processIdentifierOfApplication:(XCUIApplication *)application
                    runningApplications:(nullable NSArray *)runningApplications;

/**
 Returns the set of currently alive CGWindowID identities (formatted as @"cgwindow:<id>")
 owned by the given application according to WindowServer, including minimized and off-screen
 windows. Returns nil if the application's PID cannot be resolved or the query fails.
 */
+ (nullable NSSet<NSString *> *)liveCGWindowIdentitiesOfApplication:(XCUIApplication *)application;

/**
 Returns groups of stable opaque identity strings for all identifiable open windows
 of the application, including minimized windows, in order without duplicates. Each
 element is the list of known identities for a single window. Unidentifiable windows
 are skipped as long as at least one window can be identified.

 @param application The application whose windows should be enumerated
 @param didSkipUnidentifiableWindow Optional out-parameter set to YES if the returned list
        may be incomplete for pruning (either because a candidate window could not be identified
        and was skipped, or because AXWindows was unavailable and enumeration fell back to the
        XCTest hierarchy, which omits minimized windows)
 @param error Populated if open windows exist but none can be identified
 @returns Array of window identity groups, or nil if open windows exist but none can be identified
 */
+ (nullable NSArray<NSArray<NSString *> *> *)windowIdentityGroupsOfApplication:(XCUIApplication *)application
                                                   didSkipUnidentifiableWindow:(nullable BOOL *)didSkipUnidentifiableWindow
                                                                         error:(NSError **)error;

/**
 Resolves groups of stable opaque identity strings for the provided window elements,
 skipping unidentifiable candidates when at least one window can be identified.
 */
+ (nullable NSArray<NSArray<NSString *> *> *)windowIdentityGroupsForWindows:(NSArray<XCUIElement *> *)windows
                                                didSkipUnidentifiableWindow:(nullable BOOL *)didSkipUnidentifiableWindow
                                                                      error:(NSError **)error;

/**
 Returns groups of stable opaque identity strings for all identifiable open windows
 of the application, including minimized windows, in order without duplicates. Each
 element is the list of known identities for a single window. Unidentifiable windows
 are skipped as long as at least one window can be identified.

 @returns Array of window identity groups, or nil if open windows exist but none can be identified
 */
+ (nullable NSArray<NSArray<NSString *> *> *)windowIdentityGroupsOfApplication:(XCUIApplication *)application
                                                                         error:(NSError **)error;

/**
 Returns stable opaque identity strings for all open windows of the application,
 including minimized windows, in order without duplicates.

 @returns Array of window identity strings, or nil if an open window cannot be stably identified
 */
+ (nullable NSArray<NSString *> *)windowIdentitiesOfApplication:(XCUIApplication *)application
                                                          error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
