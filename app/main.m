// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
#import <UIKit/UIKit.h>
#import "RFUI.h"
#import "RFStore.h"

// Back buttons show only the arrow.
@interface RFNav : UINavigationController
@end
@implementation RFNav
- (void)pushViewController:(UIViewController *)vc animated:(BOOL)animated {
    self.topViewController.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    [super pushViewController:vc animated:animated];
}
@end

@interface RFAppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) RFRecordsController *home;
@end

@implementation RFAppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    // the console is shown only by the Show Console switch or the Control Center button
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.home = [RFRecordsController new];
    UINavigationController *nav = [[RFNav alloc] initWithRootViewController:self.home];
    nav.navigationBar.prefersLargeTitles = YES;
    self.window.rootViewController = nav;
    self.window.tintColor = [UIColor colorWithRed:0.16 green:0.52 blue:1.0 alpha:1];
    [self.window makeKeyAndVisible];
    RFApplyTheme();
    NSURL *url = options[UIApplicationLaunchOptionsURLKey];
    if (url) dispatch_async(dispatch_get_main_queue(), ^{ [self handle:url]; });
    return YES;
}
- (void)handle:(NSURL *)url {
    if (url.isFileURL) { [self.home importURL:url]; return; }
    // reflex://record/<id>
    if ([url.host isEqualToString:@"record"] && url.pathComponents.count > 1) [self.home openRecord:url.pathComponents[1]];
    // reflex://script/<id>: the script's items (press and hold on the console)
    if ([url.host isEqualToString:@"script"] && url.pathComponents.count > 1) [self.home openScript:url.pathComponents[1]];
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
