// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
#import <UIKit/UIKit.h>

@interface RFRecordsController : UITableViewController
- (void)reload;
- (void)openRecord:(NSString *)rid;
- (void)importURL:(NSURL *)url;
@end
