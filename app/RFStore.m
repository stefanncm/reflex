// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
#import "RFStore.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import "zip/RWZip.h"

@implementation RFStore

+ (NSString *)dirFor:(NSString *)rid {
    if ([rid hasPrefix:@"@lib/"]) return [RF_SCREENS stringByAppendingPathComponent:[rid substringFromIndex:5]];
    return [RF_RECORDS stringByAppendingPathComponent:rid];
}
+ (NSString *)libraryIDFor:(NSString *)app { return [@"@lib/" stringByAppendingString:app ?: @"unknown"]; }
+ (NSArray<NSDictionary *> *)libraryApps {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *app in [NSFileManager.defaultManager contentsOfDirectoryAtPath:RF_SCREENS error:nil]) {
        NSString *rid = [self libraryIDFor:app];
        NSUInteger n = [self shotsIn:rid].count;
        if (!n) continue;
        NSString *name = [NSDictionary dictionaryWithContentsOfFile:[[self dirFor:rid] stringByAppendingPathComponent:@"app.plist"]][@"name"];
        [out addObject:@{@"app": app, @"rid": rid, @"count": @(n), @"name": name.length ? name : [self nameFor:app]}];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]]; }];
    return out;
}
// old "Screens …" scripts (made by the console's camera before 1.9.0): their pictures move to the app's library
+ (BOOL)moveScreensRecord:(NSMutableDictionary *)r {
    if (![r[@"label"] hasPrefix:@"Screens "]) return NO;
    NSArray *steps = RFStepsOf(r);
    for (NSDictionary *s in steps) if (![s[@"type"] isEqualToString:@"screen"]) return NO;
    NSString *from = [self dirFor:r[@"id"]], *to = [self dirFor:[self libraryIDFor:r[@"app"]]];
    [NSFileManager.defaultManager createDirectoryAtPath:to withIntermediateDirectories:YES attributes:nil error:nil];
    for (NSDictionary *s in steps) {
        NSString *f = s[@"shot"];
        if (!f.length) continue;
        NSString *name = [NSString stringWithFormat:@"%@_%@", [r[@"id"] substringToIndex:MIN(6, [r[@"id"] length])], f];
        [NSFileManager.defaultManager moveItemAtPath:[from stringByAppendingPathComponent:f] toPath:[to stringByAppendingPathComponent:name] error:nil];
    }
    if ([r[@"appName"] length]) [@{@"name": r[@"appName"]} writeToFile:[to stringByAppendingPathComponent:@"app.plist"] atomically:YES];
    [NSFileManager.defaultManager removeItemAtPath:from error:nil];
    return YES;
}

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
        if ([self moveScreensRecord:r]) continue;
        [self migrate:r];
        [out addObject:r];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"created"] ?: @0 compare:b[@"created"] ?: @0];
    }];
    return out;
}

+ (NSMutableDictionary *)recordWithID:(NSString *)rid {
    NSMutableDictionary *r = [self readRecordAt:[self dirFor:rid]];
    if (r) { r[@"id"] = rid; [self migrate:r]; }
    return r;
}

// once per record: give every image check its own piece, so its screenshot can go
+ (void)migrate:(NSMutableDictionary *)r {
    if ([r[@"pieces"] integerValue] >= 1) return;
    if (!r[@"steps"]) r[@"steps"] = RFStepsOf(r);
    [self ensurePiecesIn:r];
    r[@"pieces"] = @1;
    [self saveRecord:r];
}

