// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
//
// Reflex (SpringBoard part): records touches system-wide and replays them as real touches,
// with a floating two-button console like FRep (Finger Replayer) on Android.
//
//   Recording: an IOHIDEventSystemClient in SpringBoard sees every touchscreen event.
//              Touches that start on the console are left out. At the start of each stroke the
//              screen is saved, for image matching.
//   Replay:    digitizer events built with IOHIDEventCreateDigitizer(Finger)Event and dispatched
//              with the touchscreen's own sender ID, on a background thread, with the recorded timing.
//   Images:    before a stroke whose image condition is on, Reflex waits until the screen shows the
//              saved image (at the same place, or anywhere), then taps there.
//   Stop:      a real touch, or a hardware button (side, volume, home), stops replay and recording.
//
// Log: /var/mobile/Library/Reflex/Reflex-SpringBoard.txt

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <mach/mach_time.h>
#import <substrate.h>
#import <notify.h>
#import <IOSurface/IOSurfaceRef.h>
#import "RFShared.h"
#import "RFMatch.h"

#ifndef RF_VERSION
#define RF_VERSION "dev"
#endif

#pragma mark - Log

static NSMutableString *gLog;
static void Log(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSLog(@"[Reflex] %@", line);
    @synchronized (RF_DIR) {
        if (!gLog) gLog = [NSMutableString string];
        if (gLog.length > 60000) [gLog deleteCharactersInRange:NSMakeRange(0, 20000)];
        [gLog appendFormat:@"%@ %@\n", [NSDate.date descriptionWithLocale:nil], line];
        [gLog writeToFile:[RF_DIR stringByAppendingPathComponent:@"Reflex-SpringBoard.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
}

#pragma mark - IOHID (resolved at runtime)

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef double IOHIDFloat;
typedef void (*IOHIDEventSystemClientEventCallback)(void *target, void *refcon, void *service, IOHIDEventRef event);

#define kHIDTypeKeyboard   3
#define kHIDTypeDigitizer  11
#define HIDField(t, i)     (((t) << 16) | (i))
#define kDigX              HIDField(11, 0)
#define kDigY              HIDField(11, 1)
#define kDigType           HIDField(11, 4)
#define kDigIndex          HIDField(11, 5)
#define kDigIdentity       HIDField(11, 6)
#define kDigEventMask      HIDField(11, 7)
#define kDigRange          HIDField(11, 8)
#define kDigTouch          HIDField(11, 9)
#define kDigMajorRadius    HIDField(11, 20)
#define kDigMinorRadius    HIDField(11, 21)
#define kDigDisplayIntegrated HIDField(11, 25)
#define kKeyUsagePage      HIDField(3, 0)
#define kKeyUsage          HIDField(3, 1)
#define kKeyDown           HIDField(3, 2)
// digitizer event masks
#define kMaskRange     0x01
#define kMaskTouch     0x02
#define kMaskPosition  0x04
#define kMaskIdentity  0x20
#define kTransducerFinger 2
#define kTransducerHand   3

static IOHIDEventSystemClientRef (*pClientCreate)(CFAllocatorRef);
static void (*pClientSchedule)(IOHIDEventSystemClientRef, CFRunLoopRef, CFStringRef);
static void (*pClientRegister)(IOHIDEventSystemClientRef, IOHIDEventSystemClientEventCallback, void *, void *);
static void (*pClientDispatch)(IOHIDEventSystemClientRef, IOHIDEventRef);
static uint32_t (*pEventGetType)(IOHIDEventRef);
static CFIndex (*pEventGetInt)(IOHIDEventRef, uint32_t);
static IOHIDFloat (*pEventGetFloat)(IOHIDEventRef, uint32_t);
static void (*pEventSetInt)(IOHIDEventRef, uint32_t, CFIndex);
static void (*pEventSetFloat)(IOHIDEventRef, uint32_t, IOHIDFloat);
static CFArrayRef (*pEventGetChildren)(IOHIDEventRef);
static uint64_t (*pEventGetSender)(IOHIDEventRef);
static void (*pEventSetSender)(IOHIDEventRef, uint64_t);
static uint64_t (*pEventGetTime)(IOHIDEventRef);
static void (*pEventAppend)(IOHIDEventRef, IOHIDEventRef, uint32_t);
static IOHIDEventRef (*pCreateDigitizer)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t,
                                          IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, Boolean, Boolean, uint32_t);
static IOHIDEventRef (*pCreateFinger)(CFAllocatorRef, uint64_t, uint32_t, uint32_t, uint32_t,
                                       IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, IOHIDFloat, Boolean, Boolean, uint32_t);

static BOOL LoadHID(void) {
    void *h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW);
    if (!h) h = RTLD_DEFAULT;
#define SYM(var, name) var = dlsym(h, name); if (!var) var = dlsym(RTLD_DEFAULT, name); if (!var) { Log(@"MISSING %s", name); ok = NO; }
    BOOL ok = YES;
    SYM(pClientCreate, "IOHIDEventSystemClientCreate");
    SYM(pClientSchedule, "IOHIDEventSystemClientScheduleWithRunLoop");
    SYM(pClientRegister, "IOHIDEventSystemClientRegisterEventCallback");
    SYM(pClientDispatch, "IOHIDEventSystemClientDispatchEvent");
    SYM(pEventGetType, "IOHIDEventGetType");
    SYM(pEventGetInt, "IOHIDEventGetIntegerValue");
    SYM(pEventGetFloat, "IOHIDEventGetFloatValue");
    SYM(pEventSetInt, "IOHIDEventSetIntegerValue");
    SYM(pEventSetFloat, "IOHIDEventSetFloatValue");
    SYM(pEventGetChildren, "IOHIDEventGetChildren");
    SYM(pEventGetSender, "IOHIDEventGetSenderID");
    SYM(pEventSetSender, "IOHIDEventSetSenderID");
    SYM(pEventGetTime, "IOHIDEventGetTimeStamp");
    SYM(pEventAppend, "IOHIDEventAppendEvent");
    SYM(pCreateDigitizer, "IOHIDEventCreateDigitizerEvent");
    SYM(pCreateFinger, "IOHIDEventCreateDigitizerFingerEvent");
#undef SYM
    return ok;
}

static double MachToSec(uint64_t t) {
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    return (double)t * tb.numer / tb.denom / 1e9;
}
static uint64_t SecToMach(double s) {
    static mach_timebase_info_data_t tb;
    if (!tb.denom) mach_timebase_info(&tb);
    return (uint64_t)(s * 1e9 * tb.denom / tb.numer);
}

#pragma mark - State

static NSDictionary *gSettings;
static IOHIDEventSystemClientRef gClient;
static uint64_t gSender;                 // the touchscreen's sender ID (learned from real touches)
static NSString *gFrontApp = RF_HOME_ID; // bundle id of the app on screen
static NSString *gFrontName = @"Home Screen";
static NSArray<NSDictionary *> *gRecords; // meta of every record (no strokes)

static BOOL S(NSString *k) { id v = gSettings[k]; return [v respondsToSelector:@selector(boolValue)] && [v boolValue]; }
static double D(NSString *k) { id v = gSettings[k]; return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0; }

static void LoadRecords(void) {
    NSMutableArray *out = [NSMutableArray array];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *rid in [fm contentsOfDirectoryAtPath:RF_RECORDS error:nil]) {
        NSData *data = [NSData dataWithContentsOfFile:[NSString stringWithFormat:@"%@/%@/record.json", RF_RECORDS, rid]];
        NSDictionary *r = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (![r isKindOfClass:NSDictionary.class]) continue;
        NSMutableDictionary *m = [NSMutableDictionary dictionary];
        for (NSString *k in @[@"id", @"label", @"app", @"appName", @"scope", @"page", @"created"]) if (r[k]) m[k] = r[k];
        m[@"id"] = rid;
        [out addObject:m];
    }
    [out sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"created"] ?: @0 compare:b[@"created"] ?: @0];
    }];
    gRecords = out;
}

