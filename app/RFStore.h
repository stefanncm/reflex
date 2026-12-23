// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
#import <UIKit/UIKit.h>
#import "../tweak/RFShared.h"

#define RF_APP_VERSION @"dev"

@interface RFStore : NSObject
// records (mutable, as stored in record.json)
+ (NSArray<NSMutableDictionary *> *)allRecords;
+ (NSMutableDictionary *)recordWithID:(NSString *)rid;
+ (void)saveRecord:(NSDictionary *)record;
+ (void)deleteRecord:(NSString *)rid;
+ (NSString *)duplicateRecord:(NSString *)rid;
+ (NSString *)dirFor:(NSString *)rid;
// settings
+ (NSMutableDictionary *)settings;
+ (void)saveSettings:(NSDictionary *)settings;
// apps
+ (NSArray<NSDictionary *> *)installedApps;   // {id, name}, sorted by name
+ (NSString *)nameFor:(NSString *)bundleID;
+ (UIImage *)iconFor:(NSString *)bundleID;
// files
+ (NSURL *)exportRecord:(NSString *)rid error:(NSString **)error;
+ (NSString *)importFile:(NSURL *)url error:(NSString **)error;   // returns the new record id
// helpers
+ (double)durationOf:(NSDictionary *)stroke;
+ (NSString *)kindOf:(NSDictionary *)step;      // Tap, Long Press, Swipe, Image Check, Label, Go To, Wait, Screenshot
+ (double)lengthOf:(NSDictionary *)record;      // seconds
+ (NSArray<NSString *> *)shotsIn:(NSString *)rid;  // screen pictures saved in a record
+ (UIImage *)thumbFor:(NSString *)rid shot:(NSString *)shot;
// screenshots of every record of an app: {rid, file, title}, this record's first
+ (NSArray<NSDictionary *> *)shotsForApp:(NSString *)app current:(NSString *)rid;
// copies a screenshot from another record into this one (returns its name here)
+ (NSString *)importShot:(NSString *)file from:(NSString *)fromRid into:(NSString *)rid;
// the part of a step's screenshot in its box (or around its touch), for the step list
+ (UIImage *)cropFor:(NSString *)rid step:(NSDictionary *)step size:(CGFloat)size;
// pieces: each image check keeps its own cut-out (its box plus a margin, "piece_<id>.png") and an
// optional eraser mask ("mask_<id>.png", transparent = ignored), so screenshots can be deleted.
+ (NSMutableDictionary *)condOf:(NSDictionary *)step;          // the dict that holds the box (and piece), or nil
+ (BOOL)ensurePiecesIn:(NSMutableDictionary *)record;           // makes / updates pieces; YES if the record changed
+ (UIImage *)pieceImageFor:(NSString *)rid cond:(NSDictionary *)cond;
+ (UIImage *)maskImageFor:(NSString *)rid cond:(NSDictionary *)cond;
+ (void)setMask:(UIImage *)mask forCond:(NSMutableDictionary *)cond step:(NSDictionary *)step record:(NSString *)rid;   // nil clears it
// the step's screenshot, or (when it was deleted) a dark screen with the step's piece in its place
+ (UIImage *)screenImageFor:(NSString *)rid step:(NSDictionary *)step;
+ (BOOL)shotExists:(NSString *)shot in:(NSString *)rid;
// screenshots page
+ (NSArray<NSDictionary *> *)usesOf:(NSString *)shot in:(NSDictionary *)record;   // steps (not screenshot placeholders) that use it
+ (void)deleteShots:(NSArray<NSString *> *)shots fromRecord:(NSMutableDictionary *)record;
+ (unsigned long long)sizeOfShots:(NSArray<NSString *> *)shots in:(NSString *)rid;
// the console's screenshot library: one folder per app. Its "record id" is @"@lib/<bundle id>"
// (dirFor:, shotsIn:, thumbFor:, importShot: all accept it)
+ (NSString *)libraryIDFor:(NSString *)app;
+ (NSArray<NSDictionary *> *)libraryApps;   // {app, name, rid, count}, apps with screenshots
@end
