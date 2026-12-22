// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
#import "RFStore.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import "zip/RWZip.h"

@implementation RFStore

+ (NSString *)dirFor:(NSString *)rid { return [RF_RECORDS stringByAppendingPathComponent:rid]; }

+ (NSMutableDictionary *)readRecordAt:(NSString *)dir {
    NSData *d = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"record.json"]];
    id r = d ? [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil] : nil;
    return [r isKindOfClass:NSMutableDictionary.class] ? r : nil;
}

+ (NSArray<NSMutableDictionary *> *)allRecords {
    NSMutableArray *out = [NSMutableArray array];
    [NSFileManager.defaultManager createDirectoryAtPath:RF_RECORDS withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSString *rid in [NSFileManager.defaultManager contentsOfDirectoryAtPath:RF_RECORDS error:nil]) {
        NSMutableDictionary *r = [self readRecordAt:[self dirFor:rid]];
        if (!r) continue;
        r[@"id"] = rid;
        [out addObject:r];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"created"] ?: @0 compare:b[@"created"] ?: @0];
    }];
    return out;
}

+ (NSMutableDictionary *)recordWithID:(NSString *)rid {
    NSMutableDictionary *r = [self readRecordAt:[self dirFor:rid]];
    if (r) r[@"id"] = rid;
    return r;
}

+ (void)saveRecord:(NSDictionary *)record {
    NSString *rid = record[@"id"];
    if (!rid.length) return;
    NSString *dir = [self dirFor:rid];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *r = [record mutableCopy];
    if (!r[@"steps"]) r[@"steps"] = RFStepsOf(record);
    [r removeObjectForKey:@"strokes"];
    r[@"version"] = @2;
    NSData *json = [NSJSONSerialization dataWithJSONObject:r options:0 error:nil];
    [json writeToFile:[dir stringByAppendingPathComponent:@"record.json"] atomically:YES];
    notify_post(RF_NOTIFY_RECORDS);
}

+ (void)deleteRecord:(NSString *)rid {
    if (!rid.length) return;
    [NSFileManager.defaultManager removeItemAtPath:[self dirFor:rid] error:nil];
    notify_post(RF_NOTIFY_RECORDS);
}

+ (NSString *)duplicateRecord:(NSString *)rid {
    NSString *nid = NSUUID.UUID.UUIDString;
    if (![NSFileManager.defaultManager copyItemAtPath:[self dirFor:rid] toPath:[self dirFor:nid] error:nil]) return nil;
    NSMutableDictionary *r = [self recordWithID:nid];
    r[@"id"] = nid;
    r[@"label"] = [NSString stringWithFormat:@"%@ copy", r[@"label"] ?: @"Rec"];
    r[@"created"] = @((long long)NSDate.date.timeIntervalSince1970);
    [self saveRecord:r];
    return nid;
}

+ (NSMutableDictionary *)settings { return [RFLoadSettings() mutableCopy]; }
+ (void)saveSettings:(NSDictionary *)settings {
    [NSFileManager.defaultManager createDirectoryAtPath:RF_DIR withIntermediateDirectories:YES attributes:nil error:nil];
    [settings writeToFile:RF_SETTINGS atomically:YES];
    notify_post(RF_NOTIFY_SETTINGS);
}

#pragma mark - Apps