#pragma mark - Screen capture

// A plain copy of an image in memory (screen captures can point at a buffer the system reuses).
static CGImageRef DeepCopy(CGImageRef src) {
    if (!src) return NULL;
    size_t w = CGImageGetWidth(src), h = CGImageGetHeight(src);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs, kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NULL;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), src);
    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    return out;
}

// The whole screen, through CoreAnimation's render server (works where UIKit's capture returns nothing).
static CGImageRef RenderServerCapture(void) {
    static void (*render)(int, CFStringRef, IOSurfaceRef, int, int);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ render = dlsym(RTLD_DEFAULT, "CARenderServerRenderDisplay"); });
    if (!render) return NULL;
    CGSize px = UIScreen.mainScreen.nativeBounds.size;
    int w = (int)px.width, h = (int)px.height, bpr = w * 4;
    NSDictionary *props = @{(id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h), (id)kIOSurfaceBytesPerElement: @4,
                            (id)kIOSurfaceBytesPerRow: @(bpr), (id)kIOSurfacePixelFormat: @((uint32_t)'BGRA'),
                            (id)kIOSurfaceAllocSize: @(bpr * h)};
    IOSurfaceRef surf = IOSurfaceCreate((__bridge CFDictionaryRef)props);
    if (!surf) return NULL;
    render(0, CFSTR("LCD"), surf, 0, 0);
    IOSurfaceLock(surf, kIOSurfaceLockReadOnly, NULL);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(IOSurfaceGetBaseAddress(surf), w, h, 8, IOSurfaceGetBytesPerRow(surf), cs,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(cs);
    CGImageRef img = ctx ? CGBitmapContextCreateImage(ctx) : NULL;   // copies the pixels
    if (ctx) CGContextRelease(ctx);
    IOSurfaceUnlock(surf, kIOSurfaceLockReadOnly, NULL);
    CFRelease(surf);
    return img;
}

// The screen as a CGImage that stays valid (caller releases).
static CGImageRef CaptureScreen(void) {
    static CFTypeRef (*create)(void);
    static int method = -1;   // logged once: 0 UIKit, 1 render server
    static dispatch_once_t once;
    dispatch_once(&once, ^{ create = (CFTypeRef (*)(void))dlsym(RTLD_DEFAULT, "_UICreateScreenUIImage"); });
    __block CGImageRef out = NULL;
    void (^grab)(void) = ^{
        if (create) {
            UIImage *img = (__bridge_transfer UIImage *)create();
            if (img.CGImage && CGImageGetWidth(img.CGImage) > 0) {
                out = DeepCopy(img.CGImage);
                if (out && method != 0) { method = 0; Log(@"screen capture: UIKit, %zux%zu", CGImageGetWidth(out), CGImageGetHeight(out)); }
            }
        }
        if (!out) {
            out = RenderServerCapture();
            if (out && method != 1) { method = 1; Log(@"screen capture: render server, %zux%zu", CGImageGetWidth(out), CGImageGetHeight(out)); }
        }
        if (!out) Log(@"screen capture failed");
    };
    if (NSThread.isMainThread) grab(); else dispatch_sync(dispatch_get_main_queue(), grab);
    return out;
}
static UIImage *Screenshot(void) {
    CGImageRef c = CaptureScreen();
    if (!c) return nil;
    UIImage *i = [UIImage imageWithCGImage:c];
    CGImageRelease(c);
    return i;
}

// Draws (part of) an image into a w x h RGBA buffer. Caller frees.
static uint8_t *RGBA(CGImageRef img, CGRect srcRect, int w, int h) {
    if (!img || w <= 0 || h <= 0) return NULL;
    uint8_t *buf = calloc((size_t)w * h, 4);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(buf, w, h, 8, (size_t)w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) { free(buf); return NULL; }
    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    double iw = CGImageGetWidth(img), ih = CGImageGetHeight(img);
    if (CGRectIsNull(srcRect)) srcRect = CGRectMake(0, 0, iw, ih);
    // draw the whole image scaled so that srcRect fills the buffer (CG's origin is bottom-left)
    double sx = w / srcRect.size.width, sy = h / srcRect.size.height;
    CGRect dst = CGRectMake(-srcRect.origin.x * sx, -(ih - srcRect.origin.y - srcRect.size.height) * sy, iw * sx, ih * sy);
    CGContextDrawImage(ctx, dst, img);
    CGContextRelease(ctx);
    return buf;
}

#pragma mark - Image condition

typedef struct { BOOL found; double score; double dx, dy; } RFMatchOut;   // dx/dy: 0..1 of the screen

static NSCache *gShotCache;
static UIImage *LoadShot(NSString *path) {
    if (!gShotCache) gShotCache = [NSCache new];
    UIImage *i = [gShotCache objectForKey:path];
    if (!i) { i = [UIImage imageWithContentsOfFile:path]; if (i) [gShotCache setObject:i forKey:path]; }
    return i;
}