+ (void)saveRecord:(NSDictionary *)record {
    NSString *rid = record[@"id"];
    if (!rid.length) return;
    NSString *dir = [self dirFor:rid];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableDictionary *r = [record mutableCopy];
    if (!r[@"steps"]) r[@"steps"] = RFStepsOf(record);
    [self ensurePiecesIn:r];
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
    if ([type isEqualToString:@"stop"]) return @"Abort";
    if ([type isEqualToString:@"finish"]) return @"Finish";
    if ([type isEqualToString:@"loop"]) {
        NSInteger c = [step[@"count"] integerValue];
        NSString *w = step[@"while"] ?: @"none";
        if ([w isEqualToString:@"found"]) return @"Loop Begin (while shown)";
        if ([w isEqualToString:@"missing"]) return @"Loop Begin (until shown)";
        return c > 0 ? [NSString stringWithFormat:@"Loop Begin ×%ld", (long)c] : @"Loop Begin ×∞";
    }
    if ([type isEqualToString:@"loopEnd"]) return @"Loop End";
    NSArray *pts = step[@"points"];
    if (!pts.count) return @"Touch";
    if ([step[@"swipe"] boolValue] && pts.count >= 2) return @"Swipe";   // made as a swipe: keep it one, even a short one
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
+ (NSArray<NSDictionary *> *)shotsForApp:(NSString *)app current:(NSString *)rid {
    NSMutableArray *mine = [NSMutableArray array], *others = [NSMutableArray array], *lib = [NSMutableArray array];
    NSString *lrid = [self libraryIDFor:app];
    NSArray *libShots = [self shotsIn:lrid];
    for (NSString *f in [libShots reverseObjectEnumerator])   // newest first
        [lib addObject:@{@"rid": lrid, @"file": f, @"title": [NSString stringWithFormat:@"Library · Screen %lu", (unsigned long)[libShots indexOfObject:f] + 1]}];
    for (NSDictionary *r in [self allRecords]) {
        if (![r[@"app"] isEqualToString:app] && ![r[@"id"] isEqualToString:rid]) continue;
        NSArray *steps = RFStepsOf(r);
        for (NSString *f in [self shotsIn:r[@"id"]]) {
            NSString *name = f;
            for (NSDictionary *s in steps) if ([s[@"shot"] isEqualToString:f] && [s[@"name"] length]) { name = s[@"name"]; break; }
            NSDictionary *e = @{@"rid": r[@"id"], @"file": f, @"title": [NSString stringWithFormat:@"%@ · %@", r[@"label"] ?: @"Record", name]};
            [[r[@"id"] isEqualToString:rid] ? mine : others addObject:e];
        }
    }
    [mine addObjectsFromArray:lib];
    [mine addObjectsFromArray:others];
    return mine;
}

+ (NSString *)importShot:(NSString *)file from:(NSString *)fromRid into:(NSString *)rid {
    if ([fromRid isEqualToString:rid]) return file;
    NSString *dir = [self dirFor:rid], *name = nil;
    for (int n = 0; !name || [NSFileManager.defaultManager fileExistsAtPath:[dir stringByAppendingPathComponent:name]]; n++)
        name = [NSString stringWithFormat:@"shot_from_%d.jpg", n];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    if (![NSFileManager.defaultManager copyItemAtPath:[[self dirFor:fromRid] stringByAppendingPathComponent:file]
                                               toPath:[dir stringByAppendingPathComponent:name] error:nil]) return nil;
    return name;
}

+ (UIImage *)cropFor:(NSString *)rid step:(NSDictionary *)step size:(CGFloat)size {
    static NSCache *cache;
    if (!cache) cache = [NSCache new];
    NSString *shot = step[@"shot"];
    if (!shot) return nil;
    NSString *type = step[@"type"] ?: @"touch";
    NSArray *r = nil;
    if ([type isEqualToString:@"if"] || [type isEqualToString:@"loop"]) r = step[@"rect"];
    else if ([type isEqualToString:@"touch"]) {
        if ([step[@"cond"][@"on"] boolValue]) r = step[@"cond"][@"rect"];
        else {
            NSArray *p0 = [step[@"points"] firstObject];
            if (p0) { double w = 0.22, h = 0.1; r = @[@([p0[1] doubleValue] - w / 2), @([p0[2] doubleValue] - h / 2), @(w), @(h)]; }
        }
    }
    // the piece (image checks) or thumbnail (plain taps) when there is one: they outlive the screenshot
    NSDictionary *cond = [self condOf:step];
    NSString *pieceFile = nil; NSArray *pr = nil;
    if (cond && r == cond[@"rect"] && [cond[@"piece"] length] && [cond[@"pieceRect"] count] == 4) { pieceFile = cond[@"piece"]; pr = cond[@"pieceRect"]; }
    else if (!cond[@"rect"] || r != cond[@"rect"]) { if ([step[@"thumb"] length] && [step[@"thumbRect"] count] == 4) { pieceFile = step[@"thumb"]; pr = step[@"thumbRect"]; } }
    NSString *dir = [self dirFor:rid];
    if (pieceFile && ![NSFileManager.defaultManager fileExistsAtPath:[dir stringByAppendingPathComponent:pieceFile]]) pieceFile = nil;
    NSString *maskFile = pieceFile && [cond[@"mask"] length] && pieceFile == cond[@"piece"] ? cond[@"mask"] : nil;
    NSDictionary *attrs = [NSFileManager.defaultManager attributesOfItemAtPath:[dir stringByAppendingPathComponent:maskFile ?: pieceFile ?: shot] error:nil];
    NSString *key = [NSString stringWithFormat:@"%@/%@/%@/%@/%.0f/%.0f", rid, pieceFile ?: shot, maskFile ?: @"", [r componentsJoinedByString:@","], size, [attrs.fileModificationDate timeIntervalSince1970]];
    UIImage *t = [cache objectForKey:key];
    if (t) return t;
    UIImage *full = [UIImage imageWithContentsOfFile:[dir stringByAppendingPathComponent:pieceFile ?: shot]];
    if (!full.CGImage) return nil;
    CGFloat W = CGImageGetWidth(full.CGImage), H = CGImageGetHeight(full.CGImage);
    CGRect src = CGRectMake(0, 0, W, H);
    if (r.count == 4) {
        double rx = [r[0] doubleValue], ry = [r[1] doubleValue], rw = [r[2] doubleValue], rh = [r[3] doubleValue];
        if (pr) {   // into the piece's own pixels
            double px = [pr[0] doubleValue], py = [pr[1] doubleValue], pw = MAX(1e-6, [pr[2] doubleValue]), ph = MAX(1e-6, [pr[3] doubleValue]);
            rx = (rx - px) / pw; ry = (ry - py) / ph; rw /= pw; rh /= ph;
        }
        src = CGRectIntersection(src, CGRectMake(rx * W, ry * H, rw * W, rh * H));
    }
    if (maskFile) {   // show erased parts as a dark checkerboard
        UIImage *mask = [UIImage imageWithContentsOfFile:[dir stringByAppendingPathComponent:maskFile]];
        if (mask) full = [self image:full erasedBy:mask];
    }
    if (CGRectIsEmpty(src)) return nil;
    CGImageRef part = CGImageCreateWithImageInRect(full.CGImage, src);
    if (!part) return nil;
    double ar = src.size.width / src.size.height;
    CGSize out = ar > 1 ? CGSizeMake(size, size / ar) : CGSizeMake(size * ar, size);
    // drawn at the screen's full resolution, with smooth scaling, so card pictures stay sharp
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat preferredFormat];
    fmt.scale = MAX(UIScreen.mainScreen.scale, 2);
    fmt.opaque = YES;
    t = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size) format:fmt] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        CGContextSetInterpolationQuality(c.CGContext, kCGInterpolationHigh);
        [[UIColor colorWithWhite:0.1 alpha:1] setFill];
        UIRectFill(CGRectMake(0, 0, size, size));
        [[UIImage imageWithCGImage:part] drawInRect:CGRectMake((size - out.width) / 2, (size - out.height) / 2, out.width, out.height)];
    }];
    CGImageRelease(part);
    if (t) [cache setObject:t forKey:key];
    return t;
}
#pragma mark - Pieces

