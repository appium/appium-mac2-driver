/**
 * Copyright (c) 2015-present, Facebook, Inc.
 * All rights reserved.
 *
 * This source code is licensed under the BSD-style license found in the
 * LICENSE file in the root directory of this source tree. An additional grant
 * of patent rights can be found in the PATENTS file in the same directory.
 */

#import "AMWindowCommands.h"

#import "AMWindowUtils.h"
#import "FBElementCache.h"
#import "FBRoute.h"
#import "FBRouteRequest.h"
#import "FBSession.h"
#import "XCUIElement+FBFind.h"

@implementation AMWindowCommands

+ (NSArray *)routes
{
  return
  @[
    [[FBRoute GET:@"/window"] respondWithTarget:self action:@selector(handleGetWindowHandle:)],
    [[FBRoute GET:@"/window/handles"] respondWithTarget:self action:@selector(handleGetWindowHandles:)],
    [[FBRoute POST:@"/window/maximize"] respondWithTarget:self action:@selector(handleMaximizeWindow:)],
    [[FBRoute POST:@"/window/fullscreen"] respondWithTarget:self action:@selector(handleFullscreenWindow:)],
    [[FBRoute POST:@"/window/minimize"] respondWithTarget:self action:@selector(handleMinimizeWindow:)],
    [[FBRoute GET:@"/wda/windows"] respondWithTarget:self action:@selector(handleListWindows:)],
    [[FBRoute POST:@"/wda/window/adjust"] respondWithTarget:self action:@selector(handleAdjustWindow:)],
  ];
}

#pragma mark - Commands

+ (id<FBResponsePayload>)handleGetWindowHandle:(FBRouteRequest *)request
{
  XCUIElement *window = [AMWindowUtils mainWindowOfApplication:request.session.currentApplication];
  if (nil == window) {
    return FBResponseWithStatus([FBCommandStatus noSuchWindowErrorWithMessage:@"The current application has no open windows"
                                                                    traceback:nil]);
  }
  NSError *error = nil;
  NSString *handle = [request.session windowHandleForWindow:window error:&error];
  if (nil == handle) {
    if (nil != error) {
      return FBResponseWithStatus([FBCommandStatus unknownErrorWithMessage:error.localizedDescription
                                                                 traceback:nil]);
    }
    return FBResponseWithStatus([FBCommandStatus noSuchWindowErrorWithMessage:@"The current application has no open windows"
                                                                    traceback:nil]);
  }
  return FBResponseWithObject(handle);
}

+ (id<FBResponsePayload>)handleGetWindowHandles:(FBRouteRequest *)request
{
  NSError *error = nil;
  NSArray<NSString *> *identities = [AMWindowUtils windowIdentitiesOfApplication:request.session.currentApplication
                                                                           error:&error];
  if (nil == identities) {
    return FBResponseWithStatus([FBCommandStatus unknownErrorWithMessage:error.localizedDescription ?: @"Cannot list window handles"
                                                               traceback:nil]);
  }
  NSMutableArray<NSString *> *handles = [NSMutableArray arrayWithCapacity:identities.count];
  for (NSString *identity in identities) {
    NSString *handle = [request.session windowHandleForIdentity:identity error:&error];
    if (nil == handle) {
      return FBResponseWithStatus([FBCommandStatus unknownErrorWithMessage:error.localizedDescription ?: @"Cannot determine a stable window identifier"
                                                                 traceback:nil]);
    }
    [handles addObject:handle];
  }
  return FBResponseWithObject(handles.copy);
}

+ (id<FBResponsePayload>)handleMaximizeWindow:(FBRouteRequest *)request
{
  return [self performClickWithButtonId:@"_XCUI:FullScreenWindow"
                                request:request
                           errorMessage:[NSString stringWithFormat:@"%@ window cannot be maximized because the corresponding button is not available", request.session.currentApplication.description]];
}

+ (id<FBResponsePayload>)handleFullscreenWindow:(FBRouteRequest *)request
{
  return [self performClickWithButtonId:@"_XCUI:FullScreenWindow"
                                request:request
                           errorMessage:[NSString stringWithFormat:@"%@ window cannot be put into fullscreen mode because the corresponding button is not available", request.session.currentApplication.description]];
}