static RFMatchOut CheckImage(NSDictionary *cond, NSString *shotPath) {
    RFMatchOut out = {NO, 0, 0, 0};
    NSArray *r = cond[@"rect"];
    UIImage *shot = LoadShot(shotPath);
    if (r.count != 4 || !shot.CGImage) return out;
    double rx = [r[0] doubleValue], ry = [r[1] doubleValue], rw = [r[2] doubleValue], rh = [r[3] doubleValue];
    CGImageRef shotImg = shot.CGImage;
    double SW = CGImageGetWidth(shotImg), SH = CGImageGetHeight(shotImg);
    UIImage *now = Screenshot();
    CGImageRef nowImg = now.CGImage;
    if (!nowImg) return out;
    double NW = CGImageGetWidth(nowImg), NH = CGImageGetHeight(nowImg);
    BOOL search = [cond[@"search"] boolValue];
    // scale: the template's short side ~24 px when searching, half size otherwise
    double tplW = rw * NW, tplH = rh * NH;
    double f = search ? MIN(0.5, MAX(1.0 / 8, 24.0 / MAX(1, MIN(tplW, tplH)))) : 0.5;
    int tw = MAX(4, (int)lround(tplW * f)), th = MAX(4, (int)lround(tplH * f));
    int sw = (int)lround(NW * f), sh = (int)lround(NH * f);
    uint8_t *tpl = RGBA(shotImg, CGRectMake(rx * SW, ry * SH, rw * SW, rh * SH), tw, th);
    uint8_t *scr = RGBA(nowImg, CGRectNull, sw, sh);
    if (tpl && scr) {
        int px = (int)lround(rx * sw), py = (int)lround(ry * sh);
        if (search) {
            int fx = px, fy = py;
            out.score = rf_match_search(scr, sw, sh, tpl, tw, th, 0, 0, sw, sh, &fx, &fy);
            out.dx = (double)(fx - px) / sw;
            out.dy = (double)(fy - py) / sh;
        } else out.score = rf_match_at(scr, sw, sh, tpl, tw, th, px, py);
        double threshold = cond[@"threshold"] ? [cond[@"threshold"] doubleValue] : 0.9;
        out.found = out.score >= threshold;
    }
    free(tpl); free(scr);
    return out;
}

#pragma mark - Injecting touches

static uint64_t gInjected[64];   // timestamps of our own events, so they don't count as "real" touches
static int gInjectedPos;
static BOOL WasInjected(uint64_t t) {
    for (int i = 0; i < 64; i++) if (gInjected[i] == t) return YES;
    return NO;
}

typedef struct { int finger; double x, y; uint32_t mask; BOOL touch; } RFFinger;

static void SendFrame(RFFinger *f, int n) {
    if (!gClient || !gSender) return;
    uint64_t ts = mach_absolute_time();
    gInjected[gInjectedPos++ % 64] = ts;
    BOOL anyTouch = NO;
    uint32_t parentMask = 0;
    for (int i = 0; i < n; i++) { anyTouch |= f[i].touch; parentMask |= f[i].mask; }
    IOHIDEventRef parent = pCreateDigitizer(kCFAllocatorDefault, ts, kTransducerHand, 0, 0, parentMask, 0, 0, 0, 0, 0, 0, anyTouch, anyTouch, 0);
    if (!parent) return;
    pEventSetInt(parent, kDigDisplayIntegrated, 1);
    for (int i = 0; i < n; i++) {
        IOHIDEventRef c = pCreateFinger(kCFAllocatorDefault, ts, f[i].finger + 1, f[i].finger + 2, f[i].mask,
                                        f[i].x, f[i].y, 0, f[i].touch ? 0.5 : 0, 0, f[i].touch, f[i].touch, 0);
        if (!c) continue;
        pEventSetFloat(c, kDigMajorRadius, 0.04);
        pEventSetFloat(c, kDigMinorRadius, 0.04);
        pEventAppend(parent, c, 0);
        CFRelease(c);
    }
    pEventSetSender(parent, gSender);
    pClientDispatch(gClient, parent);
    CFRelease(parent);
}

#pragma mark - Console (declarations)

static void ConsoleRefresh(void);
static void ConsoleSetMode(int mode);   // 0 idle, 1 recording, 2 playing
static void ConsoleSelectRecord(NSString *rid);
static CGRect ConsoleRectFixed(void);    // console in portrait screen points

#pragma mark - Player

@interface RFPlayer : NSObject
@property (atomic) BOOL running;
@property (atomic) BOOL stopRequested;
- (void)playRecord:(NSDictionary *)rec dir:(NSString *)dir;
@end

static RFPlayer *gPlayer;

typedef struct { double t; int stroke; int kind; int pt; } RFEv;   // kind 0 down, 1 move, 2 up
static int EvCompare(const void *a, const void *b) {
    const RFEv *x = a, *y = b;
    if (x->t < y->t) return -1;
    if (x->t > y->t) return 1;
    return x->kind == y->kind ? x->stroke - y->stroke : y->kind - x->kind; // ups first at the same time
}

@implementation RFPlayer
- (void)playRecord:(NSDictionary *)rec dir:(NSString *)dir {
    if (self.running) return;
    self.running = YES;
    self.stopRequested = NO;
    ConsoleSetMode(2);
    NSThread *t = [[NSThread alloc] initWithBlock:^{ [self run:rec dir:dir]; }];
    t.qualityOfService = NSQualityOfServiceUserInteractive;
    t.name = @"Reflex.player";
    [t start];
}

- (BOOL)waitUntil:(uint64_t)deadline {
    while (!self.stopRequested) {
        uint64_t now = mach_absolute_time();
        if (now >= deadline) return YES;
        uint64_t step = SecToMach(0.05);
        mach_wait_until(deadline - now > step ? now + step : deadline);
    }
    return NO;
}

