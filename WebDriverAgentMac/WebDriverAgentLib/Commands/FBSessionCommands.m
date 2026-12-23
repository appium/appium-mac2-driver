/**
 * Copyright (c) 2015-present, Facebook, Inc.
 * All rights reserved.
 *
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree. An additional grant
 * of patent rights can be found in the PATENTS file in the same directory.
 */

#import "FBSessionCommands.h"

#import "AMGatekeeperUtils.h"
#import "AMSessionCapabilities.h"
#import "AMSettings.h"
#import "AMXCUIDeviceWrapper.h"
#import "FBConfiguration.h"
#import "FBElementCache.h"
#import "FBExceptions.h"
#import "FBLogger.h"
#import "FBProtocolHelpers.h"
#import "FBRouteRequest.h"
#import "FBSession.h"
#import "FBRuntimeUtils.h"
#import "XCUIApplication+AMHelpers.h"
#import "XCUIApplication+AMUIInterruptions.h"

const static NSString *CAPABILITIES_KEY = @"capabilities";

@implementation FBSessionCommands

#pragma mark - <FBCommandHandler>

+ (NSArray *)routes
{
  return
  @[
    [[FBRoute POST:@"/url"] respondWithTarget:self action:@selector(handleOpenURL:)],
    [[FBRoute POST:@"/session"].withoutSession respondWithTarget:self action:@selector(handleCreateSession:)],
    [[FBRoute POST:@"/wda/apps/launch"] respondWithTarget:self action:@selector(handleSessionAppLaunch:)],
    [[FBRoute POST:@"/wda/apps/activate"] respondWithTarget:self action:@selector(handleSessionAppActivate:)],
    [[FBRoute POST:@"/wda/apps/terminate"] respondWithTarget:self action:@selector(handleSessionAppTerminate:)],
    [[FBRoute POST:@"/wda/apps/state"] respondWithTarget:self action:@selector(handleSessionAppState:)],
    [[FBRoute GET:@""] respondWithTarget:self action:@selector(handleGetActiveSession:)],
    [[FBRoute DELETE:@""] respondWithTarget:self action:@selector(handleDeleteSession:)],
    [[FBRoute GET:@"/status"].withoutSession respondWithTarget:self action:@selector(handleGetStatus:)],

    // Settings endpoints
    [[FBRoute GET:@"/appium/settings"] respondWithTarget:self action:@selector(handleGetSettings:)],
    [[FBRoute POST:@"/appium/settings"] respondWithTarget:self action:@selector(handleSetSettings:)],
  ];
}


#pragma mark - Commands

+ (id<FBResponsePayload>)handleOpenURL:(FBRouteRequest *)request
{
  NSString *urlString = request.arguments[@"url"];
  NSString *bundleId = request.arguments[@"bundleId"];
  NSURL *url = [NSURL URLWithString:urlString];
  if (!url) {
    NSString *message = [NSString stringWithFormat:@"'%@' should be a valid URL", urlString];
    return FBResponseWithStatus([FBCommandStatus invalidArgumentErrorWithMessage:message
                                                                       traceback:nil]);
  }
  if ([AMXCUIDeviceWrapper.sharedDevice supportsOpenUrl] || nil != bundleId) {
    NSError *error;
    BOOL result = nil == bundleId
      ? [AMXCUIDeviceWrapper.sharedDevice openUrl:url error:&error]
      : [AMXCUIDeviceWrapper.sharedDevice openUrl:url withApplication:bundleId error:&error];
    if (!result) {
      NSString *message = [NSString stringWithFormat:@"'%@' cannot be opened: %@", urlString, error.localizedDescription];
      return FBResponseWithStatus([FBCommandStatus unknownErrorWithMessage:message
                                                                 traceback:nil]);
    }
  } else {
    if (![[NSWorkspace sharedWorkspace] openURL:url]) {
      NSString *message = [NSString stringWithFormat:@"'%@' cannot be opened", urlString];
      return FBResponseWithStatus([FBCommandStatus unknownErrorWithMessage:message
                                                                 traceback:nil]);
    }
  }
  return FBResponseWithOK();
}

