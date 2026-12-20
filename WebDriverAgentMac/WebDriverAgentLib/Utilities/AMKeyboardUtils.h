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

/**
 Transforms key name to its string representation, which could be used with XCTest

 @param name one of available keyboard key names defined in https://developer.apple.com/documentation/xctest/xcuikeyboardkey?language=objc,
 or its case-insensitive short alias, for example 'escape' or 'backspace'
 @return Either the key value or nil if no matches have been found
 */
NSString *_Nullable AMKeyValueForName(NSString *name);

/**
 Validates a key, which is going to be typed

 @param name a single character or a key name accepted by AMKeyValueForName
 @return The error message for an unknown key name or nil if the key is valid
 */
NSString *_Nullable AMUnknownKeyNameMessage(NSString *name);

NS_ASSUME_NONNULL_END