- (void)run:(NSDictionary *)rec dir:(NSString *)dir {
    NSArray *strokes = rec[@"strokes"];
    double speed = MAX(0.05, rec[@"speed"] ? [rec[@"speed"] doubleValue] : 1.0);
    NSInteger repeat = rec[@"repeat"] ? [rec[@"repeat"] integerValue] : 1;
    double interval = [rec[@"interval"] doubleValue];
    Log(@"play '%@': %lu strokes, repeat %ld, speed %.2f", rec[@"label"], (unsigned long)strokes.count, (long)repeat, speed);

    // events of one run
    int nEv = 0;
    for (NSDictionary *s in strokes) nEv += (int)[s[@"points"] count] + 1;
    RFEv *ev = calloc(MAX(1, nEv), sizeof(RFEv));
    int k = 0;
    for (int si = 0; si < (int)strokes.count; si++) {
        NSDictionary *s = strokes[si];
        NSArray *pts = s[@"points"];
        double start = [s[@"start"] doubleValue];
        for (int p = 0; p < (int)pts.count; p++)
            ev[k++] = (RFEv){ start + [pts[p][0] doubleValue], si, p == 0 ? 0 : 1, p };
        if (pts.count) ev[k++] = (RFEv){ start + [pts.lastObject[0] doubleValue] + 0.008, si, 2, (int)pts.count - 1 };
    }
    nEv = k;
    qsort(ev, nEv, sizeof(RFEv), EvCompare);

    int nStrokes = (int)strokes.count;
    double *offX = calloc(MAX(1, nStrokes), sizeof(double)), *offY = calloc(MAX(1, nStrokes), sizeof(double));
    BOOL *skip = calloc(MAX(1, nStrokes), sizeof(BOOL));
    int *fingerOf = calloc(MAX(1, nStrokes), sizeof(int));
    RFFinger active[10];
    int nActive = 0;
    int *activeStroke = calloc(10, sizeof(int));

    double delay = D(@"startDelay");
    if (delay > 0 && ![self waitUntil:mach_absolute_time() + SecToMach(delay)]) goto finish;

    for (NSInteger run = 0; (repeat <= 0 || run < repeat) && !self.stopRequested; run++) {
        memset(offX, 0, sizeof(double) * MAX(1, nStrokes));
        memset(offY, 0, sizeof(double) * MAX(1, nStrokes));
        memset(skip, 0, sizeof(BOOL) * MAX(1, nStrokes));
        uint64_t t0 = mach_absolute_time();
        double shift = 0;   // time spent waiting for images
        for (int i = 0; i < nEv && !self.stopRequested; i++) {
            RFEv e = ev[i];
            NSDictionary *s = strokes[e.stroke];
            if (e.kind == 0) {
                // image condition before the stroke
                NSDictionary *cond = s[@"cond"];
                if ([cond[@"on"] boolValue] && s[@"shot"]) {
                    if (![self waitUntil:t0 + SecToMach(e.t / speed + shift)]) break;
                    double timeout = cond[@"timeout"] ? [cond[@"timeout"] doubleValue] : 5;
                    uint64_t began = mach_absolute_time();
                    RFMatchOut m = {NO, 0, 0, 0};
                    do {
                        m = CheckImage(cond, [dir stringByAppendingPathComponent:s[@"shot"]]);
                        if (m.found || self.stopRequested) break;
                        if (MachToSec(mach_absolute_time() - began) >= timeout) break;
                        [self waitUntil:mach_absolute_time() + SecToMach(0.25)];
                    } while (!self.stopRequested);
                    shift += MachToSec(mach_absolute_time() - began);
                    Log(@"stroke %d image: %@ (score %.3f, moved %.3f, %.3f)", e.stroke, m.found ? @"found" : @"not found", m.score, m.dx, m.dy);
                    if (!m.found) {
                        int fail = [cond[@"fail"] intValue];
                        if (fail == RFFailStop) { self.stopRequested = YES; break; }
                        if (fail == RFFailSkip) { skip[e.stroke] = YES; continue; }
                    } else if ([cond[@"tapFound"] boolValue] || [cond[@"search"] boolValue]) {
                        offX[e.stroke] = m.dx; offY[e.stroke] = m.dy;
                    }
                }
            }
            if (skip[e.stroke]) continue;
            if (![self waitUntil:t0 + SecToMach(e.t / speed + shift)]) break;
            NSArray *pt = s[@"points"][e.pt];
            double x = [pt[1] doubleValue] + offX[e.stroke], y = [pt[2] doubleValue] + offY[e.stroke];
            x = MIN(1, MAX(0, x)); y = MIN(1, MAX(0, y));
            if (e.kind == 0) {
                if (nActive >= 10) continue;
                int finger = 0;   // lowest free finger number
                for (BOOL used = YES; used; ) { used = NO; for (int a = 0; a < nActive; a++) if (active[a].finger == finger) { used = YES; finger++; } }
                fingerOf[e.stroke] = finger;
                active[nActive] = (RFFinger){ finger, x, y, kMaskRange | kMaskTouch | kMaskIdentity, YES };
                activeStroke[nActive++] = e.stroke;
            } else {
                int a = 0;
                while (a < nActive && activeStroke[a] != e.stroke) a++;
                if (a == nActive) continue;
                active[a].x = x; active[a].y = y;
                if (e.kind == 1) active[a].mask = kMaskPosition;
                else { active[a].mask = kMaskRange | kMaskTouch | kMaskIdentity; active[a].touch = NO; }
            }
            SendFrame(active, nActive);
            // fingers that lifted leave; the others report "no change" next time
            int w = 0;
            for (int a = 0; a < nActive; a++) {
                if (!active[a].touch) continue;
                active[a].mask = 0;
                active[w] = active[a]; activeStroke[w] = activeStroke[a]; w++;
            }
            nActive = w;
        }
        // lift whatever is still down
        if (nActive) {
            for (int a = 0; a < nActive; a++) { active[a].touch = NO; active[a].mask = kMaskRange | kMaskTouch | kMaskIdentity; }
            SendFrame(active, nActive);
            nActive = 0;
        }
        if (self.stopRequested) break;
        if ((repeat <= 0 || run + 1 < repeat) && interval > 0 && ![self waitUntil:mach_absolute_time() + SecToMach(interval / speed)]) break;
    }
finish:
    free(ev); free(offX); free(offY); free(skip); free(fingerOf); free(activeStroke);
    Log(@"play '%@' ended%@", rec[@"label"], self.stopRequested ? @" (stopped)" : @"");
    self.running = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ ConsoleSetMode(0); });
}
@end

static void PlayRecord(NSString *rid) {
    NSString *dir = [RF_RECORDS stringByAppendingPathComponent:rid];
    NSData *data = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:@"record.json"]];
    NSDictionary *rec = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![rec isKindOfClass:NSDictionary.class]) { Log(@"play: can't read %@", rid); return; }
    if (!gSender) { Log(@"play: no touchscreen sender yet (touch the screen once)"); }
    if (!gPlayer) gPlayer = [RFPlayer new];
    [gPlayer playRecord:rec dir:dir];
}

#pragma mark - Recorder

static BOOL gRecording;
static uint64_t gRecStart;
static NSString *gRecApp, *gRecAppName;
static NSMutableDictionary<NSNumber *, NSMutableDictionary *> *gLive;   // finger identity -> stroke being drawn
static NSMutableArray<NSMutableDictionary *> *gStrokes;
static NSMutableSet<NSNumber *> *gShots;   // strokes whose screen was captured (saved in RF_PENDING as shot_<n>.jpg)
static dispatch_queue_t gShotQueue;
#define RF_PENDING RF_DIR @"/Pending"
static NSTimer *gGapTimer;
static double gLastActivity;

static void StopRecording(BOOL save);