+ (id<FBResponsePayload>)handleCreateSession:(FBRouteRequest *)request
{
  if (![request.arguments[CAPABILITIES_KEY] isKindOfClass:NSDictionary.class]) {
    NSString *message = [NSString stringWithFormat:@"'%@' key is mandatory to create a new session", CAPABILITIES_KEY];
    return FBResponseWithStatus([FBCommandStatus sessionNotCreatedError:message
                                                              traceback:nil]);
  }

  NSError *error;
  NSDictionary<NSString *, id> *requirements = FBParseCapabilities([request requireDictionaryArgumentWithName:(NSString *)CAPABILITIES_KEY], &error);
  if (nil == requirements) {
    return FBResponseWithStatus([FBCommandStatus sessionNotCreatedError:error.description
                                                              traceback:nil]);
  }

  NSString *bundleID = requirements[AM_BUNDLE_ID_CAPABILITY];
  NSString *appPath = requirements[AM_APP_PATH_CAPABILITY];
  NSString *deepLink = requirements[AM_INITIAL_DEEPLINK_URL_CAPABILITY];
  BOOL noReset = [requirements[AM_NO_RESET_CAPABILITY] boolValue];

  // XCTest is single-threaded, so there can only be one session. A new one always
  // takes over, and the previous one must be gone before any app gets touched.
  [FBSession.activeSession kill];

  XCUIApplication *app = nil;
  BOOL didLaunchApp = NO;
  if (nil == bundleID && nil == appPath && nil == deepLink) {
    // no app to manage
  } else if (nil != deepLink) {
    NSURL *url = [NSURL URLWithString:deepLink];
    NSError *error;
    if (nil != bundleID) {
      // Opening the URL launches the app if it is not running
      app = [[XCUIApplication alloc] initWithBundleIdentifier:bundleID];
      NSString *blockReason = app.state <= XCUIApplicationStateNotRunning
        ? [AMGatekeeperUtils blockingReasonForAppWithBundleId:bundleID path:nil]
        : nil;
      if (nil != blockReason) {
        return FBResponseWithStatus([FBCommandStatus sessionNotCreatedError:blockReason
                                                                  traceback:nil]);
      }
    }
    BOOL success = nil == bundleID
      ? [AMXCUIDeviceWrapper.sharedDevice openUrl:url error:&error]
      : [AMXCUIDeviceWrapper.sharedDevice openUrl:url withApplication:bundleID error:&error];
    if (!success) {
      return FBResponseWithStatus([FBCommandStatus sessionNotCreatedError:error.localizedDescription
                                                                traceback:nil]);
    }
  } else {
    app = nil != appPath
      ? [[XCUIApplication alloc] initWithURL:[NSURL fileURLWithPath:appPath]]
      : [[XCUIApplication alloc] initWithBundleIdentifier:bundleID];
    if (noReset && app.state > XCUIApplicationStateNotRunning) {
      [app activate];
    } else {
      // XCTest would wait for a blocking Gatekeeper dialog forever. A running app is relaunched
      // unless noReset is set, so the (possibly updated) bundle is checked in any case.
      NSString *blockReason = [AMGatekeeperUtils blockingReasonForAppWithBundleId:bundleID path:appPath];
      if (nil != blockReason) {
        return FBResponseWithStatus([FBCommandStatus sessionNotCreatedError:blockReason
                                                                  traceback:nil]);
      }
      NSMutableArray<NSString *> *launchArguments = [NSMutableArray new];
      if (nil != requirements[AM_APP_ARGUMENTS_CAPABILITY]) {
        [launchArguments addObjectsFromArray:(NSArray<NSString *> *)requirements[AM_APP_ARGUMENTS_CAPABILITY]];
      }
      if (nil != requirements[AM_APP_LOCALE_CAPABILITY]) {
        [launchArguments addObjectsFromArray:[self appArgumentsForLocale:requirements[AM_APP_LOCALE_CAPABILITY]]];
      }
      app.launchArguments = [launchArguments copy];
      NSMutableDictionary<NSString *, NSString *> *launchEnv = [NSMutableDictionary new];
      if (nil != requirements[AM_APP_ENVIRONMENT_CAPABILITY]) {
        [launchEnv addEntriesFromDictionary:requirements[AM_APP_ENVIRONMENT_CAPABILITY]];
      }
      if (nil != requirements[AM_APP_TIME_ZONE_CAPABILITY]) {
        launchEnv[@"TZ"] = requirements[AM_APP_TIME_ZONE_CAPABILITY];
      }
      app.launchEnvironment = [launchEnv copy];
      [app launch];
      didLaunchApp = YES;
      if (app.state <= XCUIApplicationStateNotRunning) {
        NSString *message = [NSString stringWithFormat:@"Failed to launch '%@' application", appPath ?: bundleID];
        return FBResponseWithStatus([FBCommandStatus sessionNotCreatedError:message
                                                                  traceback:nil]);
      }
    }
    if (nil != bundleID && nil != appPath) {
      NSString *realBundleID = app.am_bundleID;
      if (![realBundleID isEqualToString:bundleID]) {
        // no session owns the app, so don't leave it behind
        if (didLaunchApp) {
          [app terminate];
        }
        NSString *message = [NSString stringWithFormat:@"The bundle identifier %@ of the '%@' does not match to the one provided in capabilities: %@", 
                             realBundleID, appPath, bundleID];
        return FBResponseWithStatus([FBCommandStatus sessionNotCreatedError:message
                                                                  traceback:nil]);
      }
    }
  }
  // The session is only registered once startup has fully succeeded
  FBSession *session = [FBSession initWithApplication:app];
  if (nil != requirements[AM_SKIP_APP_KILL_CAPABILITY]) {
    session.skipAppTermination = [requirements[AM_SKIP_APP_KILL_CAPABILITY] boolValue];
  } else if (nil == bundleID) {
    // never kill apps that we don't "own"
    session.skipAppTermination = YES;
  } else {
    session.skipAppTermination = noReset;
  }
  session.boundElementsByIndex = NO;

  return FBResponseWithObject(FBSessionCommands.sessionInformation);
}

