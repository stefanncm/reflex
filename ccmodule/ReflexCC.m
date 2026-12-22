// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
//
// Control Center toggle: shows or hides the Reflex console.
// Third-party Control Center modules need CCSupport (by opa334, a dependency of Reflex); add it in
// Settings > Control Center once installed. The class is made at runtime as a subclass of
// CCUIToggleModule, so the build doesn't need ControlCenterUIKit's headers.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <notify.h>
#import "../tweak/RFShared.h"

static BOOL ConsoleOn(void) { return [RFLoadSettings()[@"consoleVisible"] boolValue]; }

static UIImage *RF_iconGlyph(id self, SEL _cmd) {
    UIImageSymbolConfiguration *c = [UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightSemibold];
    return [UIImage systemImageNamed:@"hand.tap.fill" withConfiguration:c];
}
static UIColor *RF_selectedColor(id self, SEL _cmd) { return [UIColor colorWithRed:0.16 green:0.52 blue:1.0 alpha:1]; }
static BOOL RF_isSelected(id self, SEL _cmd) { return ConsoleOn(); }
static void RF_setSelected(id self, SEL _cmd, BOOL on) {
    NSMutableDictionary *s = [[NSDictionary dictionaryWithContentsOfFile:RF_SETTINGS] mutableCopy] ?: [NSMutableDictionary dictionary];
    s[@"consoleVisible"] = @(on);
    if (on) s[@"enabled"] = @YES;
    [NSFileManager.defaultManager createDirectoryAtPath:RF_DIR withIntermediateDirectories:YES attributes:nil error:nil];
    [s writeToFile:RF_SETTINGS atomically:YES];
    notify_post(RF_NOTIFY_SETTINGS);
    SEL refresh = NSSelectorFromString(@"refreshState");
    if ([self respondsToSelector:refresh]) ((void (*)(id, SEL))objc_msgSend)(self, refresh);
}

__attribute__((constructor)) static void ReflexCCInit(void) {
    Class base = objc_getClass("CCUIToggleModule");
    if (!base || objc_getClass("ReflexCCModule")) return;
    Class c = objc_allocateClassPair(base, "ReflexCCModule", 0);
    class_addMethod(c, NSSelectorFromString(@"iconGlyph"), (IMP)RF_iconGlyph, "@@:");
    class_addMethod(c, NSSelectorFromString(@"selectedIconGlyph"), (IMP)RF_iconGlyph, "@@:");
    class_addMethod(c, NSSelectorFromString(@"selectedColor"), (IMP)RF_selectedColor, "@@:");
    class_addMethod(c, NSSelectorFromString(@"isSelected"), (IMP)RF_isSelected, "c@:");
    class_addMethod(c, NSSelectorFromString(@"setSelected:"), (IMP)RF_setSelected, "v@:c");
    objc_registerClassPair(c);
}