static void StartRecording(void) {
    if (gRecording || gPlayer.running) return;
    gRecording = YES;
    gRecStart = 0;   // set by the first stroke, so the time before it isn't recorded
    gRecApp = gFrontApp; gRecAppName = gFrontName;
    gLive = [NSMutableDictionary dictionary];
    gStrokes = [NSMutableArray array];
    gShots = [NSMutableSet set];
    if (!gShotQueue) gShotQueue = dispatch_queue_create("Reflex.shots", DISPATCH_QUEUE_SERIAL);
    [NSFileManager.defaultManager removeItemAtPath:RF_PENDING error:nil];
    [NSFileManager.defaultManager createDirectoryAtPath:RF_PENDING withIntermediateDirectories:YES attributes:nil error:nil];
    gLastActivity = MachToSec(mach_absolute_time());
    ConsoleSetMode(1);
    Log(@"recording in %@", gRecApp);
    [gGapTimer invalidate];
    gGapTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) {
        if (!gRecording) { [t invalidate]; return; }
        double now = MachToSec(mach_absolute_time());
        if (gStrokes.count && MachToSec(mach_absolute_time() - gRecStart) > 600) StopRecording(YES);   // 10 min limit
        else if ([gSettings[@"recordMode"] intValue] == RFRecordTillGap && gStrokes.count && gLive.count == 0 &&
                 now - gLastActivity >= MAX(0.5, D(@"gapSeconds"))) StopRecording(YES);
    }];
}

static void RecordFinger(IOHIDEventRef f, uint64_t ts) {
    CFIndex ident = pEventGetInt(f, kDigIdentity);
    if (!ident) ident = pEventGetInt(f, kDigIndex) + 1000;
    BOOL touch = pEventGetInt(f, kDigTouch) != 0;
    double x = pEventGetFloat(f, kDigX), y = pEventGetFloat(f, kDigY);
    NSNumber *key = @(ident);
    NSMutableDictionary *s = gLive[key];
    if (touch && !s) {
        // a new stroke; left out if it starts on the console
        CGRect fixed = UIScreen.mainScreen.fixedCoordinateSpace.bounds;
        CGPoint p = CGPointMake(x * fixed.size.width, y * fixed.size.height);
        BOOL onConsole = CGRectContainsPoint(CGRectInset(ConsoleRectFixed(), -6, -6), p);
        if (!gRecStart && !onConsole) gRecStart = ts;
        s = [@{@"tsStart": @(ts), @"points": [NSMutableArray array], @"skip": @(onConsole)} mutableCopy];
        gLive[key] = s;
        if (!onConsole) {
            s[@"start"] = @(MachToSec(ts - gRecStart));
            s[@"n"] = @(gStrokes.count);
            [gStrokes addObject:s];
            if (S(@"captureImages")) {
                CGImageRef shot = CaptureScreen();
                if (shot) {
                    NSNumber *n = s[@"n"];
                    [gShots addObject:n];
                    dispatch_async(gShotQueue, ^{
                        NSData *jpg = UIImageJPEGRepresentation([UIImage imageWithCGImage:shot], 0.85);
                        NSString *path = [RF_PENDING stringByAppendingPathComponent:[NSString stringWithFormat:@"shot_%@.jpg", n]];
                        if (!jpg.length || ![jpg writeToFile:path atomically:YES]) Log(@"couldn't save the screen of stroke %@", n);
                        CGImageRelease(shot);
                    });
                }
            }
        }
    }
    if (!s) return;
    gLastActivity = MachToSec(ts);
    if (![s[@"skip"] boolValue]) {
        double dt = MachToSec(ts - [s[@"tsStart"] unsignedLongLongValue]);
        NSMutableArray *pts = s[@"points"];
        NSArray *last = pts.lastObject;
        // keep the first point, the last one, and moves of more than ~1 px
        if (!last || !touch || fabs([last[1] doubleValue] - x) > 0.0008 || fabs([last[2] doubleValue] - y) > 0.0005)
            [pts addObject:@[@(round(dt * 1000) / 1000), @(x), @(y)]];
    }
    if (!touch) [gLive removeObjectForKey:key];
}

static void StopRecording(BOOL save) {
    if (!gRecording) return;
    gRecording = NO;
    [gGapTimer invalidate]; gGapTimer = nil;
    NSArray *strokes = [gStrokes copy];
    NSSet *shots = [gShots copy];
    gStrokes = nil; gLive = nil; gShots = nil;
    ConsoleSetMode(0);
    if (!save || !strokes.count) { Log(@"recording ended, nothing saved"); return; }

    NSString *rid = NSUUID.UUID.UUIDString;
    NSString *dir = [RF_RECORDS stringByAppendingPathComponent:rid];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSInteger count = 1;
    for (NSDictionary *r in gRecords) if ([r[@"app"] isEqualToString:gRecApp]) count++;
    NSMutableArray *outStrokes = [NSMutableArray array];
    for (NSDictionary *s in strokes) {
        NSArray *pts = s[@"points"];
        if (!pts.count) continue;
        NSMutableDictionary *o = [@{@"start": @(round([s[@"start"] doubleValue] * 1000) / 1000), @"points": pts} mutableCopy];
        NSString *pending = [RF_PENDING stringByAppendingPathComponent:[NSString stringWithFormat:@"shot_%@.jpg", s[@"n"]]];
        if ([shots containsObject:s[@"n"]]) {
            if (gShotQueue) dispatch_sync(gShotQueue, ^{});   // wait until it's written
            NSString *name = [NSString stringWithFormat:@"shot_%lu.jpg", (unsigned long)outStrokes.count];
            if ([NSFileManager.defaultManager moveItemAtPath:pending toPath:[dir stringByAppendingPathComponent:name] error:nil]) {
                o[@"shot"] = name;
                // image condition prepared (off): a box around where the finger went down
                double x = [pts[0][1] doubleValue], y = [pts[0][2] doubleValue];
                CGRect fixed = UIScreen.mainScreen.fixedCoordinateSpace.bounds;
                double bw = 90.0 / fixed.size.width, bh = 90.0 / fixed.size.height;
                o[@"cond"] = @{@"on": @NO, @"rect": @[@(MAX(0, x - bw / 2)), @(MAX(0, y - bh / 2)), @(bw), @(bh)],
                               @"search": @NO, @"threshold": @0.9, @"timeout": @5, @"tapFound": @YES, @"fail": @(RFFailStop)};
            } else Log(@"stroke %@: no saved screen", s[@"n"]);
        }
        [outStrokes addObject:o];
    }
    CGRect fixed = UIScreen.mainScreen.fixedCoordinateSpace.bounds;
    NSDictionary *rec = @{
        @"version": @1, @"id": rid, @"label": [NSString stringWithFormat:@"Rec %ld", (long)count],
        @"app": gRecApp ?: RF_HOME_ID, @"appName": gRecAppName ?: @"", @"scope": @0, @"page": @(RFPageMain),
        @"repeat": @1, @"interval": @0, @"speed": @1.0, @"created": @((long long)NSDate.date.timeIntervalSince1970),
        @"screen": @[@(fixed.size.width), @(fixed.size.height)], @"strokes": outStrokes,
    };
    NSData *json = [NSJSONSerialization dataWithJSONObject:rec options:0 error:nil];
    [json writeToFile:[dir stringByAppendingPathComponent:@"record.json"] atomically:YES];
    Log(@"saved '%@' (%lu strokes) for %@", rec[@"label"], (unsigned long)outStrokes.count, gRecApp);
    LoadRecords();
    ConsoleSelectRecord(rid);
    ConsoleRefresh();
    notify_post(RF_NOTIFY_RECORDS);
    if (S(@"editAfterRecording")) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [UIApplication.sharedApplication openURL:[NSURL URLWithString:[@"reflex://record/" stringByAppendingString:rid]] options:@{} completionHandler:nil];
        });
    }
}

