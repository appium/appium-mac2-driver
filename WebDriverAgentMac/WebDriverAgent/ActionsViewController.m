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

#import <Cocoa/Cocoa.h>

// Record only events AppKit delivers to this view. Menu shortcuts can consume
// keyDown:, and AppKit can suppress keyUp: while Command is held. A missing
// event in such a chord does not establish that synthesis failed.
@interface AMActionsPad : NSView
@property (nonatomic, strong) NSMutableArray<NSDictionary *> *events;
@end

@implementation AMActionsPad

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }

- (void)reset
{
  self.events = [NSMutableArray array];
  [self.window makeFirstResponder:self];
  self.needsDisplay = YES;
}

- (NSString *)accessibilityValue
{
  NSData *data = [NSJSONSerialization dataWithJSONObject:self.events ?: @[] options:0 error:nil];
  return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

- (void)record:(NSEvent *)event type:(NSString *)type
{
  NSMutableDictionary *entry = [@{
    @"type": type,
    @"timeMs": @(event.timestamp * 1000),
    @"modifiers": @(event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask),
  } mutableCopy];
  if (event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp || event.type == NSEventTypeFlagsChanged) {
    entry[@"keyCode"] = @(event.keyCode);
  } else {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    entry[@"x"] = @(point.x);
    entry[@"y"] = @(point.y);
    if (event.type == NSEventTypeScrollWheel) {
      entry[@"deltaX"] = @(event.scrollingDeltaX);
      entry[@"deltaY"] = @(event.scrollingDeltaY);
    } else {
      entry[@"button"] = @(event.buttonNumber);
      entry[@"clickCount"] = @(event.clickCount);
    }
  }
  if (self.events.count >= 256) {
    [self.events removeObjectAtIndex:0];
  }
  [self.events addObject:entry];
  self.needsDisplay = YES;
}

- (void)mouseDown:(NSEvent *)event
{
  [self.window makeFirstResponder:self];
  [self record:event type:@"down"];
}

- (void)mouseUp:(NSEvent *)event { [self record:event type:@"up"]; }
- (void)mouseDragged:(NSEvent *)event { [self record:event type:@"drag"]; }
- (void)rightMouseDown:(NSEvent *)event { [self record:event type:@"down"]; }
- (void)rightMouseUp:(NSEvent *)event { [self record:event type:@"up"]; }
- (void)rightMouseDragged:(NSEvent *)event { [self record:event type:@"drag"]; }
- (void)otherMouseDown:(NSEvent *)event { [self record:event type:@"down"]; }
- (void)otherMouseUp:(NSEvent *)event { [self record:event type:@"up"]; }
- (void)otherMouseDragged:(NSEvent *)event { [self record:event type:@"drag"]; }
- (void)scrollWheel:(NSEvent *)event { [self record:event type:@"scroll"]; }
- (void)keyDown:(NSEvent *)event { [self record:event type:@"keyDown"]; }
- (void)keyUp:(NSEvent *)event { [self record:event type:@"keyUp"]; }
- (void)flagsChanged:(NSEvent *)event { [self record:event type:@"flagsChanged"]; }

- (void)drawRect:(NSRect)dirtyRect
{
  [NSColor.textBackgroundColor setFill];
  NSRectFill(self.bounds);
  NSDictionary *style = @{NSFontAttributeName: [NSFont monospacedSystemFontOfSize:12 weight:NSFontWeightRegular],
                          NSForegroundColorAttributeName: NSColor.labelColor};
  if (self.events.count == 0) {
    [@"Click, drag, scroll or press a key here" drawAtPoint:NSMakePoint(12, 12) withAttributes:style];
    return;
  }
  CGFloat y = 12;
  NSUInteger start = self.events.count - MIN(self.events.count, 10);
  for (NSUInteger i = start; i < self.events.count; i++) {
    NSDictionary *event = self.events[i];
    NSString *line = [NSString stringWithFormat:@"%10.1f ms   %@   %@",
                      [event[@"timeMs"] doubleValue] - [self.events.firstObject[@"timeMs"] doubleValue],
                      event[@"type"], event[@"keyCode"] ?: NSStringFromPoint(NSMakePoint([event[@"x"] doubleValue],
                                                                                         [event[@"y"] doubleValue]))];
    [line drawAtPoint:NSMakePoint(12, y) withAttributes:style];
    y += 20;
  }
}

@end

@interface ActionsViewController : NSViewController
@property (nonatomic, strong) AMActionsPad *pad;
@end

@implementation ActionsViewController

- (void)loadView
{
  self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 450, 300)];
  self.pad = [[AMActionsPad alloc] initWithFrame:NSMakeRect(12, 48, 426, 240)];
  self.pad.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
  [self.pad setAccessibilityElement:YES];
  [self.pad setAccessibilityRole:NSAccessibilityGroupRole];
  [self.pad setAccessibilityIdentifier:@"actionsPad"];
  [self.pad setAccessibilityLabel:@"Actions pad"];
  [self.view addSubview:self.pad];
  NSButton *reset = [NSButton buttonWithTitle:@"Reset events" target:self.pad action:@selector(reset)];
  [reset sizeToFit];
  [reset setFrameOrigin:NSMakePoint(12, 10)];
  [self.view addSubview:reset];

  // Keep IME composition out of literal Shift-key checks without changing
  // the unrestricted fields on the Edits tab or the system input settings.
  NSTextField *field = [NSTextField textFieldWithString:@""];
  field.placeholderString = @"Roman keyboard input";
  [field setAccessibilityIdentifier:@"romanKeyInput"];
  [(NSTextFieldCell *)field.cell setAllowedInputSourceLocales:@[NSAllRomanInputSourcesLocaleIdentifier]];
  CGFloat x = NSMaxX(reset.frame) + 12;
  field.frame = NSMakeRect(x, NSMidY(reset.frame) - 11, NSMaxX(self.pad.frame) - x, 22);
  field.autoresizingMask = NSViewWidthSizable;
  [self.view addSubview:field];
}

- (void)viewDidAppear
{
  [super viewDidAppear];
  [self.pad reset];
}

@end