+ (id<FBResponsePayload>)handleSessionAppLaunch:(FBRouteRequest *)request
{
  [request.session launchApplicationWithBundleId:request.arguments[@"bundleId"]
                                            path:request.arguments[@"path"]
                                       arguments:request.arguments[@"arguments"]
                                     environment:request.arguments[@"environment"]];
  return FBResponseWithOK();
}

+ (id<FBResponsePayload>)handleSessionAppActivate:(FBRouteRequest *)request
{
  [request.session activateApplicationWithBundleId:request.arguments[@"bundleId"]
                                              path:request.arguments[@"path"]];
  return FBResponseWithOK();
}

+ (id<FBResponsePayload>)handleSessionAppTerminate:(FBRouteRequest *)request
{
  BOOL result = [request.session terminateApplicationWithBundleId:request.arguments[@"bundleId"]
                                                             path:request.arguments[@"path"]];
  return FBResponseWithObject(@(result));
}

+ (id<FBResponsePayload>)handleSessionAppState:(FBRouteRequest *)request
{
  NSUInteger state = [request.session applicationStateWithBundleId:request.arguments[@"bundleId"]
                                                              path:request.arguments[@"path"]];
  return FBResponseWithObject(@(state));
}

+ (id<FBResponsePayload>)handleGetActiveSession:(FBRouteRequest *)request
{
  return FBResponseWithObject(FBSessionCommands.sessionInformation);
}

+ (id<FBResponsePayload>)handleDeleteSession:(FBRouteRequest *)request
{
  [request.session kill];
  return FBResponseWithOK();
}

+ (id<FBResponsePayload>)handleGetStatus:(FBRouteRequest *)request
{
  NSMutableDictionary *buildInfo = [NSMutableDictionary dictionaryWithDictionary:@{
    @"time" : [self.class buildTimestamp],
  }];

  return FBResponseWithObject(
    @{
      @"ready" : @YES,
      @"message" : @"WebDriverAgent is ready to accept commands",
      @"state" : @"success",
      @"os" :
        @{
          @"version" : [[NSProcessInfo processInfo] operatingSystemVersionString],
        },
      @"build" : buildInfo.copy
    }
  );
}

+ (id<FBResponsePayload>)handleGetSettings:(FBRouteRequest *)request
{
  XCUIApplication *application = FBSession.activeSession.currentApplication;
  return FBResponseWithObject(
    @{
      AM_BOUND_ELEMENTS_BY_INDEX_SETTING: @(FBSession.activeSession.boundElementsByIndex),
      AM_USE_DEFAULT_UI_INTERRUPTIONS_HANDLING_SETTING: @(!application.am_doesNotHandleUIInterruptions),
      AM_FETCH_FULL_TEXT: @(FBConfiguration.sharedConfiguration.fetchFullText),
      AM_USE_DOM_ID_AS_ACCESSIBILITY_ID: @(FBConfiguration.sharedConfiguration.useDomIdAsAccessibilityId),
      AM_ELEMENTS_CACHE_OVERFLOW_POLICY: FBSession.activeSession.elementCache.overflowPolicy,
    }
  );
}

