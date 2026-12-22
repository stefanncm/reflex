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
@end