#pragma mark - HID callback

static void StopAll(NSString *why) {
    if (gPlayer.running && !gPlayer.stopRequested) { gPlayer.stopRequested = YES; Log(@"replay stopped: %@", why); }
    if (gRecording) { Log(@"recording stopped: %@", why); StopRecording(YES); }
}

static void HIDCallback(void *target, void *refcon, void *service, IOHIDEventRef event) {
    if (!event) return;
    uint32_t type = pEventGetType(event);
    if (type == kHIDTypeKeyboard) {
        if (!pEventGetInt(event, kKeyDown)) return;
        CFIndex page = pEventGetInt(event, kKeyUsagePage), usage = pEventGetInt(event, kKeyUsage);
        BOOL button = page == 0x0C && (usage == 0x30 || usage == 0x40 || usage == 0xE9 || usage == 0xEA);
        if (button && S(@"stopOnButton") && (gRecording || gPlayer.running))
            dispatch_async(dispatch_get_main_queue(), ^{ StopAll(@"hardware button"); });
        return;
    }
    if (type != kHIDTypeDigitizer) return;
    uint64_t ts = pEventGetTime(event);
    if (WasInjected(ts)) return;                       // our own replay
    if (!pEventGetInt(event, kDigDisplayIntegrated) && pEventGetChildren(event) == NULL) return;
    uint64_t sender = pEventGetSender(event);
    if (sender && sender != gSender) {
        gSender = sender;
        Log(@"touchscreen sender 0x%llx", sender);
    }
    if (gPlayer.running) {
        if (S(@"stopOnTouch")) dispatch_async(dispatch_get_main_queue(), ^{ StopAll(@"touch"); });
        return;
    }
    if (!gRecording) return;
    CFArrayRef kids = pEventGetChildren(event);
    if (kids && CFArrayGetCount(kids)) {
        for (CFIndex i = 0; i < CFArrayGetCount(kids); i++) {
            IOHIDEventRef c = (IOHIDEventRef)CFArrayGetValueAtIndex(kids, i);
            if (pEventGetType(c) == kHIDTypeDigitizer) RecordFinger(c, ts);
        }
    } else if (pEventGetInt(event, kDigType) == kTransducerFinger) RecordFinger(event, ts);
}

static void StartHID(void) {
    if (!LoadHID()) { Log(@"IOHID functions missing: recording/replay unavailable"); return; }
    gClient = pClientCreate(kCFAllocatorDefault);
    if (!gClient) { Log(@"IOHIDEventSystemClientCreate failed"); return; }
    pClientSchedule(gClient, CFRunLoopGetMain(), kCFRunLoopDefaultMode);
    pClientRegister(gClient, HIDCallback, NULL, NULL);
    Log(@"HID client ready");
}

#pragma mark - Console

@interface RFConsoleWindow : UIWindow
@end
@implementation RFConsoleWindow
- (BOOL)_canBecomeKeyWindow { return NO; }
- (BOOL)_ignoresHitTest { return NO; }
@end

@interface RFConsoleController : UIViewController
@property (nonatomic, strong) UIView *upper, *lower;
@property (nonatomic, strong) UILabel *label, *pageLabel, *countLabel, *action;
@property (nonatomic) int mode;     // 0 idle, 1 recording, 2 playing
@property (nonatomic) NSInteger page;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *selected;   // app -> record id ("rec" = new recording)
@property (nonatomic, copy) NSArray<NSDictionary *> *items;
@property (nonatomic) NSInteger index;
@end

static RFConsoleWindow *gWindow;
static RFConsoleController *gConsole;

@implementation RFConsoleController
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }

- (UILabel *)labelWithSize:(CGFloat)size weight:(UIFontWeight)w {
    UILabel *l = [UILabel new];
    l.font = [UIFont systemFontOfSize:size weight:w];
    l.textColor = UIColor.whiteColor;
    l.textAlignment = NSTextAlignmentCenter;
    l.adjustsFontSizeToFitWidth = YES;
    l.minimumScaleFactor = 0.6;
    return l;
}
- (UIView *)panel {
    UIView *v = [UIView new];
    v.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.82];
    v.layer.cornerRadius = 12;
    v.layer.cornerCurve = kCACornerCurveContinuous;
    v.layer.borderWidth = 1;
    v.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    v.clipsToBounds = YES;
    return v;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    self.selected = [NSMutableDictionary dictionary];
    NSDictionary *st = [NSDictionary dictionaryWithContentsOfFile:RF_STATE];
    if ([st[@"selected"] isKindOfClass:NSDictionary.class]) [self.selected addEntriesFromDictionary:st[@"selected"]];
    self.page = [st[@"page"] integerValue];

    self.upper = [self panel];
    self.lower = [self panel];
    [self.view addSubview:self.upper];
    [self.view addSubview:self.lower];
    self.label = [self labelWithSize:11 weight:UIFontWeightSemibold];
    self.label.numberOfLines = 2;
    self.pageLabel = [self labelWithSize:8 weight:UIFontWeightBold];
    self.pageLabel.textColor = [UIColor colorWithRed:0.45 green:0.8 blue:1 alpha:1];
    self.countLabel = [self labelWithSize:8 weight:UIFontWeightMedium];
    self.countLabel.textColor = [UIColor colorWithWhite:1 alpha:0.6];
    self.action = [self labelWithSize:26 weight:UIFontWeightBold];
    [self.upper addSubview:self.label];
    [self.upper addSubview:self.pageLabel];
    [self.upper addSubview:self.countLabel];
    [self.lower addSubview:self.action];

    // upper: choose the record. tap / flick right or left = next, flick up or down = previous, double tap = next page
    UITapGestureRecognizer *dbl = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(nextPage)];
    dbl.numberOfTapsRequired = 2;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(next)];
    [tap requireGestureRecognizerToFail:dbl];
    [self.upper addGestureRecognizer:dbl];
    [self.upper addGestureRecognizer:tap];
    for (NSNumber *dir in @[@(UISwipeGestureRecognizerDirectionLeft), @(UISwipeGestureRecognizerDirectionRight),
                            @(UISwipeGestureRecognizerDirectionUp), @(UISwipeGestureRecognizerDirectionDown)]) {
        BOOL horizontal = dir.integerValue == UISwipeGestureRecognizerDirectionLeft || dir.integerValue == UISwipeGestureRecognizerDirectionRight;
        UISwipeGestureRecognizer *sw = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:horizontal ? @selector(next) : @selector(previous)];
        sw.direction = dir.integerValue;
        [self.upper addGestureRecognizer:sw];
    }
    UILongPressGestureRecognizer *edit = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(openEditor:)];
    edit.minimumPressDuration = 0.6;
    [self.upper addGestureRecognizer:edit];
    // lower: start / stop; drag to move the console
    [self.lower addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(act)]];
    [self.lower addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(move:)]];
}