+ (NSArray<NSDictionary *> *)installedApps {
    static NSArray *cache;
    if (cache) return cache;
    NSMutableArray *out = [NSMutableArray array];
    Class wsC = objc_getClass("LSApplicationWorkspace");
    id ws = wsC ? ((id (*)(id, SEL))objc_msgSend)(wsC, NSSelectorFromString(@"defaultWorkspace")) : nil;
    NSArray *apps = ws ? ((id (*)(id, SEL))objc_msgSend)(ws, NSSelectorFromString(@"allInstalledApplications")) : nil;
    for (id p in apps) {
        NSString *bid = [p respondsToSelector:NSSelectorFromString(@"applicationIdentifier")] ? ((id (*)(id, SEL))objc_msgSend)(p, NSSelectorFromString(@"applicationIdentifier")) : nil;
        NSString *name = [p respondsToSelector:NSSelectorFromString(@"localizedName")] ? ((id (*)(id, SEL))objc_msgSend)(p, NSSelectorFromString(@"localizedName")) : nil;
        NSArray *tags = [p respondsToSelector:NSSelectorFromString(@"appTags")] ? ((id (*)(id, SEL))objc_msgSend)(p, NSSelectorFromString(@"appTags")) : nil;
        if (!bid.length || [tags containsObject:@"hidden"]) continue;
        [out addObject:@{@"id": bid, @"name": name.length ? name : bid}];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
    [out insertObject:@{@"id": RF_HOME_ID, @"name": @"Home Screen"} atIndex:0];
    cache = out;
    return out;
}

+ (NSString *)nameFor:(NSString *)bundleID {
    if ([bundleID isEqualToString:RF_HOME_ID]) return @"Home Screen";
    for (NSDictionary *a in [self installedApps]) if ([a[@"id"] isEqualToString:bundleID]) return a[@"name"];
    return bundleID ?: @"?";
}

+ (UIImage *)iconFor:(NSString *)bundleID {
    static NSCache *cache;
    if (!cache) cache = [NSCache new];
    if (!bundleID) return nil;
    UIImage *i = [cache objectForKey:bundleID];
    if (i) return i;
    if ([bundleID isEqualToString:RF_HOME_ID]) i = [UIImage systemImageNamed:@"square.grid.3x3.fill"];
    else {
        SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
        if ([UIImage respondsToSelector:sel])
            i = ((UIImage *(*)(id, SEL, NSString *, int, CGFloat))objc_msgSend)(UIImage.class, sel, bundleID, 0, UIScreen.mainScreen.scale);
    }
    if (i) [cache setObject:i forKey:bundleID];
    return i;
}

#pragma mark - Files

+ (NSURL *)exportRecord:(NSString *)rid error:(NSString **)error {
    NSDictionary *r = [self recordWithID:rid];
    if (!r) { if (error) *error = @"Record not found."; return nil; }
    NSString *safe = [[r[@"label"] ?: @"Record" componentsSeparatedByCharactersInSet:[NSCharacterSet.alphanumericCharacterSet invertedSet]] componentsJoinedByString:@" "];
    safe = [safe stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    if (!safe.length) safe = @"Record";
    NSString *out = [NSTemporaryDirectory() stringByAppendingPathComponent:[safe stringByAppendingPathExtension:@"reflex"]];
    [NSFileManager.defaultManager removeItemAtPath:out error:nil];
    char err[256] = {0};
    if (rw_zip_dir([self dirFor:rid].fileSystemRepresentation, out.fileSystemRepresentation, err, sizeof err) != 0) {
        if (error) *error = [NSString stringWithFormat:@"Export failed: %s", err];
        return nil;
    }
    return [NSURL fileURLWithPath:out];
}

+ (NSString *)importFile:(NSURL *)url error:(NSString **)error {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSString *tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    char err[256] = {0};
    int rc = rw_unzip(url.path.fileSystemRepresentation, tmp.fileSystemRepresentation, err, sizeof err);
    if (scoped) [url stopAccessingSecurityScopedResource];
    if (rc != 0) { if (error) *error = [NSString stringWithFormat:@"Not a Reflex record (%s).", err]; return nil; }
    NSMutableDictionary *r = [self readRecordAt:tmp];
    if (!r || !([r[@"strokes"] isKindOfClass:NSArray.class] || [r[@"steps"] isKindOfClass:NSArray.class])) {
        [NSFileManager.defaultManager removeItemAtPath:tmp error:nil];
        if (error) *error = @"This file has no Reflex record in it.";
        return nil;
    }
    NSString *nid = NSUUID.UUID.UUIDString;
    [NSFileManager.defaultManager createDirectoryAtPath:RF_RECORDS withIntermediateDirectories:YES attributes:nil error:nil];
    if (![NSFileManager.defaultManager moveItemAtPath:tmp toPath:[self dirFor:nid] error:nil]) {
        if (error) *error = @"Couldn't save the record.";
        return nil;
    }
    r[@"id"] = nid;
    r[@"created"] = @((long long)NSDate.date.timeIntervalSince1970);
    [self saveRecord:r];
    return nid;
}

#pragma mark - Helpers

+ (double)durationOf:(NSDictionary *)stroke { return [[stroke[@"points"] lastObject][0] doubleValue]; }

+ (NSString *)kindOf:(NSDictionary *)step {
    NSString *type = step[@"type"] ?: @"touch";
    if ([type isEqualToString:@"if"]) return @"Image Check";
    if ([type isEqualToString:@"label"]) return @"Label";
    if ([type isEqualToString:@"goto"]) return @"Go To";
    if ([type isEqualToString:@"wait"]) return @"Wait";
    if ([type isEqualToString:@"screen"]) return @"Screenshot";
    if ([type isEqualToString:@"stop"]) return @"Stop";
    NSArray *pts = step[@"points"];
    if (!pts.count) return @"Touch";
    double x0 = [pts[0][1] doubleValue], y0 = [pts[0][2] doubleValue], dist = 0;
    for (NSArray *p in pts) dist = MAX(dist, hypot([p[1] doubleValue] - x0, ([p[2] doubleValue] - y0) * 2.1));
    double dur = [self durationOf:step];
    if (dist < 0.025) return dur >= 0.45 ? @"Long Press" : @"Tap";
    return @"Swipe";
}

+ (double)lengthOf:(NSDictionary *)record {
    double t = 0, end = 0;
    for (NSDictionary *s in RFStepsOf(record)) {
        t += [s[@"delay"] doubleValue];
        if ([s[@"type"] isEqualToString:@"wait"]) t += [s[@"seconds"] doubleValue];
        end = MAX(end, t + [self durationOf:s]);
    }
    return end;
}

+ (NSArray<NSString *> *)shotsIn:(NSString *)rid {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *f in [NSFileManager.defaultManager contentsOfDirectoryAtPath:[self dirFor:rid] error:nil])
        if ([f.pathExtension.lowercaseString isEqualToString:@"jpg"]) [out addObject:f];
    [out sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return [a compare:b options:NSNumericSearch]; }];
    return out;
}

+ (UIImage *)thumbFor:(NSString *)rid shot:(NSString *)shot {
    static NSCache *cache;
    if (!cache) cache = [NSCache new];
    if (!shot) return nil;
    NSString *path = [[self dirFor:rid] stringByAppendingPathComponent:shot];
    UIImage *t = [cache objectForKey:path];
    if (t) return t;
    UIImage *full = [UIImage imageWithContentsOfFile:path];
    if (full) {
        CGSize sz = CGSizeMake(80, round(80 * full.size.height / MAX(1, full.size.width)));
        t = [[[UIGraphicsImageRenderer alloc] initWithSize:sz] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [full drawInRect:CGRectMake(0, 0, sz.width, sz.height)];
        }];
    }
    if (t) [cache setObject:t forKey:path];
    return t;
}
@end