+ (NSMutableDictionary *)condOf:(NSDictionary *)step {
    NSString *type = step[@"type"] ?: @"touch";
    if ([type isEqualToString:@"if"] || [type isEqualToString:@"loop"]) return [step[@"rect"] count] == 4 && [step isKindOfClass:NSMutableDictionary.class] ? (NSMutableDictionary *)step : nil;
    if ([type isEqualToString:@"touch"]) {
        id c = step[@"cond"];
        return [c isKindOfClass:NSMutableDictionary.class] && [c[@"rect"] count] == 4 ? c : nil;
    }
    return nil;
}

+ (BOOL)shotExists:(NSString *)shot in:(NSString *)rid {
    return shot.length && [NSFileManager.defaultManager fileExistsAtPath:[[self dirFor:rid] stringByAppendingPathComponent:shot]];
}

static CGRect RFRectOf(NSArray *a) { return a.count == 4 ? CGRectMake([a[0] doubleValue], [a[1] doubleValue], [a[2] doubleValue], [a[3] doubleValue]) : CGRectNull; }
static NSArray *RFArrayOf(CGRect r) { return @[@(r.origin.x), @(r.origin.y), @(r.size.width), @(r.size.height)]; }

// cuts `area` (0..1 of the screen) out of the screenshot, snapped to whole pixels; returns the cut and its exact area
+ (UIImage *)cut:(UIImage *)full area:(CGRect)area exact:(CGRect *)exact {
    CGImageRef img = full.CGImage;
    if (!img) return nil;
    double W = CGImageGetWidth(img), H = CGImageGetHeight(img);
    CGRect px = CGRectIntegral(CGRectMake(area.origin.x * W, area.origin.y * H, area.size.width * W, area.size.height * H));
    px = CGRectIntersection(px, CGRectMake(0, 0, W, H));
    if (CGRectIsEmpty(px)) return nil;
    CGImageRef part = CGImageCreateWithImageInRect(img, px);
    if (!part) return nil;
    UIImage *out = [UIImage imageWithCGImage:part];
    CGImageRelease(part);
    if (exact) *exact = CGRectMake(px.origin.x / W, px.origin.y / H, px.size.width / W, px.size.height / H);
    return out;
}