+ (id<FBResponsePayload>)handleMinimizeWindow:(FBRouteRequest *)request
{
  return [self performClickWithButtonId:@"_XCUI:MinimizeWindow"
                                request:request
                           errorMessage:[NSString stringWithFormat:@"%@ window cannot be minimized because the corresponding button is not available", request.session.currentApplication.description]];
}

+ (id<FBResponsePayload>)handleListWindows:(FBRouteRequest *)request
{
  FBElementCache *cache = request.session.elementCache;
  NSMutableArray *result = [NSMutableArray array];
  for (XCUIElement *window in [AMWindowUtils windowsOfApplication:request.session.currentApplication]) {
    NSDictionary *info = [AMWindowUtils infoForWindow:window];
    if (nil != info) {
      [result addObject:[self info:info withWindowId:[cache storeElement:window]]];
    }
  }
  return FBResponseWithObject(result.copy);
}

+ (id<FBResponsePayload>)handleAdjustWindow:(FBRouteRequest *)request
{
  FBElementCache *cache = request.session.elementCache;
  XCUIApplication *application = request.session.currentApplication;
  id rawWindowId = request.arguments[@"windowId"];
  if (nil != rawWindowId && ![rawWindowId isKindOfClass:NSNull.class] && ![rawWindowId isKindOfClass:NSString.class]) {
    return FBResponseWithStatus([FBCommandStatus invalidArgumentErrorWithMessage:
                                 [NSString stringWithFormat:@"'windowId' must be a string, got '%@'", rawWindowId]
                                                                        traceback:nil]);
  }
  NSString *windowId = [rawWindowId isKindOfClass:NSString.class] ? rawWindowId : nil;
  XCUIElement *window = nil != windowId
    ? [cache elementForUUID:windowId]
    : [AMWindowUtils mainWindowOfApplication:application];
  NSError *error = nil;
  NSDictionary *info = nil;
  if (nil != window) {
    info = [AMWindowUtils adjustWindow:window inApplication:application withArguments:request.arguments error:&error];
  } else if (nil == windowId) {
    // There are no visible windows, so a minimized one could be restored
    info = [AMWindowUtils adjustMinimizedWindowOfApplication:application withArguments:request.arguments error:&error];
  }
  NSString *resultWindowId = nil != info && nil != window ? (windowId ?: [cache storeElement:window]) : nil;
  if (nil == info) {
    NSString *message = error.localizedDescription;
    switch (error.code) {
      case AMWindowErrorInvalidArgument:
        return FBResponseWithStatus([FBCommandStatus invalidArgumentErrorWithMessage:message traceback:nil]);
      case AMWindowErrorNotFound:
        return FBResponseWithStatus([FBCommandStatus noSuchWindowErrorWithMessage:message traceback:nil]);
      default:
        return FBResponseWithStatus([FBCommandStatus unknownErrorWithMessage:message traceback:nil]);
    }
  }
  return FBResponseWithObject([self info:info withWindowId:resultWindowId]);
}

#pragma mark - Helpers

+ (NSDictionary<NSString *, id> *)info:(NSDictionary<NSString *, id> *)info withWindowId:(nullable NSString *)windowId
{
  NSMutableDictionary *result = [info mutableCopy];
  result[@"windowId"] = windowId ?: NSNull.null;
  return result.copy;
}

+ (id<FBResponsePayload>)performClickWithButtonId:(NSString *)buttonId
                                          request:(FBRouteRequest *)request
                                     errorMessage:(NSString *)errorMessage
{
  XCUIApplication *application = request.session.currentApplication;
  XCUIElement *dstButton = [application fb_descendantsMatchingIdentifier:buttonId
                                             shouldReturnAfterFirstMatch:YES].firstObject;
  if (nil == dstButton || !dstButton.hittable) {
    return FBResponseWithUnknownErrorFormat(@"%@", errorMessage);
  }
  [dstButton click];
  return FBResponseWithOK();
}

@end
