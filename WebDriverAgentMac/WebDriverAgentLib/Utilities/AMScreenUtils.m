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

#import "AMScreenUtils.h"

@implementation AMScreenProperties

- (CGRect)bounds
{
  return CGDisplayBounds((CGDirectDisplayID)self.identifier);
}

- (double)scale
{
  CGDisplayModeRef mode = CGDisplayCopyDisplayMode((CGDirectDisplayID)self.identifier);
  if (NULL == mode) {
    return 1;
  }
  size_t width = CGDisplayModeGetWidth(mode);
  double result = width > 0 ? (double)CGDisplayModeGetPixelWidth(mode) / width : 1;
  CGDisplayModeRelease(mode);
  return result;
}

- (CGRect)visibleBounds
{
  CGRect bounds = self.bounds;
  for (NSScreen *screen in NSScreen.screens) {
    if ([screen.deviceDescription[@"NSScreenNumber"] longLongValue] != self.identifier) {
      continue;
    }
    // NSScreen uses the bottom-left origin of the primary screen, which is the first one
    CGFloat primaryHeight = NSScreen.screens.firstObject.frame.size.height;
    CGRect visible = screen.visibleFrame;
    return CGRectMake(visible.origin.x,
                      primaryHeight - CGRectGetMaxY(visible),
                      visible.size.width,
                      visible.size.height);
  }
  return bounds;
}

- (instancetype)initWithIdentifier:(long long)identifier
                            isMain:(BOOL)isMain
{
  if ((self = [super init])) {
    _identifier = identifier;
    _isMain = isMain;
  }
  return self;
}

@end

NSArray<AMScreenProperties *> *AMListScreens(void) {
  NSMutableArray<AMScreenProperties *> *result = [NSMutableArray new];
  for (XCUIScreen *screen in XCUIScreen.screens) {
    AMScreenProperties *info = [[AMScreenProperties alloc] initWithIdentifier:AMFetchScreenId(screen)
                                                                       isMain:AMIsMainScreen(screen)];
    [result addObject:info];
  }
  return result.copy;
}

long long AMFetchScreenId(XCUIScreen *screen) {
  return [[screen valueForKey:@"_displayID"] longLongValue];
}

BOOL AMIsMainScreen(XCUIScreen *screen) {
  return [[screen valueForKey:@"_isMainScreen"] boolValue];
}