+ (UIImage *)pieceImageFor:(NSString *)rid cond:(NSDictionary *)cond {
    if (![cond[@"piece"] length]) return nil;
    return [UIImage imageWithContentsOfFile:[[self dirFor:rid] stringByAppendingPathComponent:cond[@"piece"]]];
}
+ (UIImage *)maskImageFor:(NSString *)rid cond:(NSDictionary *)cond {
    if (![cond[@"mask"] length]) return nil;
    return [UIImage imageWithContentsOfFile:[[self dirFor:rid] stringByAppendingPathComponent:cond[@"mask"]]];
}

// the image with its erased pixels (mask alpha 0) shown as a dark checkerboard
+ (UIImage *)image:(UIImage *)img erasedBy:(UIImage *)mask {
    CGImageRef ci = img.CGImage, mi = mask.CGImage;
    if (!ci || !mi) return img;
    size_t w = CGImageGetWidth(ci), h = CGImageGetHeight(ci);
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
    f.scale = 1; f.opaque = YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, h) format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        CGFloat sq = MAX(4, round(MIN(w, h) / 10.0));
        for (size_t y = 0; y < h; y += sq) for (size_t x = 0; x < w; x += sq) {
            [((x / (size_t)sq + y / (size_t)sq) % 2 ? [UIColor colorWithWhite:0.32 alpha:1] : [UIColor colorWithWhite:0.22 alpha:1]) setFill];
            UIRectFill(CGRectMake(x, y, sq, sq));
        }
        CGContextRef g = c.CGContext;
        CGContextSaveGState(g);
        CGContextTranslateCTM(g, 0, h); CGContextScaleCTM(g, 1, -1);
        CGContextClipToMask(g, CGRectMake(0, 0, w, h), [self alphaOnly:mi]);
        CGContextDrawImage(g, CGRectMake(0, 0, w, h), ci);
        CGContextRestoreGState(g);
    }];
}
// a grayscale image from the mask's alpha (CGContextClipToMask needs one)
+ (CGImageRef)alphaOnly:(CGImageRef)mi {
    size_t w = CGImageGetWidth(mi), h = CGImageGetHeight(mi);
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w, NULL, kCGImageAlphaOnly);
    if (!ctx) return mi;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), mi);
    uint8_t *a = CGBitmapContextGetData(ctx);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef g2 = CGBitmapContextCreate(NULL, w, h, 8, w, gray, kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!g2) { CGContextRelease(ctx); return mi; }
    memcpy(CGBitmapContextGetData(g2), a, w * h);
    CGImageRef out = CGBitmapContextCreateImage(g2);
    CGContextRelease(g2); CGContextRelease(ctx);
    return (CGImageRef)CFAutorelease(out);
}

