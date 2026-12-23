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
#define RF_SCREENS    RF_DIR @"/Screens"     // console screenshots, one folder per app (not scripts)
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
        @"consoleShowRecord": @YES,  // the console's Record and Screenshot buttons
        @"consoleShowShot": @YES,
        @"jumpLines": @YES,          // the script editor's lines on the left
        @"theme": @0,                // 0 system, 1 dark, 2 light (app and console)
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

// Image condition / If: what to do
enum { RFFailGoto = 3, RFFailFinish = 4 };

/* record.json (version 2: a list of steps, run one after the other)
{
  "version": 2,
  "id": "UUID", "label": "Rec 1",
  "app": "bundle id" ("com.apple.springboard" = Home Screen), "appName": "Safari",
  "scope": 0 (this app) | 1 (all apps), "page": 0|1|2,
  "repeat": 1 (0 = until stopped), "interval": 0.0 (s between repeats), "speed": 1.0, "created": 1766000000,
  "screen": [w, h] (points, portrait),
  "steps": [
    every step: "type", "name" (optional), "delay" (s after the previous step started), "shot" (optional screen picture)
    { "type": "touch", "points": [[0, x, y], [0.016, x, y], ...],   // [s from the touch's start, x, y], 0..1 of the portrait screen
      "cond": { "on": true, "rect": [x, y, w, h], "search": false, "threshold": 0.9, "timeout": 5,
                "tapFound": true, "fail": 0 stop | 1 skip | 2 continue | 3 go to, "failLabel": "name" } },
    { "type": "if", "rect": [x, y, w, h], "search": true, "threshold": 0.9, "timeout": 3,
      "found":   { "do": "next" | "tap" | "goto" | "stop", "label": "name" },
      "missing": { "do": "next" | "goto" | "stop", "label": "name" },
      "max": 0 (how often it may jump; 0 = no limit) },
    { "type": "label", "name": "loop" },
    { "type": "goto", "label": "loop", "max": 0 },
    { "type": "wait", "seconds": 2 },
    { "type": "screen" },         // a screenshot taken with the console's camera, to be turned into a step
    { "type": "stop" },           // aborts the replay
    { "type": "finish" },         // ends this run (the record's Repeat goes on)
    { "type": "loop", "count": 5 (0 = no limit), "while": "none" | "found" | "missing",
      "rect": [...], "shot": "...", "search": true, "threshold": 0.9 },   // Loop Begin
    { "type": "loopEnd" },        // Loop End: the steps between Begin and End repeat (nested pairs allowed)
    destinations ("found", "missing", go to, touch fail): { "do": "next" | "tap" | "goto" | "stop" | "finish", "target": step id }
    every step has an "id" (destinations point at it, so they survive reordering)
    any step: "off": true skips it
  ]
}
Version 1 records ("strokes" with absolute "start" times) are turned into touch steps when read. */

static inline NSString *RFNewStepID(void) { return [NSUUID.UUID.UUIDString substringToIndex:8]; }

// Steps of a record (converting a version 1 record). Mutable, deep; every step gets an id.
static inline NSMutableArray *RFStepsOf(NSDictionary *record) {
    id steps = record[@"steps"];
    if ([steps isKindOfClass:NSArray.class]) {
        NSData *d = [NSJSONSerialization dataWithJSONObject:steps options:0 error:nil];
        id m = d ? [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil] : nil;
        if (![m isKindOfClass:NSMutableArray.class]) return [NSMutableArray array];
        for (NSMutableDictionary *s in m) if ([s isKindOfClass:NSMutableDictionary.class] && ![s[@"id"] length]) s[@"id"] = RFNewStepID();
        // 1.5.0 loops held the next "span" steps: now a Loop End closes them
        for (NSInteger i = (NSInteger)[m count] - 1; i >= 0; i--) {
            NSMutableDictionary *s = m[i];
            if (![s isKindOfClass:NSMutableDictionary.class] || ![s[@"type"] isEqualToString:@"loop"] || !s[@"span"]) continue;
            NSInteger end = MIN((NSInteger)[m count], i + 1 + [s[@"span"] integerValue]);
            [s removeObjectForKey:@"span"];
            [m insertObject:[@{@"type": @"loopEnd", @"id": RFNewStepID(), @"delay": @0} mutableCopy] atIndex:end];
        }
        return m;
    }
    NSArray *strokes = [record[@"strokes"] sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"start"] ?: @0 compare:b[@"start"] ?: @0];
    }];
    NSMutableArray *out = [NSMutableArray array];
    double prev = 0;
    for (NSDictionary *st in strokes) {
        double start = [st[@"start"] doubleValue];
        NSMutableDictionary *step = [NSMutableDictionary dictionary];
        step[@"id"] = RFNewStepID();
        step[@"type"] = @"touch";
        step[@"delay"] = @(round((start - prev) * 1000) / 1000);
        step[@"points"] = [st[@"points"] mutableCopy] ?: [NSMutableArray array];
        if (st[@"shot"]) step[@"shot"] = st[@"shot"];
        if ([st[@"cond"] isKindOfClass:NSDictionary.class]) step[@"cond"] = [st[@"cond"] mutableCopy];
        [out addObject:step];
        prev = start;
    }
    return out;
}