- (CGSize)consoleSize {
    double s = MIN(1.6, MAX(0.6, D(@"consoleScale") ?: 1));
    return CGSizeMake(round(68 * s), round(110 * s));
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize sz = self.view.bounds.size;
    CGFloat gap = 4, upperH = round((sz.height - gap) * 0.45);
    self.upper.frame = CGRectMake(0, 0, sz.width, upperH);
    self.lower.frame = CGRectMake(0, upperH + gap, sz.width, sz.height - upperH - gap);
    self.label.frame = CGRectInset(self.upper.bounds, 4, 9);
    self.pageLabel.frame = CGRectMake(5, 2, sz.width / 2, 10);
    self.pageLabel.textAlignment = NSTextAlignmentLeft;
    self.countLabel.frame = CGRectMake(sz.width / 2 - 5, 2, sz.width / 2, 10);
    self.countLabel.textAlignment = NSTextAlignmentRight;
    self.action.frame = self.lower.bounds;
    self.action.font = [UIFont systemFontOfSize:round(self.lower.bounds.size.height * 0.42) weight:UIFontWeightBold];
}

- (void)saveState {
    NSMutableDictionary *st = [[NSDictionary dictionaryWithContentsOfFile:RF_STATE] mutableCopy] ?: [NSMutableDictionary dictionary];
    st[@"selected"] = self.selected;
    st[@"page"] = @(self.page);
    if (gWindow) st[@"origin"] = @[@(gWindow.frame.origin.x), @(gWindow.frame.origin.y)];
    [st writeToFile:RF_STATE atomically:YES];
}

// Records shown here: this app's (or "all apps" ones) on the current page, then "new recording".
- (void)reload {
    NSMutableArray *items = [NSMutableArray array];
    for (NSDictionary *r in gRecords) {
        BOOL mine = [r[@"app"] isEqualToString:gFrontApp] || [r[@"scope"] intValue] == 1;
        if (mine && [r[@"page"] integerValue] == self.page) [items addObject:r];
    }
    [items addObject:@{@"id": @"rec", @"label": @"New\nRecording"}];
    self.items = items;
    NSString *sel = self.selected[gFrontApp];
    self.index = 0;
    for (NSInteger i = 0; i < (NSInteger)items.count; i++) if ([items[i][@"id"] isEqualToString:sel]) self.index = i;
    [self render];
}
- (void)render {
    NSDictionary *it = self.index < (NSInteger)self.items.count ? self.items[self.index] : nil;
    BOOL rec = [it[@"id"] isEqualToString:@"rec"];
    self.label.text = it[@"label"] ?: @"";
    self.pageLabel.text = RFPageName(self.page).uppercaseString;
    self.countLabel.text = self.items.count > 1 ? [NSString stringWithFormat:@"%ld/%lu", (long)self.index + 1, (unsigned long)self.items.count - 1] : @"";
    if (self.mode == 1) {
        self.label.text = @"Recording…";
        self.action.text = @"■";
        self.action.textColor = [UIColor colorWithRed:1 green:0.3 blue:0.3 alpha:1];
    } else if (self.mode == 2) {
        self.action.text = @"■";
        self.action.textColor = UIColor.whiteColor;
    } else {
        self.action.text = rec ? @"●" : @"▶";
        self.action.textColor = rec ? [UIColor colorWithRed:1 green:0.3 blue:0.3 alpha:1] : UIColor.whiteColor;
    }
}
- (void)step:(NSInteger)d {
    if (self.mode || !self.items.count) return;
    self.index = (self.index + d + (NSInteger)self.items.count) % (NSInteger)self.items.count;
    self.selected[gFrontApp] = self.items[self.index][@"id"];
    [self saveState];
    [self render];
}
- (void)next { [self step:1]; }
- (void)previous { [self step:-1]; }
- (void)nextPage {
    if (self.mode) return;
    self.page = (self.page + 1) % 3;
    [self saveState];
    [self reload];
}
- (void)act {
    if (self.mode == 1) { StopRecording(YES); return; }
    if (self.mode == 2) { gPlayer.stopRequested = YES; return; }
    NSDictionary *it = self.index < (NSInteger)self.items.count ? self.items[self.index] : nil;
    if (!it) return;
    if ([it[@"id"] isEqualToString:@"rec"]) StartRecording();
    else PlayRecord(it[@"id"]);
}
- (void)openEditor:(UILongPressGestureRecognizer *)g {
    if (g.state != UIGestureRecognizerStateBegan || self.mode) return;
    NSDictionary *it = self.index < (NSInteger)self.items.count ? self.items[self.index] : nil;
    NSString *url = [it[@"id"] isEqualToString:@"rec"] || !it ? @"reflex://" : [@"reflex://record/" stringByAppendingString:it[@"id"]];
    [UIApplication.sharedApplication openURL:[NSURL URLWithString:url] options:@{} completionHandler:nil];
}
- (void)move:(UIPanGestureRecognizer *)g {
    if (!gWindow) return;
    CGPoint d = [g translationInView:nil];
    [g setTranslation:CGPointZero inView:nil];
    CGRect f = gWindow.frame;
    CGRect screen = UIScreen.mainScreen.bounds;
    f.origin.x = MIN(MAX(0, f.origin.x + d.x), screen.size.width - f.size.width);
    f.origin.y = MIN(MAX(0, f.origin.y + d.y), screen.size.height - f.size.height);
    gWindow.frame = f;
    if (g.state == UIGestureRecognizerStateEnded) [self saveState];
}
@end