static void RFWritePNG(UIImage *img, NSString *path) { [UIImagePNGRepresentation(img) writeToFile:path atomically:YES]; }

// makes sure one step's piece (and plain-tap thumbnail) exist and match its box; YES if it changed the step
+ (BOOL)ensurePieceFor:(NSMutableDictionary *)step record:(NSString *)rid cache:(NSMutableDictionary *)shots {
    if (![step isKindOfClass:NSMutableDictionary.class]) return NO;
    NSString *sid = step[@"id"];
    if (!sid.length) return NO;
    NSString *dir = [self dirFor:rid];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *shot = step[@"shot"];
    BOOL haveShot = [self shotExists:shot in:rid];
    UIImage *(^full)(void) = ^UIImage *{
        if (!haveShot) return nil;
        UIImage *i = shots[shot];
        if (!i) { i = [UIImage imageWithContentsOfFile:[dir stringByAppendingPathComponent:shot]]; if (i) shots[shot] = i; }
        return i;
    };
    BOOL changed = NO;
    NSMutableDictionary *cond = [self condOf:step];
    if (cond) {
        NSString *want = [NSString stringWithFormat:@"piece_%@.png", sid], *wantMask = [NSString stringWithFormat:@"mask_%@.png", sid];
        // a duplicated item still points at its original's files: give it its own copies
        if ([cond[@"piece"] length] && ![cond[@"piece"] isEqualToString:want]) {
            [fm removeItemAtPath:[dir stringByAppendingPathComponent:want] error:nil];
            if ([fm copyItemAtPath:[dir stringByAppendingPathComponent:cond[@"piece"]] toPath:[dir stringByAppendingPathComponent:want] error:nil]) cond[@"piece"] = want;
            else [cond removeObjectForKey:@"piece"];
            changed = YES;
        }
        if ([cond[@"mask"] length] && ![cond[@"mask"] isEqualToString:wantMask]) {
            [fm removeItemAtPath:[dir stringByAppendingPathComponent:wantMask] error:nil];
            if ([fm copyItemAtPath:[dir stringByAppendingPathComponent:cond[@"mask"]] toPath:[dir stringByAppendingPathComponent:wantMask] error:nil]) cond[@"mask"] = wantMask;
            else [cond removeObjectForKey:@"mask"];
            changed = YES;
        }
        CGRect rect = RFRectOf(cond[@"rect"]), pr = RFRectOf(cond[@"pieceRect"]);
        BOOL havePiece = [cond[@"piece"] length] && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:cond[@"piece"]]] && !CGRectIsNull(pr);
        BOOL sameShot = [cond[@"pieceShot"] isEqualToString:shot ?: @""];
        BOOL inside = havePiece && CGRectContainsRect(CGRectInset(pr, -1e-4, -1e-4), rect);
        if (havePiece && inside && (sameShot || !haveShot)) {
            // fine as it is
        } else if (haveShot && full()) {
            // cut a new piece: the box plus a margin all round
            double mx = MAX(rect.size.width * 0.3, 0.03), my = MAX(rect.size.height * 0.3, 0.015);
            CGRect area = CGRectIntersection(CGRectInset(rect, -mx, -my), CGRectMake(0, 0, 1, 1));
            CGRect exact;
            UIImage *piece = [self cut:full() area:area exact:&exact];
            if (piece) {
                RFWritePNG(piece, [dir stringByAppendingPathComponent:want]);
                // keep what was erased, if it's the same screenshot
                UIImage *oldMask = [cond[@"mask"] length] && sameShot && havePiece ? [self maskImageFor:rid cond:cond] : nil;
                if (oldMask) {
                    double W = CGImageGetWidth(piece.CGImage) / exact.size.width, H = CGImageGetHeight(piece.CGImage) / exact.size.height;
                    CGSize sz = CGSizeMake(CGImageGetWidth(piece.CGImage), CGImageGetHeight(piece.CGImage));
                    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
                    f.scale = 1; f.opaque = NO;
                    UIImage *nm = [[[UIGraphicsImageRenderer alloc] initWithSize:sz format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
                        [UIColor.whiteColor setFill]; UIRectFill(CGRectMake(0, 0, sz.width, sz.height));
                        CGContextSetBlendMode(c.CGContext, kCGBlendModeCopy);
                        [oldMask drawInRect:CGRectMake((pr.origin.x - exact.origin.x) * W, (pr.origin.y - exact.origin.y) * H, pr.size.width * W, pr.size.height * H)];
                    }];
                    RFWritePNG(nm, [dir stringByAppendingPathComponent:wantMask]);
                    cond[@"mask"] = wantMask;
                } else if ([cond[@"mask"] length]) {
                    [fm removeItemAtPath:[dir stringByAppendingPathComponent:cond[@"mask"]] error:nil];
                    [cond removeObjectForKey:@"mask"];
                }
                cond[@"piece"] = want;
                cond[@"pieceRect"] = RFArrayOf(exact);
                cond[@"pieceShot"] = shot;
                changed = YES;
            }
        } else if (havePiece && !inside) {
            // no screenshot any more: the box can only move inside its piece
            CGRect c = CGRectIntersection(rect, pr);
            if (CGRectIsEmpty(c)) c = CGRectMake(CGRectGetMidX(pr) - MIN(rect.size.width, pr.size.width) / 2, CGRectGetMidY(pr) - MIN(rect.size.height, pr.size.height) / 2,
                                                 MIN(rect.size.width, pr.size.width), MIN(rect.size.height, pr.size.height));
            cond[@"rect"] = RFArrayOf(c);
            changed = YES;
        }
    }
    // plain taps: keep a small picture around the touch for the card
    NSString *type = step[@"type"] ?: @"touch";
    NSArray *p0 = [step[@"points"] firstObject];
    if ([type isEqualToString:@"touch"] && p0 && haveShot) {
        double w = 0.22, h = 0.1;
        CGRect area = CGRectMake([p0[1] doubleValue] - w / 2, [p0[2] doubleValue] - h / 2, w, h);
        NSString *want = [NSString stringWithFormat:@"thumb_%@.png", sid];
        BOOL ok = [step[@"thumb"] isEqualToString:want] && [step[@"thumbShot"] isEqualToString:shot] && [step[@"thumbAt"] isEqualToString:[NSString stringWithFormat:@"%.4f,%.4f", CGRectGetMidX(area), CGRectGetMidY(area)]]
                  && [fm fileExistsAtPath:[dir stringByAppendingPathComponent:want]];
        if (!ok && full()) {
            CGRect exact;
            UIImage *t = [self cut:full() area:CGRectIntersection(area, CGRectMake(0, 0, 1, 1)) exact:&exact];
            if (t) {
                CGFloat k = MIN(1, 240.0 / MAX(1, CGImageGetWidth(t.CGImage)));   // small is enough for a card
                CGSize sz = CGSizeMake(round(CGImageGetWidth(t.CGImage) * k), round(CGImageGetHeight(t.CGImage) * k));
                UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
                f.scale = 1; f.opaque = YES;
                t = [[[UIGraphicsImageRenderer alloc] initWithSize:sz format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) { [t drawInRect:CGRectMake(0, 0, sz.width, sz.height)]; }];
                RFWritePNG(t, [dir stringByAppendingPathComponent:want]);
                step[@"thumb"] = want;
                step[@"thumbRect"] = RFArrayOf(exact);
                step[@"thumbShot"] = shot;
                step[@"thumbAt"] = [NSString stringWithFormat:@"%.4f,%.4f", CGRectGetMidX(area), CGRectGetMidY(area)];
                changed = YES;
            }
        }
    }
    return changed;
}

