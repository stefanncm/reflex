// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
//
// Shared between the SpringBoard tweak and the Reflex app.
// Everything lives in /var/mobile/Library/Reflex (a real path, the same for rootless and RootHide):
//   settings.plist          written by the app, read by SpringBoard
//   state.plist             written by SpringBoard (console position, selection)
//   Records/<id>/record.json + shot_<n>.jpg (screen at the start of stroke n, for image matching)
#pragma once
#import <Foundation/Foundation.h>

#define RF_DIR        @"/var/mobile/Library/Reflex"
#define RF_RECORDS    RF_DIR @"/Records"
#define RF_SETTINGS   RF_DIR @"/settings.plist"
#define RF_STATE      RF_DIR @"/state.plist"
#define RF_NOTIFY_RECORDS  "com.stefanncm.reflex/records.changed"
#define RF_NOTIFY_SETTINGS "com.stefanncm.reflex/settings.changed"
#define RF_HOME_ID    @"com.apple.springboard"
#define RF_APP_ID     @"com.stefanncm.reflex"

// Console visibility
enum { RFConsoleAlways = 0, RFConsoleWithRecords = 1, RFConsoleHidden = 2 };
// Recording modes
enum { RFRecordSimple = 0, RFRecordTillGap = 1 };
// Pages (like FRep: Main, Sub, Back)
enum { RFPageMain = 0, RFPageSub = 1, RFPageBack = 2 };
// Image condition: what to do when the image isn't found
enum { RFFailStop = 0, RFFailSkip = 1, RFFailContinue = 2 };

static inline NSDictionary *RFDefaultSettings(void) {
    return @{
        @"enabled": @YES,
        @"consoleVisible": @YES,     // Control Center toggle / Show Console switch
        @"consoleMode": @(RFConsoleAlways),
        @"consoleScale": @1.0,
        @"consoleAlpha": @0.75,
        @"recordMode": @(RFRecordSimple),
        @"gapSeconds": @3.0,
        @"editAfterRecording": @NO,
        @"captureImages": @YES,
        @"stopOnTouch": @YES,
        @"stopOnButton": @YES,
        @"startDelay": @0.0,
        @"restricted": @[],
    };
}

static inline NSDictionary *RFLoadSettings(void) {
    NSMutableDictionary *d = [RFDefaultSettings() mutableCopy];
    NSDictionary *f = [NSDictionary dictionaryWithContentsOfFile:RF_SETTINGS];
    if ([f isKindOfClass:NSDictionary.class]) [d addEntriesFromDictionary:f];
    return d;
}

static inline NSString *RFPageName(NSInteger p) { return p == RFPageSub ? @"Sub" : p == RFPageBack ? @"Back" : @"Main"; }

/* record.json
{
  "version": 1,
  "id": "UUID", "label": "Rec 1",
  "app": "bundle id" ("com.apple.springboard" = Home Screen), "appName": "Safari",
  "scope": 0 (this app) | 1 (all apps),
  "page": 0|1|2, "repeat": 1 (0 = until stopped), "interval": 0.0 (s between repeats),
  "speed": 1.0, "created": 1766000000,
  "screen": [w, h] (points, portrait),
  "strokes": [
    { "start": 0.52,                       // s from the start of the record
      "points": [[0, x, y], [0.016, x, y], ...],   // [s from stroke start, x, y], x/y 0..1 of the portrait screen
      "shot": "shot_0.jpg",                // optional: the screen when the stroke started
      "cond": { "on": true, "rect": [x, y, w, h] (0..1), "search": false, "threshold": 0.9,
                "timeout": 5, "tapFound": true, "fail": 0 } }
  ]
}
*/
