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

/*!Controls elements binding strategy. By default elements are bind by accessibility identifier */
extern NSString* const AM_BOUND_ELEMENTS_BY_INDEX_SETTING;

/*!Whether to use the default XCTest UI interruptions hanfling (YES by default).
 See https://developer.apple.com/videos/play/wwdc2020/10220/ for more details  */
extern NSString* const AM_USE_DEFAULT_UI_INTERRUPTIONS_HANDLING_SETTING;

/*! Whether to use custom snapshotting mechanism to fetch full element's text payload instead of the first 512 chars  */
extern NSString* const AM_FETCH_FULL_TEXT;

/*! Whether to expose a WKWebView web element's DOM id as its accessibility id */
extern NSString* const AM_USE_DOM_ID_AS_ACCESSIBILITY_ID;

/*! What a find does if it matches more elements than the elements cache holds: `truncate` (default) or `throw` */
extern NSString* const AM_ELEMENTS_CACHE_OVERFLOW_POLICY;
extern NSString* const AM_ELEMENTS_CACHE_OVERFLOW_POLICY_TRUNCATE;
extern NSString* const AM_ELEMENTS_CACHE_OVERFLOW_POLICY_THROW;

NS_ASSUME_NONNULL_END