+ (BOOL)ensurePiecesIn:(NSMutableDictionary *)record {
    NSString *rid = record[@"id"];
    if (!rid.length) return NO;
    BOOL changed = NO;
    NSMutableDictionary *shots = [NSMutableDictionary dictionary];   // each screenshot decoded once
    for (id st in record[@"steps"]) {
        @autoreleasepool { if ([self ensurePieceFor:st record:rid cache:shots]) changed = YES; }
    }
    return changed;
}

+ (void)setMask:(UIImage *)mask forCond:(NSMutableDictionary *)cond step:(NSDictionary *)step record:(NSString *)rid {
    NSString *dir = [self dirFor:rid];
    NSString *name = [NSString stringWithFormat:@"mask_%@.png", step[@"id"]];
    if (!mask) {
        if ([cond[@"mask"] length]) [NSFileManager.defaultManager removeItemAtPath:[dir stringByAppendingPathComponent:cond[@"mask"]] error:nil];
        [cond removeObjectForKey:@"mask"];
        return;
    }
    RFWritePNG(mask, [dir stringByAppendingPathComponent:name]);
    cond[@"mask"] = name;
}

+ (UIImage *)screenImageFor:(NSString *)rid step:(NSDictionary *)step {
    NSString *shot = step[@"shot"];
    if ([self shotExists:shot in:rid]) return [UIImage imageWithContentsOfFile:[[self dirFor:rid] stringByAppendingPathComponent:shot]];
    // rebuilt from what's left: the piece (or the tap's thumbnail) on a dark screen
    NSDictionary *cond = [self condOf:step];
    UIImage *piece = [self pieceImageFor:rid cond:cond];
    NSArray *pr = cond[@"pieceRect"];
    if (!piece || pr.count != 4) {
        if ([step[@"thumb"] length]) { piece = [UIImage imageWithContentsOfFile:[[self dirFor:rid] stringByAppendingPathComponent:step[@"thumb"]]]; pr = step[@"thumbRect"]; }
        if (!piece || pr.count != 4) return nil;
    }
    CGRect r = RFRectOf(pr);
    CGSize scr = UIScreen.mainScreen.bounds.size;
    CGFloat k = 2;
    CGSize sz = CGSizeMake(scr.width * k, scr.height * k);
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
    f.scale = 1; f.opaque = YES;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:sz format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [[UIColor colorWithWhite:0.08 alpha:1] setFill]; UIRectFill(CGRectMake(0, 0, sz.width, sz.height));
        [piece drawInRect:CGRectMake(r.origin.x * sz.width, r.origin.y * sz.height, r.size.width * sz.width, r.size.height * sz.height)];
    }];
}