static CGRect ConsoleRectFixed(void) {
    if (!gWindow || gWindow.hidden) return CGRectNull;
    return [gWindow convertRect:gWindow.bounds toCoordinateSpace:UIScreen.mainScreen.fixedCoordinateSpace];
}

static BOOL IsLocked(void) {
    id m = [objc_getClass("SBLockScreenManager") respondsToSelector:@selector(sharedInstance)] ? [objc_getClass("SBLockScreenManager") performSelector:@selector(sharedInstance)] : nil;
    SEL sel = NSSelectorFromString(@"isUILocked");
    return m && [m respondsToSelector:sel] && ((BOOL (*)(id, SEL))objc_msgSend)(m, sel);
}

static void CreateConsole(void) {
    if (gWindow) return;
    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class] && ((UIWindowScene *)s).screen == UIScreen.mainScreen) { scene = (UIWindowScene *)s; break; }
    gWindow = scene ? [[RFConsoleWindow alloc] initWithWindowScene:scene] : [[RFConsoleWindow alloc] initWithFrame:CGRectZero];
    gConsole = [RFConsoleController new];
    gWindow.rootViewController = gConsole;
    gWindow.windowLevel = UIWindowLevelStatusBar + 50;
    gWindow.backgroundColor = UIColor.clearColor;
    CGSize sz = [gConsole consoleSize];
    CGRect screen = UIScreen.mainScreen.bounds;
    NSArray *o = [NSDictionary dictionaryWithContentsOfFile:RF_STATE][@"origin"];
    CGPoint origin = o.count == 2 ? CGPointMake([o[0] doubleValue], [o[1] doubleValue]) : CGPointMake(screen.size.width - sz.width - 8, screen.size.height * 0.45);
    origin.x = MIN(MAX(0, origin.x), screen.size.width - sz.width);
    origin.y = MIN(MAX(0, origin.y), screen.size.height - sz.height);
    gWindow.frame = (CGRect){origin, sz};
    gWindow.hidden = YES;
    Log(@"console created (scene %@)", scene ? @"yes" : @"no");
}

static void ConsoleRefresh(void) {
    if (!gWindow) return;
    CGSize sz = [gConsole consoleSize];
    if (!CGSizeEqualToSize(gWindow.frame.size, sz)) { CGRect f = gWindow.frame; f.size = sz; gWindow.frame = f; }
    gWindow.alpha = MIN(1, MAX(0.2, D(@"consoleAlpha") ?: 0.75));
    [gConsole reload];
    BOOL busy = gRecording || gPlayer.running;
    int mode = [gSettings[@"consoleMode"] intValue];
    BOOL restricted = [gSettings[@"restricted"] containsObject:gFrontApp] || [gFrontApp isEqualToString:RF_APP_ID];
    BOOL hasRecords = gConsole.items.count > 1;
    for (NSDictionary *r in gRecords) if ([r[@"app"] isEqualToString:gFrontApp] || [r[@"scope"] intValue] == 1) hasRecords = YES;
    BOOL show = S(@"enabled") && S(@"consoleVisible") && !IsLocked() && !restricted && mode != RFConsoleHidden && (mode == RFConsoleAlways || hasRecords);
    gWindow.hidden = !(show || busy);
}
static void ConsoleSetMode(int mode) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ ConsoleSetMode(mode); }); return; }
    gConsole.mode = mode;
    [gConsole render];
    ConsoleRefresh();
}
static void ConsoleSelectRecord(NSString *rid) {
    if (!gConsole || !rid) return;
    gConsole.selected[gRecApp ?: gFrontApp] = rid;
    gConsole.page = RFPageMain;
    [gConsole saveState];
}

#pragma mark - SpringBoard hooks

static void SettingsChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{ gSettings = RFLoadSettings(); ConsoleRefresh(); });
}
static void RecordsChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_async(dispatch_get_main_queue(), ^{ [gShotCache removeAllObjects]; LoadRecords(); ConsoleRefresh(); });
}
static void LockChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef u) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (IsLocked()) StopAll(@"locked");
        ConsoleRefresh();
    });
}

static void (*orig_frontDisplayDidChange)(id, SEL, id);
static void new_frontDisplayDidChange(id self, SEL _cmd, id display) {
    orig_frontDisplayDidChange(self, _cmd, display);
    NSString *bid = [display respondsToSelector:@selector(bundleIdentifier)] ? [display performSelector:@selector(bundleIdentifier)] : nil;
    NSString *name = [display respondsToSelector:@selector(displayName)] ? [display performSelector:@selector(displayName)] : nil;
    NSString *app = bid.length ? bid : RF_HOME_ID;
    if (![app isEqualToString:gFrontApp] && !gPlayer.running) {
        if (gRecording) { /* switching apps while recording is fine: the recording keeps its first app */ }
        gFrontApp = app;
        gFrontName = name.length ? name : (bid.length ? bid : @"Home Screen");
        ConsoleRefresh();
    }
}

static void (*orig_didFinishLaunching)(id, SEL, id);
static void new_didFinishLaunching(id self, SEL _cmd, id app) {
    orig_didFinishLaunching(self, _cmd, app);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        StartHID();
        CreateConsole();
        ConsoleRefresh();
    });
}

__attribute__((constructor)) static void ReflexInit(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
        [NSFileManager.defaultManager createDirectoryAtPath:RF_RECORDS withIntermediateDirectories:YES attributes:nil error:nil];
        gLog = [NSMutableString string];
        Log(@"Reflex %s | iOS %@", RF_VERSION, UIDevice.currentDevice.systemVersion);
        gSettings = RFLoadSettings();
        LoadRecords();
        Class sb = objc_getClass("SpringBoard");
        if (class_getInstanceMethod(sb, @selector(applicationDidFinishLaunching:)))
            MSHookMessageEx(sb, @selector(applicationDidFinishLaunching:), (IMP)new_didFinishLaunching, (IMP *)&orig_didFinishLaunching);
        else Log(@"MISSING -[SpringBoard applicationDidFinishLaunching:]");
        SEL front = NSSelectorFromString(@"frontDisplayDidChange:");
        if (class_getInstanceMethod(sb, front)) MSHookMessageEx(sb, front, (IMP)new_frontDisplayDidChange, (IMP *)&orig_frontDisplayDidChange);
        else Log(@"MISSING -[SpringBoard frontDisplayDidChange:]");
        CFNotificationCenterRef dn = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(dn, NULL, SettingsChanged, CFSTR(RF_NOTIFY_SETTINGS), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(dn, NULL, RecordsChanged, CFSTR(RF_NOTIFY_RECORDS), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(dn, NULL, LockChanged, CFSTR("com.apple.springboard.lockstate"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}