+ (id<FBResponsePayload>)handleSetSettings:(FBRouteRequest *)request
{
  NSDictionary* settings = [request requireDictionaryArgumentWithName:@"settings"];

  if (nil != [settings objectForKey:AM_BOUND_ELEMENTS_BY_INDEX_SETTING]) {
    FBSession.activeSession.boundElementsByIndex = [[settings objectForKey:AM_BOUND_ELEMENTS_BY_INDEX_SETTING] boolValue];
  }
  if (nil != [settings objectForKey:AM_USE_DEFAULT_UI_INTERRUPTIONS_HANDLING_SETTING]) {
    XCUIApplication *application = FBSession.activeSession.currentApplication;
    application.am_doesNotHandleUIInterruptions = ![[settings objectForKey:AM_USE_DEFAULT_UI_INTERRUPTIONS_HANDLING_SETTING] boolValue];
  }
  if (nil != [settings objectForKey:AM_FETCH_FULL_TEXT]) {
    FBConfiguration.sharedConfiguration.fetchFullText = [settings objectForKey:AM_FETCH_FULL_TEXT];
  }
  if (nil != [settings objectForKey:AM_USE_DOM_ID_AS_ACCESSIBILITY_ID]) {
    FBConfiguration.sharedConfiguration.useDomIdAsAccessibilityId =
      [[settings objectForKey:AM_USE_DOM_ID_AS_ACCESSIBILITY_ID] boolValue];
  }
  if (nil != [settings objectForKey:AM_ELEMENTS_CACHE_OVERFLOW_POLICY]) {
    id policy = [settings objectForKey:AM_ELEMENTS_CACHE_OVERFLOW_POLICY];
    if (![@[AM_ELEMENTS_CACHE_OVERFLOW_POLICY_TRUNCATE, AM_ELEMENTS_CACHE_OVERFLOW_POLICY_THROW] containsObject:policy]) {
      NSString *reason = [NSString stringWithFormat:@"'%@' must be either '%@' or '%@', got '%@'",
                          AM_ELEMENTS_CACHE_OVERFLOW_POLICY, AM_ELEMENTS_CACHE_OVERFLOW_POLICY_TRUNCATE,
                          AM_ELEMENTS_CACHE_OVERFLOW_POLICY_THROW, policy];
      @throw [NSException exceptionWithName:FBInvalidArgumentException reason:reason userInfo:@{}];
    }
    FBSession.activeSession.elementCache.overflowPolicy = policy;
  }

  return [self handleGetSettings:request];
}


#pragma mark - Helpers

+ (NSString *)buildTimestamp
{
  return [NSString stringWithFormat:@"%@ %@",
    [NSString stringWithUTF8String:__DATE__],
    [NSString stringWithUTF8String:__TIME__]
  ];
}

+ (NSDictionary *)sessionInformation
{
  return
  @{
    @"sessionId" : FBSession.activeSession.identifier ?: NSNull.null,
    @"capabilities" : FBSessionCommands.currentCapabilities
  };
}

+ (NSDictionary *)currentCapabilities
{
  XCUIApplication *application = FBSession.activeSession.currentApplication;
  return @{
    @"CFBundleIdentifier": application.am_bundleID ?: [NSNull null],
  };
}

+ (NSArray<NSString *> *)appArgumentsForLocale:(NSDictionary<NSString *, NSString *> *)appLocale
{
  // https://developer.apple.com/forums/thread/678634
  NSMutableArray<NSString *> *result = [NSMutableArray new];
  if (nil != appLocale[@"language"]) {
    [result addObject:@"-AppleLanguages"];
    [result addObject:[NSString stringWithFormat:@"(%@)", appLocale[@"language"]]];
  }
  if (nil != appLocale[@"locale"]) {
    [result addObject:@"-AppleLocale"];
    [result addObject:[NSString stringWithFormat:@"%@", appLocale[@"locale"]]];
  }
  if (nil != appLocale[@"useMetricUnits"]) {
    [result addObject:@"-AppleMetricUnits"];
    [result addObject:[NSString stringWithFormat:@"<%@/>", appLocale[@"useMetricUnits"] ? @"true" : @"false"]];
  }
  if (nil != appLocale[@"measurementUnits"]) {
    [result addObject:@"-AppleMeasurementUnits"];
    [result addObject:[NSString stringWithFormat:@"%@", appLocale[@"measurementUnits"]]];
  }
  if (result.count > 0) {
    [FBLogger logFmt:@"appLocale %@ has been parsed to the following command line arguments: %@", appLocale, result];
  }
  return [result copy];
}

@end