#pragma mark - Screenshots page

+ (NSArray<NSDictionary *> *)usesOf:(NSString *)shot in:(NSDictionary *)record {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *st in record[@"steps"])
        if ([st[@"shot"] isEqualToString:shot] && ![st[@"type"] isEqualToString:@"screen"]) [out addObject:st];
    return out;
}

+ (void)deleteShots:(NSArray<NSString *> *)shots fromRecord:(NSMutableDictionary *)record {
    NSString *rid = record[@"id"];
    [self ensurePiecesIn:record];   // every item keeps its piece first
    NSMutableArray *steps = record[@"steps"];
    for (NSString *f in shots) {
        [NSFileManager.defaultManager removeItemAtPath:[[self dirFor:rid] stringByAppendingPathComponent:f] error:nil];
        // screenshot placeholders (from the console's camera) go with their picture
        for (NSInteger i = (NSInteger)steps.count - 1; i >= 0; i--)
            if ([steps[i][@"type"] isEqualToString:@"screen"] && [steps[i][@"shot"] isEqualToString:f]) [steps removeObjectAtIndex:i];
    }
    [self saveRecord:record];
}

+ (unsigned long long)sizeOfShots:(NSArray<NSString *> *)shots in:(NSString *)rid {
    unsigned long long n = 0;
    for (NSString *f in shots) n += [[NSFileManager.defaultManager attributesOfItemAtPath:[[self dirFor:rid] stringByAppendingPathComponent:f] error:nil] fileSize];
    return n;
}
@end
