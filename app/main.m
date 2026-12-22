// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
#import <UIKit/UIKit.h>
#import "RFUI.h"
#import "RFStore.h"

@interface RFAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) RFRecordsController *home;
@end

@implementation RFAppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    // opening Reflex turns the console on, so you can go straight to your app or game
    NSMutableDictionary *st = [RFStore settings];
    if (![st[@"consoleVisible"] boolValue] || ![st[@"enabled"] boolValue]) { st[@"consoleVisible"] = @YES; st[@"enabled"] = @YES; [RFStore saveSettings:st]; }
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.home = [RFRecordsController new];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:self.home];
    nav.navigationBar.prefersLargeTitles = YES;
    self.window.rootViewController = nav;
    self.window.tintColor = [UIColor colorWithRed:0.16 green:0.52 blue:1.0 alpha:1];
    [self.window makeKeyAndVisible];
    NSURL *url = options[UIApplicationLaunchOptionsURLKey];
    if (url) dispatch_async(dispatch_get_main_queue(), ^{ [self handle:url]; });
    return YES;
}
- (void)handle:(NSURL *)url {
    if (url.isFileURL) { [self.home importURL:url]; return; }
    // reflex://record/<id>
    if ([url.host isEqualToString:@"record"] && url.pathComponents.count > 1) [self.home openRecord:url.pathComponents[1]];
}
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    [self handle:url];
    return YES;
}
@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(RFAppDelegate.class));
    }
}
