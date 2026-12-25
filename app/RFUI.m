#import <objc/runtime.h>
#import <objc/message.h>
// Reflex - Copyright (C) 2026 stefanncm
// Licensed under the GNU General Public License v3.0 or later. See LICENSE.
//
// The Reflex app: like FRep's launcher. Records list (Manage Traces), record editor (label, app, page,
// repeat, speed, waits), touch editor (move, timing, image condition), settings, restricted apps.
#import "RFUI.h"
#import "RFStore.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static UIColor *RFTint(void) { return [UIColor colorWithRed:0.16 green:0.52 blue:1.0 alpha:1]; }

static void Alert(UIViewController *vc, NSString *title, NSString *msg) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:title message:msg preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [vc presentViewController:a animated:YES completion:nil];
}

static NSString *Secs(double s) {
    if (s < 10) return [NSString stringWithFormat:@"%.2f s", s];
    if (s < 60) return [NSString stringWithFormat:@"%.1f s", s];
    return [NSString stringWithFormat:@"%d:%02d", (int)s / 60, (int)s % 60];
}

// a straight swipe from (x0, y0) to (x1, y1) in 0..1 of the screen, sampled at 60 per second
static NSMutableArray *RFSwipePoints(double x0, double y0, double x1, double y1, double dur) {
    dur = MAX(0.05, dur);
    int n = MAX(2, (int)ceil(dur * 60) + 1);
    NSMutableArray *pts = [NSMutableArray array];
    for (int i = 0; i < n; i++) {
        double t = (double)i / (n - 1);
        [pts addObject:@[@(round(t * dur * 1000) / 1000), @(x0 + (x1 - x0) * t), @(y0 + (y1 - y0) * t)]];
    }
    return pts;
}

#pragma mark - Form cells

// A cell whose control calls back with the new value.
@interface RFFormCell : UITableViewCell
@property (nonatomic, copy) void (^onChange)(id value);
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, copy) NSString *(^format)(double v);
@end
@implementation RFFormCell
- (void)switched:(UISwitch *)s { if (self.onChange) self.onChange(@(s.on)); }
- (void)segmented:(UISegmentedControl *)s { if (self.onChange) self.onChange(@(s.selectedSegmentIndex)); }
- (void)stepped:(UIStepper *)s {
    self.valueLabel.text = self.format ? self.format(s.value) : [NSString stringWithFormat:@"%g", s.value];
    [self.valueLabel sizeToFit];
    if (self.onChange) self.onChange(@(s.value));
}
- (void)slid:(UISlider *)s {
    self.valueLabel.text = self.format ? self.format(s.value) : [NSString stringWithFormat:@"%.2f", s.value];
    if (self.onChange) self.onChange(@(s.value));
}
- (void)slideEnded:(UISlider *)s { if (self.onChange) self.onChange(@(s.value)); }
- (void)edited:(UITextField *)t { if (self.onChange) self.onChange(t.text ?: @""); }
@end

static RFFormCell *SwitchCell(NSString *title, BOOL on, void (^change)(BOOL)) {
    RFFormCell *c = [[RFFormCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.textLabel.text = title;
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    UISwitch *s = [UISwitch new];
    s.on = on;
    s.onTintColor = RFTint();
    [s addTarget:c action:@selector(switched:) forControlEvents:UIControlEventValueChanged];
    c.accessoryView = s;
    c.onChange = ^(id v) { change([v boolValue]); };
    return c;
}

static RFFormCell *SegmentCell(NSArray<NSString *> *items, NSInteger selected, void (^change)(NSInteger)) {
    RFFormCell *c = [[RFFormCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    UISegmentedControl *s = [[UISegmentedControl alloc] initWithItems:items];
    s.selectedSegmentIndex = selected;
    [s addTarget:c action:@selector(segmented:) forControlEvents:UIControlEventValueChanged];
    s.translatesAutoresizingMaskIntoConstraints = NO;
    [c.contentView addSubview:s];
    [NSLayoutConstraint activateConstraints:@[
        [s.leadingAnchor constraintEqualToAnchor:c.contentView.layoutMarginsGuide.leadingAnchor],
        [s.trailingAnchor constraintEqualToAnchor:c.contentView.layoutMarginsGuide.trailingAnchor],
        [s.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:8],
        [s.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-8],
    ]];
    c.onChange = ^(id v) { change([v integerValue]); };
    return c;
}

static RFFormCell *StepperCell(NSString *title, double value, double min, double max, double step,
                               NSString *(^format)(double), void (^change)(double)) {
    RFFormCell *c = [[RFFormCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    c.textLabel.text = title;
    c.format = format;
    UIStepper *s = [UIStepper new];
    s.minimumValue = min; s.maximumValue = max; s.stepValue = step; s.value = value;
    [s addTarget:c action:@selector(stepped:) forControlEvents:UIControlEventValueChanged];
    UILabel *l = [UILabel new];
    l.text = format ? format(value) : [NSString stringWithFormat:@"%g", value];
    l.textColor = UIColor.secondaryLabelColor;
    l.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular];
    l.textAlignment = NSTextAlignmentRight;
    c.valueLabel = l;
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[l, s]];
    row.spacing = 10;
    row.alignment = UIStackViewAlignmentCenter;
    [l.widthAnchor constraintGreaterThanOrEqualToConstant:64].active = YES;
    row.frame = CGRectMake(0, 0, 64 + 10 + 94, 32);
    c.accessoryView = row;
    c.onChange = ^(id v) { change([v doubleValue]); };
    return c;
}

static RFFormCell *SliderCell(NSString *title, double value, double min, double max,
                              NSString *(^format)(double), void (^change)(double)) {
    RFFormCell *c = [[RFFormCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    c.format = format;
    UILabel *t = [UILabel new];
    t.text = title;
    UILabel *v = [UILabel new];
    v.text = format ? format(value) : [NSString stringWithFormat:@"%.2f", value];
    v.textColor = UIColor.secondaryLabelColor;
    v.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular];
    c.valueLabel = v;
    UISlider *s = [UISlider new];
    s.minimumValue = min; s.maximumValue = max; s.value = value;
    s.minimumTrackTintColor = RFTint();
    s.continuous = YES;
    [s addTarget:c action:@selector(slid:) forControlEvents:UIControlEventValueChanged];
    UIStackView *top = [[UIStackView alloc] initWithArrangedSubviews:@[t, v]];
    UIStackView *all = [[UIStackView alloc] initWithArrangedSubviews:@[top, s]];
    all.axis = UILayoutConstraintAxisVertical;
    all.spacing = 6;
    all.translatesAutoresizingMaskIntoConstraints = NO;
    [c.contentView addSubview:all];
    [NSLayoutConstraint activateConstraints:@[
        [all.leadingAnchor constraintEqualToAnchor:c.contentView.layoutMarginsGuide.leadingAnchor],
        [all.trailingAnchor constraintEqualToAnchor:c.contentView.layoutMarginsGuide.trailingAnchor],
        [all.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:10],
        [all.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-10],
    ]];
    c.onChange = ^(id val) { change([val doubleValue]); };
    return c;
}

static RFFormCell *TextCell(NSString *placeholder, NSString *text, void (^change)(NSString *)) {
    RFFormCell *c = [[RFFormCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    UITextField *f = [UITextField new];
    f.placeholder = placeholder;
    f.text = text;
    f.clearButtonMode = UITextFieldViewModeWhileEditing;
    f.returnKeyType = UIReturnKeyDone;
    [f addTarget:c action:@selector(edited:) forControlEvents:UIControlEventEditingChanged];
    [f addTarget:f action:@selector(resignFirstResponder) forControlEvents:UIControlEventEditingDidEndOnExit];
    f.translatesAutoresizingMaskIntoConstraints = NO;
    [c.contentView addSubview:f];
    [NSLayoutConstraint activateConstraints:@[
        [f.leadingAnchor constraintEqualToAnchor:c.contentView.layoutMarginsGuide.leadingAnchor],
        [f.trailingAnchor constraintEqualToAnchor:c.contentView.layoutMarginsGuide.trailingAnchor],
        [f.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:11],
        [f.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-11],
    ]];
    c.onChange = ^(id v) { change(v); };
    return c;
}

// a title with a number field on the right
static RFFormCell *NumberCell(NSString *title, double value, NSString *unit, void (^change)(double)) {
    RFFormCell *c = [[RFFormCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.selectionStyle = UITableViewCellSelectionStyleNone;
    c.textLabel.text = title;
    UITextField *f = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 110, 32)];
    f.text = [NSString stringWithFormat:@"%g", round(value * 100) / 100];
    f.textAlignment = NSTextAlignmentRight;
    f.keyboardType = UIKeyboardTypeDecimalPad;
    f.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightRegular];
    f.textColor = RFTint();
    f.borderStyle = UITextBorderStyleRoundedRect;
    UILabel *u = [UILabel new];
    u.text = unit;
    u.font = [UIFont systemFontOfSize:13];
    u.textColor = UIColor.secondaryLabelColor;
    [u sizeToFit];
    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:unit.length ? @[f, u] : @[f]];
    row.spacing = 6;
    row.alignment = UIStackViewAlignmentCenter;
    row.frame = CGRectMake(0, 0, 110 + (unit.length ? u.bounds.size.width + 6 : 0), 32);
    [f.widthAnchor constraintEqualToConstant:110].active = YES;
    c.accessoryView = row;
    [f addTarget:c action:@selector(edited:) forControlEvents:UIControlEventEditingDidEnd];
    c.onChange = ^(id v) { change([[v stringByReplacingOccurrencesOfString:@"," withString:@"."] doubleValue]); };
    return c;
}

static UITableViewCell *ValueCell(NSString *title, NSString *value, BOOL disclosure) {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    c.textLabel.text = title;
    c.detailTextLabel.text = value;
    if (disclosure) c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}

static UITableViewCell *ButtonCell(NSString *title, BOOL destructive) {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.textLabel.text = title;
    c.textLabel.textColor = destructive ? UIColor.systemRedColor : RFTint();
    return c;
}

#pragma mark - Form controller base

// A grouped table built from sections of rows; each row is a cell plus an optional tap action.
@interface RFRow : NSObject
@property (nonatomic, strong) UITableViewCell *cell;
@property (nonatomic, copy) void (^tap)(void);
@end
@implementation RFRow
@end
@interface RFSection : NSObject
@property (nonatomic, copy) NSString *header, *footer;
@property (nonatomic, strong) NSMutableArray<RFRow *> *rows;
@end
@implementation RFSection
@end

static __weak UIView *gTappedRow;   // the form row tapped last (popup menus open from it)
@interface RFFormController : UITableViewController
@property (nonatomic, strong) NSMutableArray<RFSection *> *sections;
- (void)build;   // subclasses: fill sections
- (RFSection *)section:(NSString *)header footer:(NSString *)footer;
- (void)add:(UITableViewCell *)cell to:(RFSection *)s tap:(void (^)(void))tap;
- (void)rebuild;
@end

@implementation RFFormController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self rebuild];
}
- (void)build {}
- (void)rebuild {
    self.sections = [NSMutableArray array];
    [self build];
    [self.tableView reloadData];
}
- (RFSection *)section:(NSString *)header footer:(NSString *)footer {
    RFSection *s = [RFSection new];
    s.header = header; s.footer = footer;
    s.rows = [NSMutableArray array];
    [self.sections addObject:s];
    return s;
}
- (void)add:(UITableViewCell *)cell to:(RFSection *)s tap:(void (^)(void))tap {
    RFRow *r = [RFRow new];
    r.cell = cell; r.tap = tap;
    if (!tap && cell.selectionStyle != UITableViewCellSelectionStyleNone && !cell.accessoryView) cell.selectionStyle = UITableViewCellSelectionStyleNone;
    [s.rows addObject:r];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return (NSInteger)self.sections.count; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)self.sections[s].rows.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip { return self.sections[ip.section].rows[ip.row].cell; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return self.sections[s].header; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return self.sections[s].footer; }
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    gTappedRow = [t cellForRowAtIndexPath:ip];
    [t deselectRowAtIndexPath:ip animated:YES];
    void (^tap)(void) = self.sections[ip.section].rows[ip.row].tap;
    if (tap) tap();
}
@end

#pragma mark - App picker

@interface RFAppPicker : UITableViewController <UISearchResultsUpdating>
@property (nonatomic, copy) NSArray<NSDictionary *> *apps, *shown;
@property (nonatomic, strong) NSMutableSet<NSString *> *chosen;
@property (nonatomic) BOOL multiple;
@property (nonatomic, copy) void (^done)(NSArray<NSString *> *ids);
@end

@implementation RFAppPicker
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.apps = [RFStore installedApps];
    self.shown = self.apps;
    UISearchController *sc = [[UISearchController alloc] initWithSearchResultsController:nil];
    sc.searchResultsUpdater = self;
    sc.obscuresBackgroundDuringPresentation = NO;
    self.navigationItem.searchController = sc;
    self.navigationItem.hidesSearchBarWhenScrolling = NO;
}
- (void)updateSearchResultsForSearchController:(UISearchController *)sc {
    NSString *q = sc.searchBar.text;
    self.shown = q.length ? [self.apps filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"name CONTAINS[cd] %@ OR id CONTAINS[cd] %@", q, q]] : self.apps;
    [self.tableView reloadData];
}
- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.multiple && self.done) self.done(self.chosen.allObjects);
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)self.shown.count; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"app"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"app"];
    NSDictionary *a = self.shown[ip.row];
    UIListContentConfiguration *cfg = [UIListContentConfiguration subtitleCellConfiguration];
    cfg.text = a[@"name"];
    cfg.secondaryText = a[@"id"];
    cfg.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    cfg.image = [RFStore iconFor:a[@"id"]];
    cfg.imageProperties.maximumSize = CGSizeMake(30, 30);
    cfg.imageProperties.cornerRadius = 7;
    c.contentConfiguration = cfg;
    c.accessoryType = [self.chosen containsObject:a[@"id"]] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    NSString *bid = self.shown[ip.row][@"id"];
    if (self.multiple) {
        if ([self.chosen containsObject:bid]) [self.chosen removeObject:bid]; else [self.chosen addObject:bid];
        [t reloadRowsAtIndexPaths:@[ip] withRowAnimation:UITableViewRowAnimationNone];
    } else {
        if (self.done) self.done(@[bid]);
        [self.navigationController popViewControllerAnimated:YES];
    }
}
@end

#pragma mark - Zoomable picture editor

// Full-screen editor for a step's screen picture. Pinch / two fingers to zoom and move around.
// One finger edits: in "point" mode a tap (or drag) places the touch, in "box" mode a drag draws the box.
@interface RFOverlay : UIView
@property (nonatomic, copy) NSArray *points;     // [[t, x, y], ...] 0..1
@property (nonatomic, copy) NSArray *rect;       // [x, y, w, h] 0..1
@property (nonatomic) CGFloat zoom;
@property (nonatomic) BOOL handles;   // corner and edge handles on the box (resizing)
@end
@implementation RFOverlay
- (void)drawRect:(CGRect)r {
    CGSize b = self.bounds.size;
    CGFloat lw = 3 / MAX(1, self.zoom);
    if (self.rect.count == 4) {
        CGRect rr = CGRectMake([self.rect[0] doubleValue] * b.width, [self.rect[1] doubleValue] * b.height,
                               [self.rect[2] doubleValue] * b.width, [self.rect[3] doubleValue] * b.height);
        UIBezierPath *p = [UIBezierPath bezierPathWithRect:rr];
        [[UIColor colorWithRed:1 green:0.8 blue:0 alpha:0.18] setFill];
        [p fill];
        p.lineWidth = lw;
        CGFloat dash[] = {6 / MAX(1, self.zoom), 4 / MAX(1, self.zoom)};
        [p setLineDash:dash count:2 phase:0];
        [UIColor.systemYellowColor setStroke];
        [p stroke];
        if (self.handles) {
            CGFloat hs = 12 / MAX(1, self.zoom);
            CGPoint pts[8] = {
                {CGRectGetMinX(rr), CGRectGetMinY(rr)}, {CGRectGetMaxX(rr), CGRectGetMinY(rr)}, {CGRectGetMinX(rr), CGRectGetMaxY(rr)}, {CGRectGetMaxX(rr), CGRectGetMaxY(rr)},
                {CGRectGetMidX(rr), CGRectGetMinY(rr)}, {CGRectGetMidX(rr), CGRectGetMaxY(rr)}, {CGRectGetMinX(rr), CGRectGetMidY(rr)}, {CGRectGetMaxX(rr), CGRectGetMidY(rr)}};
            for (int i = 0; i < 8; i++) {
                UIBezierPath *h = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(pts[i].x - hs / 2, pts[i].y - hs / 2, hs, hs) cornerRadius:hs / 4];
                [UIColor.whiteColor setFill];
                [h fill];
                h.lineWidth = lw * 0.7;
                [UIColor.systemYellowColor setStroke];
                [h stroke];
            }
        }
    }
    if (self.points.count) {
        UIBezierPath *p = [UIBezierPath bezierPath];
        for (NSUInteger i = 0; i < self.points.count; i++) {
            CGPoint q = CGPointMake([self.points[i][1] doubleValue] * b.width, [self.points[i][2] doubleValue] * b.height);
            if (i == 0) [p moveToPoint:q]; else [p addLineToPoint:q];
        }
        p.lineWidth = lw * 1.5;
        p.lineCapStyle = kCGLineCapRound;
        [RFTint() setStroke];
        [p stroke];
        CGPoint q = CGPointMake([self.points[0][1] doubleValue] * b.width, [self.points[0][2] doubleValue] * b.height);
        CGFloat rad = 14 / MAX(1, self.zoom);
        UIBezierPath *dot = [UIBezierPath bezierPathWithArcCenter:q radius:rad startAngle:0 endAngle:2 * M_PI clockwise:YES];
        [[RFTint() colorWithAlphaComponent:0.35] setFill];
        [dot fill];
        dot.lineWidth = lw;
        [dot stroke];
        UIBezierPath *c = [UIBezierPath bezierPathWithArcCenter:q radius:rad / 4 startAngle:0 endAngle:2 * M_PI clockwise:YES];
        [RFTint() setFill];
        [c fill];
    }
}
@end

@interface RFZoomEditor : UIViewController <UIScrollViewDelegate>
@property (nonatomic, strong) UIImage *image;
@property (nonatomic) CGSize screen;            // points, portrait
@property (nonatomic, copy) NSArray *points, *rect;
@property (nonatomic) BOOL boxMode;             // NO: place the touch, YES: draw the box
@property (nonatomic) BOOL allowBoth;           // a segmented switch between the two
@property (nonatomic) BOOL swipeMode;           // one-finger drag draws a swipe (start → end)
@property (nonatomic) double swipeDuration;
@property (nonatomic, copy) void (^done)(NSArray *points, NSArray *rect);
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIView *canvas;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) RFOverlay *overlay;
@property (nonatomic, strong) UILabel *hint;
@end

@implementation RFZoomEditor {
    CGPoint _boxStart;
    int _grab;          // 0 draw new, 1 move, else bit flags: 2 left, 4 right, 8 top, 16 bottom
    CGRect _rectStart;  // unit coordinates
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(finish)];
    if (self.allowBoth) {
        UISegmentedControl *seg = [[UISegmentedControl alloc] initWithItems:@[@"Touch", @"Box"]];
        seg.selectedSegmentIndex = self.boxMode ? 1 : 0;
        [seg addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
        self.navigationItem.titleView = seg;
    } else self.title = self.swipeMode ? @"Draw the Swipe" : self.boxMode ? @"Draw the Box" : @"Place the Touch";

    self.scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    self.scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.scroll.delegate = self;
    self.scroll.minimumZoomScale = 1;
    self.scroll.maximumZoomScale = 8;
    self.scroll.panGestureRecognizer.minimumNumberOfTouches = 2;   // one finger edits
    self.scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:self.scroll];
    self.canvas = [UIView new];
    [self.scroll addSubview:self.canvas];
    self.imageView = [[UIImageView alloc] initWithImage:self.image];
    self.imageView.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
    [self.canvas addSubview:self.imageView];
    self.overlay = [RFOverlay new];
    self.overlay.backgroundColor = UIColor.clearColor;
    self.overlay.points = self.points;
    self.overlay.rect = self.rect;
    self.overlay.zoom = 1;
    self.overlay.handles = self.boxMode;
    self.overlay.contentMode = UIViewContentModeRedraw;
    [self.canvas addSubview:self.overlay];
    UIPanGestureRecognizer *one = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    one.maximumNumberOfTouches = 1;
    [self.canvas addGestureRecognizer:one];
    [self.canvas addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]];

    self.hint = [UILabel new];
    self.hint.textColor = UIColor.whiteColor;
    self.hint.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.hint.textAlignment = NSTextAlignmentCenter;
    self.hint.numberOfLines = 2;
    self.hint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
    self.hint.layer.cornerRadius = 10;
    self.hint.clipsToBounds = YES;
    [self.view addSubview:self.hint];
    [self updateHint];
}
- (void)updateHint {
    if (self.swipeMode) { self.hint.text = @"Drag with one finger from where the swipe starts to where it ends.\nPinch to zoom, two fingers to move."; return; }
    self.hint.text = self.boxMode ? @"Drag the box's edges or corners to resize it, inside to move it,\noutside to draw a new one. Pinch to zoom, two fingers to move." :
                                    @"Tap where the touch should go.\nPinch to zoom, two fingers to move.";
}
- (void)modeChanged:(UISegmentedControl *)s {
    self.boxMode = s.selectedSegmentIndex == 1;
    self.overlay.handles = self.boxMode;
    [self.overlay setNeedsDisplay];
    [self updateHint];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGRect avail = UIEdgeInsetsInsetRect(self.view.bounds, safe);
    double ar = self.screen.width > 0 ? self.screen.width / self.screen.height : 9.0 / 19.5;
    double h = avail.size.height - 60, w = h * ar;
    if (w > avail.size.width - 16) { w = avail.size.width - 16; h = w / ar; }
    if (self.scroll.zoomScale == 1) {
        self.canvas.frame = CGRectMake(0, 0, w, h);
        self.imageView.frame = self.canvas.bounds;
        self.overlay.frame = self.canvas.bounds;
        self.scroll.contentSize = CGSizeMake(w, h);
        [self centerCanvas];
    }
    self.hint.frame = CGRectMake(16, CGRectGetMaxY(avail) - 50, self.view.bounds.size.width - 32, 44);
}
- (void)centerCanvas {
    CGSize b = self.scroll.bounds.size, c = self.scroll.contentSize;
    CGFloat top = self.view.safeAreaInsets.top;
    self.scroll.contentInset = UIEdgeInsetsMake(MAX(top, (b.height - c.height) / 2), MAX(0, (b.width - c.width) / 2),
                                                MAX(0, (b.height - c.height) / 2), MAX(0, (b.width - c.width) / 2));
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)s { return self.canvas; }
- (void)scrollViewDidZoom:(UIScrollView *)s {
    [self centerCanvas];
    self.overlay.zoom = s.zoomScale;
    [self.overlay setNeedsDisplay];
}
- (CGPoint)unitPoint:(UIGestureRecognizer *)g {
    CGPoint p = [g locationInView:self.overlay];
    CGSize b = self.overlay.bounds.size;
    return CGPointMake(MIN(1, MAX(0, p.x / b.width)), MIN(1, MAX(0, p.y / b.height)));
}
- (void)placeTouchAt:(CGPoint)u {
    NSArray *pts = self.points.count ? self.points : @[@[@0, @(u.x), @(u.y)], @[@0.08, @(u.x), @(u.y)]];
    double dx = u.x - [pts[0][1] doubleValue], dy = u.y - [pts[0][2] doubleValue];
    NSMutableArray *moved = [NSMutableArray array];
    for (NSArray *p in pts) [moved addObject:@[p[0], @(MIN(1, MAX(0, [p[1] doubleValue] + dx))), @(MIN(1, MAX(0, [p[2] doubleValue] + dy)))]];
    self.points = moved;
    self.overlay.points = moved;
    [self.overlay setNeedsDisplay];
}
- (void)tap:(UITapGestureRecognizer *)g {
    if (!self.boxMode && !self.swipeMode) [self placeTouchAt:[self unitPoint:g]];
}
- (void)drag:(UIPanGestureRecognizer *)g {
    CGPoint u = [self unitPoint:g];
    if (self.swipeMode) {
        if (g.state == UIGestureRecognizerStateBegan) _boxStart = u;
        if (hypot(u.x - _boxStart.x, u.y - _boxStart.y) < 0.01) return;
        self.points = RFSwipePoints(_boxStart.x, _boxStart.y, u.x, u.y, self.swipeDuration > 0 ? self.swipeDuration : 0.3);
        self.overlay.points = self.points;
        [self.overlay setNeedsDisplay];
        return;
    }
    if (!self.boxMode) { [self placeTouchAt:u]; return; }
    CGSize b = self.overlay.bounds.size;
    if (g.state == UIGestureRecognizerStateBegan) {
        _boxStart = u;
        _grab = 0;
        if (self.rect.count == 4) {
            CGRect r = CGRectMake([self.rect[0] doubleValue], [self.rect[1] doubleValue], [self.rect[2] doubleValue], [self.rect[3] doubleValue]);
            _rectStart = r;
            // grab area: ~22 points on screen, whatever the zoom
            CGFloat z = MAX(1, self.scroll.zoomScale), tx = 22 / (b.width * z), ty = 22 / (b.height * z);
            BOOL inX = u.x > r.origin.x - tx && u.x < CGRectGetMaxX(r) + tx, inY = u.y > r.origin.y - ty && u.y < CGRectGetMaxY(r) + ty;
            if (inX && inY) {
                if (fabs(u.x - r.origin.x) < tx) _grab |= 2;
                else if (fabs(u.x - CGRectGetMaxX(r)) < tx) _grab |= 4;
                if (fabs(u.y - r.origin.y) < ty) _grab |= 8;
                else if (fabs(u.y - CGRectGetMaxY(r)) < ty) _grab |= 16;
                if (!_grab && CGRectContainsPoint(r, u)) _grab = 1;
            }
        }
    }
    CGRect r;
    if (_grab == 0) {
        r = CGRectMake(MIN(_boxStart.x, u.x), MIN(_boxStart.y, u.y), fabs(u.x - _boxStart.x), fabs(u.y - _boxStart.y));
        if (r.size.width < 0.01 || r.size.height < 0.005) return;
    } else if (_grab == 1) {
        r = _rectStart;
        r.origin.x = MIN(MAX(0, r.origin.x + u.x - _boxStart.x), 1 - r.size.width);
        r.origin.y = MIN(MAX(0, r.origin.y + u.y - _boxStart.y), 1 - r.size.height);
    } else {
        CGFloat x0 = _rectStart.origin.x, y0 = _rectStart.origin.y, x1 = CGRectGetMaxX(_rectStart), y1 = CGRectGetMaxY(_rectStart);
        if (_grab & 2) x0 = MIN(u.x, x1 - 0.01);
        if (_grab & 4) x1 = MAX(u.x, x0 + 0.01);
        if (_grab & 8) y0 = MIN(u.y, y1 - 0.005);
        if (_grab & 16) y1 = MAX(u.y, y0 + 0.005);
        r = CGRectMake(MAX(0, x0), MAX(0, y0), MIN(1, x1) - MAX(0, x0), MIN(1, y1) - MAX(0, y0));
    }
    self.rect = @[@(r.origin.x), @(r.origin.y), @(r.size.width), @(r.size.height)];
    self.overlay.rect = self.rect;
    [self.overlay setNeedsDisplay];
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)finish {
    if (self.done) self.done(self.points, self.rect);
    [self dismissViewControllerAnimated:YES completion:nil];
}
@end

static void PresentZoom(UIViewController *from, UIImage *img, CGSize screen, NSArray *points, NSArray *rect, BOOL box, BOOL both,
                        void (^done)(NSArray *points, NSArray *rect)) {
    RFZoomEditor *z = [RFZoomEditor new];
    z.image = img; z.screen = screen; z.points = points; z.rect = rect; z.boxMode = box; z.allowBoth = both; z.done = done;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:z];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    [from presentViewController:nav animated:YES completion:nil];
}

static void PresentSwipe(UIViewController *from, UIImage *img, CGSize screen, NSArray *points, double duration, void (^done)(NSArray *points)) {
    RFZoomEditor *z = [RFZoomEditor new];
    z.image = img; z.screen = screen; z.points = points; z.swipeMode = YES; z.swipeDuration = duration;
    z.done = ^(NSArray *pts, NSArray *rect) { done(pts); };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:z];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.navigationBar.barStyle = UIBarStyleBlack;
    [from presentViewController:nav animated:YES completion:nil];
}

#pragma mark - Step editor

static NSArray<NSString *> *LabelsOf(NSArray *steps) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *s in steps) if ([s[@"type"] isEqualToString:@"label"] && [s[@"name"] length]) [out addObject:s[@"name"]];
    return out;
}
// Loop Begin index -> its Loop End (and back); unmatched ones map to -1
static NSDictionary<NSNumber *, NSNumber *> *LoopPairs(NSArray *steps) {
    NSMutableDictionary *pairs = [NSMutableDictionary dictionary];
    NSMutableArray *open = [NSMutableArray array];
    for (NSUInteger i = 0; i < steps.count; i++) {
        NSString *t = steps[i][@"type"];
        if ([t isEqualToString:@"loop"]) [open addObject:@(i)];
        else if ([t isEqualToString:@"loopEnd"] && open.count) {
            NSNumber *b = open.lastObject;
            [open removeLastObject];
            pairs[b] = @(i); pairs[@(i)] = b;
        }
    }
    return pairs;
}
static NSString *StepTitle(NSArray *steps, NSInteger i) {
    NSDictionary *s = steps[i];
    return [NSString stringWithFormat:@"%ld. %@", (long)i + 1, [s[@"name"] length] ? s[@"name"] : [RFStore kindOf:s]];
}
// "go to" destination: a step, by id (shown with its number)
static NSInteger IndexOfStep(NSArray *steps, NSString *sid) {
    if (!sid.length) return NSNotFound;
    for (NSUInteger i = 0; i < steps.count; i++) if ([steps[i][@"id"] isEqualToString:sid]) return (NSInteger)i;
    return NSNotFound;
}
static NSString *DestText(NSArray *steps, NSDictionary *d, NSString *targetKey, NSString *labelKey) {
    NSInteger i = IndexOfStep(steps, d[targetKey]);
    if (i != NSNotFound) return StepTitle(steps, i);
    if ([d[labelKey] length]) return [@"Label " stringByAppendingString:d[labelKey]];
    return @"Choose step…";
}
static void PresentCompactMenu(UIViewController *vc, UIButton *anchor, UIMenu *m, UIView *src);
static UIImage *StepMenuImage(NSString *rid, NSDictionary *s);
// Destination picker: the iOS popup menu, every item with its picture on the left.
static void PickStep(UIViewController *vc, NSArray *steps, NSInteger current, void (^picked)(NSString *sid)) {
    if (!steps.count) return;
    NSString *rid = nil;
    @try { id rec = [vc valueForKey:@"record"]; if ([rec isKindOfClass:NSDictionary.class]) rid = rec[@"id"]; } @catch (id e) {}
    NSMutableArray *acts = [NSMutableArray array];
    for (NSUInteger i = 0; i < steps.count && i < 200; i++) {
        if ((NSInteger)i == current) continue;
        NSString *sid = steps[i][@"id"];
        [acts addObject:[UIAction actionWithTitle:StepTitle(steps, i) image:StepMenuImage(rid, steps[i]) identifier:nil handler:^(UIAction *x) { picked(sid); }]];
    }
    UIView *src = gTappedRow.window ? gTappedRow : vc.view;
    PresentCompactMenu(vc, nil, [UIMenu menuWithTitle:@"Go To Item" children:acts], src);
}
static void PickLabel(UIViewController *vc, NSArray *steps, void (^picked)(NSString *)) {
    NSArray *labels = LabelsOf(steps);
    if (!labels.count) { Alert(vc, @"No Labels Yet", @"Add a Label step first (Add Step → Label), then choose it here."); return; }
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Go To Label" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *l in labels) [a addAction:[UIAlertAction actionWithTitle:l style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { picked(l); }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = vc.view;
    a.popoverPresentationController.sourceRect = CGRectMake(vc.view.bounds.size.width / 2, vc.view.bounds.size.height / 2, 1, 1);
    [vc presentViewController:a animated:YES completion:nil];
}

// Shows a step's picture with its touch and box; tap it to open the zoomable editor.
@interface RFPreview : UIView
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) RFOverlay *overlay;
@property (nonatomic) CGSize screen;
@property (nonatomic, strong) UILabel *hint;
@end
@implementation RFPreview
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = UIColor.secondarySystemBackgroundColor;
        self.layer.cornerRadius = 14;
        self.clipsToBounds = YES;
        self.imageView = [UIImageView new];
        self.imageView.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1];
        [self addSubview:self.imageView];
        self.overlay = [RFOverlay new];
        self.overlay.backgroundColor = UIColor.clearColor;
        self.overlay.zoom = 0.6;
        self.overlay.contentMode = UIViewContentModeRedraw;
        [self addSubview:self.overlay];
        self.hint = [UILabel new];
        self.hint.text = @"Tap to zoom and edit";
        self.hint.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        self.hint.textColor = UIColor.whiteColor;
        self.hint.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
        self.hint.textAlignment = NSTextAlignmentCenter;
        self.hint.layer.cornerRadius = 8;
        self.hint.clipsToBounds = YES;
        [self addSubview:self.hint];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize b = self.bounds.size;
    double ar = self.screen.width > 0 ? self.screen.width / self.screen.height : 9.0 / 19.5;
    double h = b.height, w = h * ar;
    if (w > b.width) { w = b.width; h = w / ar; }
    CGRect sf = CGRectMake((b.width - w) / 2, (b.height - h) / 2, w, h);
    self.imageView.frame = sf;
    self.overlay.frame = sf;
    [self.overlay setNeedsDisplay];
    self.hint.frame = CGRectMake((b.width - 140) / 2, b.height - 28, 140, 20);
}
@end

// Freehand eraser for an image check's picture: rubbed-out pixels are left out of the comparison.
// One finger erases; pinch to zoom and two fingers to move around. Controls sit at the bottom.
@interface RFEraseView : UIView
@property (nonatomic, copy) void (^began)(CGPoint p);
@property (nonatomic, copy) void (^moved)(CGPoint p);
@property (nonatomic, copy) void (^ended)(BOOL cancelled);
@end
@implementation RFEraseView
- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (t.count == 1 && self.began) self.began([t.anyObject locationInView:self]); }
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (self.moved) self.moved([t.anyObject locationInView:self]); }
- (void)touchesEnded:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (self.ended) self.ended(NO); }
- (void)touchesCancelled:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { if (self.ended) self.ended(YES); }
@end

@interface RFMaskEditor : UIViewController <UIScrollViewDelegate>
@property (nonatomic, strong) UIImage *image;      // the boxed part of the piece
@property (nonatomic, strong) UIImage *mask;       // same size; transparent = erased (nil = nothing erased)
@property (nonatomic, copy) void (^done)(UIImage *mask);   // called with the new mask (nil = nothing erased)
@end
@implementation RFMaskEditor {
    UIScrollView *_scroll;
    RFEraseView *_content;
    UIImageView *_picture;
    CALayer *_maskLayer;
    CAShapeLayer *_ring;
    UISlider *_size;
    UILabel *_sizeLabel;
    UIButton *_undoButton;
    CGContextRef _ctx;
    size_t _w, _h;
    NSMutableArray *_undo;
    BOOL _stroking;
    CGPoint _last;
}
- (void)dealloc { if (_ctx) CGContextRelease(_ctx); }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Erase";
    self.view.backgroundColor = UIColor.blackColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemCancel target:self action:@selector(cancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(finish)];
    _undo = [NSMutableArray array];
    CGImageRef img = self.image.CGImage;
    _w = MAX(1, CGImageGetWidth(img)); _h = MAX(1, CGImageGetHeight(img));
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    _ctx = CGBitmapContextCreate(NULL, _w, _h, 8, _w * 4, cs, kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(cs);
    CGContextSetRGBFillColor(_ctx, 1, 1, 1, 1);
    CGContextFillRect(_ctx, CGRectMake(0, 0, _w, _h));
    if (self.mask.CGImage) { CGContextSetBlendMode(_ctx, kCGBlendModeCopy); CGContextDrawImage(_ctx, CGRectMake(0, 0, _w, _h), self.mask.CGImage); }
    CGContextSetBlendMode(_ctx, kCGBlendModeClear);
    CGContextSetLineCap(_ctx, kCGLineCapRound);
    CGContextSetLineJoin(_ctx, kCGLineJoinRound);

    _scroll = [UIScrollView new];
    _scroll.delegate = self;
    _scroll.maximumZoomScale = 12;
    _scroll.minimumZoomScale = 1;
    _scroll.delaysContentTouches = NO;
    _scroll.panGestureRecognizer.minimumNumberOfTouches = 2;   // one finger erases
    _scroll.showsHorizontalScrollIndicator = _scroll.showsVerticalScrollIndicator = NO;
    [self.view addSubview:_scroll];
    _content = [RFEraseView new];
    [_scroll addSubview:_content];
    UIView *checker = [UIView new];
    checker.tag = 5;
    checker.backgroundColor = [UIColor colorWithPatternImage:[self checker]];
    [_content addSubview:checker];
    _picture = [[UIImageView alloc] initWithImage:self.image];
    _picture.layer.magnificationFilter = kCAFilterNearest;
    _maskLayer = [CALayer layer];
    _picture.layer.mask = _maskLayer;
    [_content addSubview:_picture];
    _ring = [CAShapeLayer layer];
    _ring.fillColor = UIColor.clearColor.CGColor;
    _ring.strokeColor = UIColor.whiteColor.CGColor;
    _ring.hidden = YES;
    [_content.layer addSublayer:_ring];
    __weak typeof(self) ws = self;
    _content.began = ^(CGPoint p) { [ws strokeBegan:p]; };
    _content.moved = ^(CGPoint p) { [ws strokeMoved:p]; };
    _content.ended = ^(BOOL c) { [ws strokeEnded:c]; };

    UILabel *hint = [UILabel new];
    hint.tag = 6;
    hint.text = @"Rub out what changes (timers, numbers, animations). Erased parts are ignored by the image check. Pinch to zoom, two fingers to move.";
    hint.numberOfLines = 0;
    hint.font = [UIFont systemFontOfSize:13];
    hint.textColor = UIColor.secondaryLabelColor;
    [self.view addSubview:hint];
    UIImageView *eraser = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"eraser"]];
    eraser.tag = 7;
    eraser.tintColor = UIColor.secondaryLabelColor;
    eraser.contentMode = UIViewContentModeScaleAspectFit;
    [self.view addSubview:eraser];
    _size = [UISlider new];
    _size.minimumValue = 4; _size.maximumValue = 80;
    NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:@"RFEraserSize"];
    _size.value = saved ? saved.floatValue : 24;
    [_size addTarget:self action:@selector(sizeChanged) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_size];
    _sizeLabel = [UILabel new];
    _sizeLabel.font = [UIFont monospacedDigitSystemFontOfSize:15 weight:UIFontWeightRegular];
    _sizeLabel.textAlignment = NSTextAlignmentRight;
    [self.view addSubview:_sizeLabel];
    _undoButton = [self bottomButton:@"Undo" symbol:@"arrow.uturn.backward" action:@selector(undoStroke)];
    _undoButton.tag = 8;
    UIButton *restore = [self bottomButton:@"Restore All" symbol:@"arrow.counterclockwise" action:@selector(restoreAll)];
    restore.tag = 9;
    [self sizeChanged];
    [self refresh];
}
- (UIButton *)bottomButton:(NSString *)t symbol:(NSString *)sym action:(SEL)sel {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:[@" " stringByAppendingString:t] forState:UIControlStateNormal];
    [b setImage:[UIImage systemImageNamed:sym] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:16];
    b.backgroundColor = [UIColor colorWithWhite:0.11 alpha:1];
    b.layer.cornerRadius = 10;
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:b];
    return b;
}
- (UIImage *)checker {
    CGFloat q = 6;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(q * 2, q * 2)] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        [[UIColor colorWithWhite:0.55 alpha:1] setFill]; UIRectFill(CGRectMake(0, 0, q * 2, q * 2));
        [[UIColor colorWithWhite:0.38 alpha:1] setFill]; UIRectFill(CGRectMake(0, 0, q, q)); UIRectFill(CGRectMake(q, q, q, q));
    }];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets sa = self.view.safeAreaInsets;
    CGSize b = self.view.bounds.size;
    CGFloat panel = 150, side = 16;
    CGFloat bottom = b.height - sa.bottom - 8;
    [self.view viewWithTag:8].frame = CGRectMake(side, bottom - 44, (b.width - side * 3) / 2, 44);
    [self.view viewWithTag:9].frame = CGRectMake(side * 2 + (b.width - side * 3) / 2, bottom - 44, (b.width - side * 3) / 2, 44);
    [self.view viewWithTag:7].frame = CGRectMake(side, bottom - 44 - 46, 24, 24);
    _size.frame = CGRectMake(side + 34, bottom - 44 - 50, b.width - side * 2 - 34 - 44, 32);
    _sizeLabel.frame = CGRectMake(b.width - side - 40, bottom - 44 - 46, 40, 24);
    UILabel *hint = (UILabel *)[self.view viewWithTag:6];
    CGSize hs = [hint sizeThatFits:CGSizeMake(b.width - side * 2, 200)];
    hint.frame = CGRectMake(side, bottom - 44 - 60 - hs.height, b.width - side * 2, hs.height);
    CGRect area = CGRectMake(0, sa.top, b.width, MAX(100, CGRectGetMinY(hint.frame) - 12 - sa.top));
    (void)panel;
    if (!CGRectEqualToRect(_scroll.frame, area)) {
        _scroll.zoomScale = 1;
        _scroll.frame = area;
        CGFloat k = MIN((area.size.width - 24) / _w, (area.size.height - 24) / _h);
        CGSize sz = CGSizeMake(floor(_w * k), floor(_h * k));
        _content.frame = CGRectMake(0, 0, sz.width, sz.height);
        for (UIView *v in _content.subviews) v.frame = _content.bounds;
        _maskLayer.frame = _picture.bounds;
        _scroll.contentSize = sz;
        [self centre];
    }
}
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)sv { return _content; }
- (void)scrollViewDidZoom:(UIScrollView *)sv { [self centre]; }
- (void)centre {
    CGSize b = _scroll.bounds.size, c = _scroll.contentSize;
    _scroll.contentInset = UIEdgeInsetsMake(MAX(0, (b.height - c.height) / 2), MAX(0, (b.width - c.width) / 2), 0, 0);
}
- (CGFloat)pointsPerPixel { return _content.bounds.size.width / (CGFloat)_w; }
- (void)sizeChanged {
    _sizeLabel.text = [NSString stringWithFormat:@"%.0f", _size.value];
    [NSUserDefaults.standardUserDefaults setObject:@(_size.value) forKey:@"RFEraserSize"];
}
- (CGPoint)pixel:(CGPoint)p { CGFloat k = [self pointsPerPixel]; return CGPointMake(p.x / k, _h - p.y / k); }
- (void)showRing:(CGPoint)p {
    CGFloat r = _size.value / 2 / MAX(0.01, _scroll.zoomScale);
    _ring.lineWidth = 1.5 / MAX(0.01, _scroll.zoomScale);
    _ring.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(p.x - r, p.y - r, r * 2, r * 2)].CGPath;
    _ring.hidden = NO;
}
- (void)strokeBegan:(CGPoint)p {
    CGImageRef snap = CGBitmapContextCreateImage(_ctx);
    if (snap) { [_undo addObject:(__bridge_transfer id)snap]; if (_undo.count > 40) [_undo removeObjectAtIndex:0]; }
    _stroking = YES;
    _last = p;
    CGContextSetLineWidth(_ctx, _size.value / MAX(0.01, _scroll.zoomScale) / [self pointsPerPixel]);
    CGPoint q = [self pixel:p];
    CGContextMoveToPoint(_ctx, q.x, q.y);
    CGContextAddLineToPoint(_ctx, q.x + 0.01, q.y);
    CGContextStrokePath(_ctx);
    [self showRing:p];
    [self refresh];
}
- (void)strokeMoved:(CGPoint)p {
    if (!_stroking) return;
    CGPoint a = [self pixel:_last], b = [self pixel:p];
    CGContextMoveToPoint(_ctx, a.x, a.y);
    CGContextAddLineToPoint(_ctx, b.x, b.y);
    CGContextStrokePath(_ctx);
    _last = p;
    [self showRing:p];
    [self refresh];
}
- (void)strokeEnded:(BOOL)cancelled {
    if (!_stroking) return;
    _stroking = NO;
    _ring.hidden = YES;
    if (cancelled) [self undoStroke];   // a second finger came down: that was a zoom, not an erase
    [self refresh];
}
- (void)undoStroke {
    id last = _undo.lastObject;
    if (!last) return;
    [_undo removeLastObject];
    CGContextSaveGState(_ctx);
    CGContextSetBlendMode(_ctx, kCGBlendModeCopy);
    CGContextDrawImage(_ctx, CGRectMake(0, 0, _w, _h), (__bridge CGImageRef)last);
    CGContextRestoreGState(_ctx);
    [self refresh];
}
- (void)restoreAll {
    CGImageRef snap = CGBitmapContextCreateImage(_ctx);
    if (snap) [_undo addObject:(__bridge_transfer id)snap];
    CGContextSaveGState(_ctx);
    CGContextSetBlendMode(_ctx, kCGBlendModeCopy);
    CGContextSetRGBFillColor(_ctx, 1, 1, 1, 1);
    CGContextFillRect(_ctx, CGRectMake(0, 0, _w, _h));
    CGContextRestoreGState(_ctx);
    [self refresh];
}
- (void)refresh {
    CGImageRef m = CGBitmapContextCreateImage(_ctx);
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _maskLayer.contents = (__bridge id)m;
    [CATransaction commit];
    if (m) CGImageRelease(m);
    _undoButton.enabled = _undo.count > 0;
}
- (BOOL)anythingErased {
    const uint8_t *px = CGBitmapContextGetData(_ctx);
    if (!px) return NO;
    for (size_t i = 0, n = _w * _h; i < n; i++) if (px[i * 4 + 3] < 250) return YES;
    return NO;
}
- (void)cancel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)finish {
    UIImage *out = nil;
    if ([self anythingErased]) {
        CGImageRef m = CGBitmapContextCreateImage(_ctx);
        out = [UIImage imageWithCGImage:m];
        CGImageRelease(m);
    }
    void (^d)(UIImage *) = self.done;
    [self dismissViewControllerAnimated:YES completion:^{ if (d) d(out); }];
}
@end

// Opens the eraser on a step's boxed area; saves the result into the piece's mask.
static void PresentMask(UIViewController *vc, NSMutableDictionary *record, NSMutableDictionary *step, void (^changed)(void)) {
    NSString *rid = record[@"id"];
    NSMutableDictionary *cond = [RFStore condOf:step];
    UIImage *piece = [RFStore pieceImageFor:rid cond:cond];
    NSArray *pr = cond[@"pieceRect"], *r = cond[@"rect"];
    if (!piece.CGImage || pr.count != 4 || r.count != 4) { Alert(vc, @"Nothing to Erase", @"Draw the box on a screenshot first."); return; }
    double PW = CGImageGetWidth(piece.CGImage), PH = CGImageGetHeight(piece.CGImage);
    double px = [pr[0] doubleValue], py = [pr[1] doubleValue], pw = [pr[2] doubleValue], ph = [pr[3] doubleValue];
    CGRect box = CGRectIntegral(CGRectMake(([r[0] doubleValue] - px) / pw * PW, ([r[1] doubleValue] - py) / ph * PH, [r[2] doubleValue] / pw * PW, [r[3] doubleValue] / ph * PH));
    box = CGRectIntersection(box, CGRectMake(0, 0, PW, PH));
    if (CGRectIsEmpty(box)) return;
    CGImageRef part = CGImageCreateWithImageInRect(piece.CGImage, box);
    UIImage *fullMask = [RFStore maskImageFor:rid cond:cond];
    CGImageRef mpart = fullMask.CGImage ? CGImageCreateWithImageInRect(fullMask.CGImage, box) : NULL;
    RFMaskEditor *e = [RFMaskEditor new];
    e.image = [UIImage imageWithCGImage:part];
    e.mask = mpart ? [UIImage imageWithCGImage:mpart] : nil;
    if (part) CGImageRelease(part);
    if (mpart) CGImageRelease(mpart);
    e.done = ^(UIImage *boxMask) {
        // put the boxed part back into the whole piece's mask
        CGSize sz = CGSizeMake(PW, PH);
        UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
        f.scale = 1; f.opaque = NO;
        UIImage *nm = [[[UIGraphicsImageRenderer alloc] initWithSize:sz format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [UIColor.whiteColor setFill]; UIRectFill(CGRectMake(0, 0, PW, PH));
            CGContextSetBlendMode(c.CGContext, kCGBlendModeCopy);
            if (fullMask) [fullMask drawInRect:CGRectMake(0, 0, PW, PH)];
            if (boxMask) [boxMask drawInRect:box];
            else { [UIColor.whiteColor setFill]; UIRectFill(box); }
        }];
        // nothing erased anywhere: no mask at all
        BOOL any = NO;
        CGImageRef ci = nm.CGImage;
        CFDataRef data = CGDataProviderCopyData(CGImageGetDataProvider(ci));
        if (data) {
            const uint8_t *b = CFDataGetBytePtr(data);
            size_t bpr = CGImageGetBytesPerRow(ci), bpp = CGImageGetBitsPerPixel(ci) / 8;
            CGImageAlphaInfo ai = CGImageGetAlphaInfo(ci);
            size_t ao = (ai == kCGImageAlphaPremultipliedFirst || ai == kCGImageAlphaFirst) ? 0 : bpp - 1;
            for (size_t y = 0; y < CGImageGetHeight(ci) && !any; y++)
                for (size_t x = 0; x < CGImageGetWidth(ci); x++) if (b[y * bpr + x * bpp + ao] < 250) { any = YES; break; }
            CFRelease(data);
        }
        [RFStore setMask:any ? nm : nil forCond:cond step:step record:rid];
        if (changed) changed();   // the caller saves
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:e];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    nav.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [vc presentViewController:nav animated:YES completion:nil];
}

@interface RFStepController : RFFormController
@property (nonatomic, strong) NSMutableDictionary *record;
@property (nonatomic, strong) NSMutableArray *steps;
@property (nonatomic) NSInteger index;
@property (nonatomic, strong) RFPreview *preview;
@end

@implementation RFStepController
- (NSMutableDictionary *)step { return self.index < (NSInteger)self.steps.count ? self.steps[self.index] : nil; }
- (CGSize)screen {
    NSArray *s = self.record[@"screen"];
    return s.count == 2 ? CGSizeMake([s[0] doubleValue], [s[1] doubleValue]) : UIScreen.mainScreen.bounds.size;
}
- (void)save { self.record[@"steps"] = self.steps; [RFStore saveRecord:self.record]; }
- (NSString *)shotPath {
    NSString *shot = self.step[@"shot"];
    NSString *p = shot ? [[RFStore dirFor:self.record[@"id"]] stringByAppendingPathComponent:shot] : nil;
    return p && [NSFileManager.defaultManager fileExistsAtPath:p] ? p : nil;
}
- (UIImage *)shotImage { return [RFStore screenImageFor:self.record[@"id"] step:self.step]; }   // or the piece on a dark screen once the screenshot is deleted
- (BOOL)usesOwnRect { NSString *t = self.step[@"type"]; return [t isEqualToString:@"if"] || [t isEqualToString:@"loop"]; }
- (NSArray *)boxArray {
    NSMutableDictionary *s = self.step;
    return [self usesOwnRect] ? s[@"rect"] : s[@"cond"][@"rect"];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.preview = [[RFPreview alloc] initWithFrame:CGRectMake(16, 12, 288, 380)];
    self.preview.screen = [self screen];
    [self.preview addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openZoom)]];
    [self refreshPreview];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    BOOL picture = [self hasPictureHeader];
    UIView *h = self.tableView.tableHeaderView;
    CGFloat w = self.tableView.bounds.size.width;
    if (!picture) { if (h) self.tableView.tableHeaderView = nil; return; }
    if (!h || fabs(h.frame.size.width - w) > 1) {
        h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 396)];
        self.preview.frame = CGRectMake(16, 12, w - 32, 380);
        [h addSubview:self.preview];
        self.tableView.tableHeaderView = h;
    }
}
- (BOOL)hasPictureHeader {
    NSString *t = self.step[@"type"];
    if ([t isEqualToString:@"loop"]) return ![self.step[@"while"] ?: @"none" isEqualToString:@"none"];
    return [t isEqualToString:@"touch"] || [t isEqualToString:@"if"] || [t isEqualToString:@"screen"];
}
- (void)refreshPreview {
    self.preview.imageView.image = [self shotImage];
    BOOL touch = [self.step[@"type"] isEqualToString:@"touch"];
    self.preview.overlay.points = touch ? self.step[@"points"] : nil;
    NSArray *box = [self boxArray];
    BOOL showBox = [self usesOwnRect] || [self.step[@"cond"][@"on"] boolValue];
    self.preview.overlay.rect = showBox ? box : nil;
    [self.preview setNeedsLayout];
    [self.view setNeedsLayout];
}
- (void)rebuild { [super rebuild]; [self refreshPreview]; }

// a box of `size` points around the touch's first point
- (NSArray *)boxAroundTouch:(double)size {
    NSArray *p0 = [self.step[@"points"] firstObject];
    CGSize scr = [self screen];
    double w = size / scr.width, h = size / scr.height;
    double cx = p0 ? [p0[1] doubleValue] : 0.5, cy = p0 ? [p0[2] doubleValue] : 0.5;
    return @[@(MIN(MAX(0, cx - w / 2), 1 - w)), @(MIN(MAX(0, cy - h / 2), 1 - h)), @(w), @(h)];
}

- (void)openZoom {
    NSMutableDictionary *s = self.step;
    NSString *type = s[@"type"];
    __weak typeof(self) ws = self;
    if ([type isEqualToString:@"screen"]) { [self convertScreen]; return; }
    BOOL isIf = [self usesOwnRect];
    BOOL condOn = [s[@"cond"][@"on"] boolValue];
    PresentZoom(self, [self shotImage], [self screen], isIf ? nil : s[@"points"], [self boxArray], isIf, !isIf && condOn, ^(NSArray *pts, NSArray *rect) {
        NSMutableDictionary *st = ws.step;
        if (!isIf && pts) st[@"points"] = pts;
        if (rect) { if (isIf) st[@"rect"] = rect; else if ([st[@"cond"] isKindOfClass:NSMutableDictionary.class]) st[@"cond"][@"rect"] = rect; }
        [ws save];
        [ws rebuild];
    });
}

// A screenshot step becomes a tap or an image check.
- (void)convertScreen {
    __weak typeof(self) ws = self;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Turn This Screenshot Into…" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"A Tap" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        PresentZoom(ws, [ws shotImage], [ws screen], nil, nil, NO, NO, ^(NSArray *pts, NSArray *rect) {
            if (!pts) return;
            NSMutableDictionary *st = ws.step;
            st[@"type"] = @"touch";
            st[@"points"] = [pts mutableCopy];
            st[@"cond"] = [@{@"on": @NO, @"search": @NO, @"threshold": @0.9, @"timeout": @5, @"tapFound": @YES, @"fail": @(RFFailStop)} mutableCopy];
            st[@"cond"][@"rect"] = [ws boxAroundTouch:60];
            [ws save]; [ws rebuild];
        });
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"A Swipe" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        PresentSwipe(ws, [ws shotImage], [ws screen], nil, 0.3, ^(NSArray *pts) {
            if (!pts) return;
            NSMutableDictionary *st = ws.step;
            st[@"type"] = @"touch";
            st[@"swipe"] = @YES;
            st[@"points"] = [pts mutableCopy];
            st[@"cond"] = [@{@"on": @NO, @"search": @NO, @"threshold": @0.9, @"timeout": @5, @"tapFound": @YES, @"fail": @(RFFailStop)} mutableCopy];
            st[@"cond"][@"rect"] = [ws boxAroundTouch:60];
            [ws save]; [ws rebuild];
        });
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"An Image Check" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        PresentZoom(ws, [ws shotImage], [ws screen], nil, nil, YES, NO, ^(NSArray *pts, NSArray *rect) {
            if (!rect) return;
            NSMutableDictionary *st = ws.step;
            st[@"type"] = @"if";
            st[@"rect"] = rect;
            st[@"search"] = @YES; st[@"threshold"] = @0.9; st[@"timeout"] = @3; st[@"max"] = @0;
            st[@"found"] = [@{@"do": @"tap"} mutableCopy];
            st[@"missing"] = [@{@"do": @"next"} mutableCopy];
            [ws save]; [ws rebuild];
        });
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.preview;
    [self presentViewController:a animated:YES completion:nil];
}

- (void)pickShot {
    NSArray *shots = [RFStore shotsForApp:self.record[@"app"] current:self.record[@"id"]];
    if (!shots.count) { Alert(self, @"No Screenshots", @"There are no screenshots for this app yet. Take some with the console's camera (flick its upper button past Record), or record with Save Screens While Recording on."); return; }
    __weak typeof(self) ws = self;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Use Screenshot" message:@"From this record and the app's other records." preferredStyle:UIAlertControllerStyleActionSheet];
    NSUInteger n = 0;
    for (NSDictionary *e in shots) {
        UIAlertAction *act = [UIAlertAction actionWithTitle:e[@"title"] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            NSString *name = [RFStore importShot:e[@"file"] from:e[@"rid"] into:ws.record[@"id"]];
            if (!name) { Alert(ws, @"Can't Use It", @"The screenshot couldn't be copied into this record."); return; }
            ws.step[@"shot"] = name; [ws save]; [ws rebuild];
        }];
        UIImage *t = [RFStore thumbFor:e[@"rid"] shot:e[@"file"]];
        if (t) [act setValue:[t imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] forKey:@"image"];
        [a addAction:act];
        if (++n >= 60) break;
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, 100, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (void)build {
    NSMutableDictionary *s = self.step;
    NSString *type = s[@"type"] ?: @"touch";
    __weak typeof(self) ws = self;
    self.title = [s[@"name"] length] ? s[@"name"] : [NSString stringWithFormat:@"Step %ld", (long)self.index + 1];

    if ([self hasPictureHeader]) {   // right under the picture
        RFSection *pic = [self section:nil footer:nil];
        BOOL shotThere = [self shotPath] != nil;
        UITableViewCell *sc = ValueCell(@"Screenshot", shotThere ? @"Change…" : s[@"shot"] ? @"Deleted · Choose…" : @"Choose…", YES);
        sc.imageView.image = [UIImage systemImageNamed:@"photo.on.rectangle"];
        [self add:sc to:pic tap:^{ [ws pickShot]; }];
        NSMutableDictionary *cond = [RFStore condOf:s];
        BOOL checks = [self usesOwnRect] || [s[@"cond"][@"on"] boolValue];
        if (cond && checks && [cond[@"piece"] length]) {
            UITableViewCell *mc = ValueCell(@"Edit Mask", [cond[@"mask"] length] ? @"Some erased" : @"None", YES);
            mc.imageView.image = [UIImage systemImageNamed:@"eraser"];
            [self add:mc to:pic tap:^{ PresentMask(ws, ws.record, ws.step, ^{ [ws save]; [ws rebuild]; }); }];
        }
        if (!shotThere && s[@"shot"])
            pic.footer = @"The screenshot was deleted. The box can still be moved a little inside its saved piece; choose another screenshot to move it further.";
    }
    RFSection *gen = [self section:nil footer:[type isEqualToString:@"label"] ? @"Go To steps and image checks jump to a label by its name." :
                       @"\"Wait Before\" is the time after the previous step started."];
    [self add:TextCell([type isEqualToString:@"label"] ? @"Label name" : @"Name (optional)", s[@"name"], ^(NSString *t) {
        ws.step[@"name"] = t ?: @""; ws.title = t.length ? t : @"Step"; [ws save];
    }) to:gen tap:nil];
    [self add:ValueCell(@"Type", [RFStore kindOf:s], NO) to:gen tap:nil];
    if (![type isEqualToString:@"label"])
        [self add:StepperCell(@"Wait Before", [s[@"delay"] doubleValue], 0, 3600, 0.1, ^NSString *(double v) { return Secs(v); }, ^(double v) {
            ws.step[@"delay"] = @(round(v * 1000) / 1000); [ws save];
        }) to:gen tap:nil];

    if ([type isEqualToString:@"screen"]) {
        RFSection *sc = [self section:@"Screenshot" footer:@"Taken with the console's 📷. Turn it into a tap on something, or an image check (\"if this is on screen, tap it / go to…\")."];
        [self add:ButtonCell(@"Make It a Tap…", NO) to:sc tap:^{ [ws convertScreen]; }];
    } else if ([type isEqualToString:@"touch"]) {
        [self buildTouch:s];
    } else if ([type isEqualToString:@"if"]) {
        [self buildIf:s];
    } else if ([type isEqualToString:@"goto"]) {
        RFSection *g = [self section:@"Go To" footer:@"Jumps back (or ahead) to that step. Jumping back makes a loop: the steps from there to here run the chosen number of times in total."];
        [self add:ValueCell(@"Go To", DestText(self.steps, s, @"target", @"label"), YES) to:g tap:^{
            PickStep(ws, ws.steps, ws.index, ^(NSString *sid) { ws.step[@"target"] = sid; [ws.step removeObjectForKey:@"label"]; [ws save]; [ws rebuild]; });
        }];
        NSInteger mx = [s[@"max"] integerValue];
        double times = mx == 0 ? 0 : mx < 0 ? 1 : mx + 1;
        [self add:StepperCell(@"Repeat", times, 0, 9999, 1, ^NSString *(double v) { return v == 0 ? @"Forever" : [NSString stringWithFormat:@"%.0f×", v]; }, ^(double v) {
            NSInteger t = (NSInteger)v;
            ws.step[@"max"] = @(t == 0 ? 0 : t == 1 ? -1 : t - 1);   // jumps = times - 1; 0 = no limit; -1 = never
            [ws save];
        }) to:g tap:nil];
    } else if ([type isEqualToString:@"loop"]) {
        [self buildLoop:s];
    } else if ([type isEqualToString:@"loopEnd"]) {
        NSNumber *b = LoopPairs(self.steps)[@(self.index)];
        [self section:@"Loop End" footer:b ? [NSString stringWithFormat:@"Closes the loop that begins at item %ld. Its repeat count and condition are set on the Loop Begin.", (long)b.integerValue + 1] : @"There's no Loop Begin above it."];
    } else if ([type isEqualToString:@"wait"]) {
        RFSection *w = [self section:@"Wait" footer:nil];
        [self add:StepperCell(@"Seconds", [s[@"seconds"] doubleValue], 0, 3600, 0.5, ^NSString *(double v) { return Secs(v); }, ^(double v) {
            ws.step[@"seconds"] = @(v); [ws save];
        }) to:w tap:nil];
    }

    RFSection *more = [self section:nil footer:nil];
    [self add:ButtonCell(@"Duplicate Step", NO) to:more tap:^{
        NSData *d = [NSJSONSerialization dataWithJSONObject:ws.step options:0 error:nil];
        NSMutableDictionary *copy = [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil];
        if ([copy[@"name"] length]) copy[@"name"] = [copy[@"name"] stringByAppendingString:@" copy"];
        copy[@"id"] = RFNewStepID();
        [ws.steps insertObject:copy atIndex:ws.index + 1];
        [ws save];
        [ws.navigationController popViewControllerAnimated:YES];
    }];
    [self add:ButtonCell(@"Delete Step", YES) to:more tap:^{
        [ws.steps removeObjectAtIndex:ws.index];
        [ws save];
        [ws.navigationController popViewControllerAnimated:YES];
    }];
}

- (void)buildTouch:(NSMutableDictionary *)s {
    __weak typeof(self) ws = self;
    [self buildPosition:s];
    if (![self shotPath] && ![s[@"cond"][@"piece"] length]) {
        [self section:@"Image" footer:@"This touch has no screen picture, so it can't wait for an image. Choose one below, or record with Settings → Save Screens While Recording on."];
        return;
    }
    if (![s[@"cond"] isKindOfClass:NSMutableDictionary.class])
        s[@"cond"] = [@{@"on": @NO, @"search": @NO, @"threshold": @0.9, @"timeout": @5, @"tapFound": @YES, @"fail": @(RFFailStop)} mutableCopy];
    NSMutableDictionary *c = s[@"cond"];
    if (![c[@"rect"] isKindOfClass:NSArray.class]) c[@"rect"] = [self boxAroundTouch:90];
    BOOL on = [c[@"on"] boolValue];
    RFSection *img = [self section:@"Image" footer:on ?
        @"Before touching, Reflex waits until the screen shows what's in the yellow box. Tap the picture, then Box, to draw it exactly." :
        @"Wait until the screen shows something before touching."];
    [self add:SwitchCell(@"Wait for Image", on, ^(BOOL v) { c[@"on"] = @(v); [ws save]; [ws rebuild]; }) to:img tap:nil];
    if (!on) return;
    [self add:SegmentCell(@[@"Same Place", @"Anywhere"], [c[@"search"] boolValue] ? 1 : 0, ^(NSInteger i) { c[@"search"] = @(i == 1); [ws save]; [ws rebuild]; }) to:img tap:nil];
    [self add:SliderCell(@"Similarity", [c[@"threshold"] doubleValue] * 100, 50, 100, ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f%%", v]; }, ^(double v) {
        c[@"threshold"] = @(round(v) / 100.0); [ws save];
    }) to:img tap:nil];
    [self add:StepperCell(@"Wait Up To", [c[@"timeout"] doubleValue], 0, 120, 1, ^NSString *(double v) { return v == 0 ? @"Check once" : [NSString stringWithFormat:@"%.0f s", v]; }, ^(double v) {
        c[@"timeout"] = @(v); [ws save];
    }) to:img tap:nil];
    if ([c[@"search"] boolValue])
        [self add:SwitchCell(@"Touch Where Found", [c[@"tapFound"] boolValue], ^(BOOL v) { c[@"tapFound"] = @(v); [ws save]; }) to:img tap:nil];
    int fail = [c[@"fail"] intValue];
    RFSection *f = [self section:@"If Not Found" footer:@"Abort ends the replay. Skip leaves out this touch. Continue touches anyway. Go To jumps to a step. Finish ends this run (Repeat goes on)."];
    [self add:SegmentCell(@[@"Abort", @"Skip", @"Go on", @"Go To", @"Finish"], fail, ^(NSInteger i) { c[@"fail"] = @(i); [ws save]; [ws rebuild]; }) to:f tap:nil];
    if (fail == RFFailGoto)
        [self add:ValueCell(@"Go To", DestText(self.steps, c, @"failTarget", @"failLabel"), YES) to:f tap:^{
            PickStep(ws, ws.steps, ws.index, ^(NSString *sid) { c[@"failTarget"] = sid; [c removeObjectForKey:@"failLabel"]; [ws save]; [ws rebuild]; });
        }];
}

// Where the touch goes, in screen points (portrait), editable as numbers.
// A tap or long press keeps its shape when moved; a swipe becomes a straight line from start to end.
- (void)buildPosition:(NSMutableDictionary *)s {
    __weak typeof(self) ws = self;
    CGSize scr = [self screen];
    NSArray *pts = s[@"points"];
    if (!pts.count) return;
    NSString *kind = [RFStore kindOf:s];
    BOOL swipe = [kind isEqualToString:@"Swipe"];
    NSArray *p0 = pts.firstObject, *p1 = pts.lastObject;
    double dur = [RFStore durationOf:s];
    RFSection *pos = [self section:swipe ? @"Swipe" : @"Touch"
                            footer:swipe ? [NSString stringWithFormat:@"Points on a %.0f × %.0f screen (0,0 is the top left). Changing a number makes the swipe a straight line.", scr.width, scr.height] :
                                           [NSString stringWithFormat:@"Points on a %.0f × %.0f screen (0,0 is the top left).", scr.width, scr.height]];
    void (^setLine)(double, double, double, double, double) = ^(double x0, double y0, double x1, double y1, double d) {
        ws.step[@"points"] = RFSwipePoints(MIN(1, MAX(0, x0 / scr.width)), MIN(1, MAX(0, y0 / scr.height)),
                                           MIN(1, MAX(0, x1 / scr.width)), MIN(1, MAX(0, y1 / scr.height)), d);
        ws.step[@"swipe"] = @YES;   // stays a swipe however short it gets
        [ws save]; [ws rebuild];
    };
    if (swipe) {
        double x0 = [p0[1] doubleValue] * scr.width, y0 = [p0[2] doubleValue] * scr.height, x1 = [p1[1] doubleValue] * scr.width, y1 = [p1[2] doubleValue] * scr.height;
        [self add:NumberCell(@"Start X", x0, @"pt", ^(double v) { setLine(v, y0, x1, y1, dur); }) to:pos tap:nil];
        [self add:NumberCell(@"Start Y", y0, @"pt", ^(double v) { setLine(x0, v, x1, y1, dur); }) to:pos tap:nil];
        [self add:NumberCell(@"End X", x1, @"pt", ^(double v) { setLine(x0, y0, v, y1, dur); }) to:pos tap:nil];
        [self add:NumberCell(@"End Y", y1, @"pt", ^(double v) { setLine(x0, y0, x1, v, dur); }) to:pos tap:nil];
        [self add:NumberCell(@"Duration", dur, @"s", ^(double v) { setLine(x0, y0, x1, y1, MAX(0.05, v)); }) to:pos tap:nil];
    } else {
        double x = [p0[1] doubleValue] * scr.width, y = [p0[2] doubleValue] * scr.height;
        void (^moveTo)(double, double) = ^(double nx, double ny) {
            double dx = nx / scr.width - [p0[1] doubleValue], dy = ny / scr.height - [p0[2] doubleValue];
            NSMutableArray *m = [NSMutableArray array];
            for (NSArray *p in ws.step[@"points"]) [m addObject:@[p[0], @(MIN(1, MAX(0, [p[1] doubleValue] + dx))), @(MIN(1, MAX(0, [p[2] doubleValue] + dy)))]];
            ws.step[@"points"] = m; [ws save]; [ws rebuild];
        };
        [self add:NumberCell(@"X", x, @"pt", ^(double v) { moveTo(v, y); }) to:pos tap:nil];
        [self add:NumberCell(@"Y", y, @"pt", ^(double v) { moveTo(x, v); }) to:pos tap:nil];
        [self add:NumberCell(@"Hold", dur, @"s", ^(double v) {
            v = MAX(0.02, v);
            NSArray *old = ws.step[@"points"];
            double d0 = MAX(0.001, [RFStore durationOf:ws.step]);
            NSMutableArray *m = [NSMutableArray array];
            if (old.count < 2) { [m addObject:old.firstObject]; [m addObject:@[@(v), old.firstObject[1], old.firstObject[2]]]; }
            else for (NSArray *p in old) [m addObject:@[@(round([p[0] doubleValue] / d0 * v * 1000) / 1000), p[1], p[2]]];
            ws.step[@"points"] = m; [ws save]; [ws rebuild];
        }) to:pos tap:nil];
    }
    [self add:ButtonCell(@"Place Tap on Screenshot…", NO) to:pos tap:^{
        PresentZoom(ws, [ws shotImage], [ws screen], ws.step[@"points"], nil, NO, NO, ^(NSArray *p, NSArray *r) {
            if (p) { ws.step[@"points"] = [p mutableCopy]; [ws.step removeObjectForKey:@"swipe"]; [ws save]; [ws rebuild]; }
        });
    }];
    [self add:ButtonCell(@"Draw Swipe on Screenshot…", NO) to:pos tap:^{
        PresentSwipe(ws, [ws shotImage], [ws screen], ws.step[@"points"], swipe ? dur : 0.3, ^(NSArray *p) {
            if (p) { ws.step[@"points"] = [p mutableCopy]; ws.step[@"swipe"] = @YES; [ws save]; [ws rebuild]; }
        });
    }];
}

- (void)buildLoop:(NSMutableDictionary *)s {
    __weak typeof(self) ws = self;
    NSNumber *e = LoopPairs(self.steps)[@(self.index)];
    RFSection *c = [self section:@"Loop Begin"
                          footer:!e ? @"Add a Loop End below it (Insert → Loop adds both)." : e.integerValue > self.index + 1 ?
                                  [NSString stringWithFormat:@"Repeats items %ld–%ld, the ones between this and its Loop End (item %ld). Drag items in or out in the list.", (long)self.index + 2, (long)e.integerValue, (long)e.integerValue + 1] :
                                  @"Drag the items to repeat between this and its Loop End in the list."];
    [self add:StepperCell(@"Repeat", [s[@"count"] doubleValue], 0, 9999, 1, ^NSString *(double v) { return v == 0 ? @"No limit" : [NSString stringWithFormat:@"%.0f×", v]; }, ^(double v) {
        ws.step[@"count"] = @((NSInteger)v); [ws save];
    }) to:c tap:nil];
    NSArray *modes = @[@"none", @"found", @"missing"];
    NSInteger mi = [modes indexOfObject:s[@"while"] ?: @"none"];
    RFSection *w = [self section:@"Condition" footer:@"\"While Shown\" repeats while the boxed image is on screen, \"Until Shown\" repeats until it appears. It's checked before each round."];
    [self add:SegmentCell(@[@"Always", @"While Shown", @"Until Shown"], mi == NSNotFound ? 0 : mi, ^(NSInteger i) {
        ws.step[@"while"] = modes[i];
        if (i > 0 && ![ws.step[@"rect"] isKindOfClass:NSArray.class]) {
            CGSize scr = [ws screen];
            double bw = 120 / scr.width, bh = 120 / scr.height;
            ws.step[@"rect"] = @[@(0.5 - bw / 2), @(0.5 - bh / 2), @(bw), @(bh)];
            ws.step[@"search"] = @YES; ws.step[@"threshold"] = @0.9;
        }
        [ws save]; [ws rebuild];
    }) to:w tap:nil];
    if (mi != NSNotFound && mi > 0) {
        [self add:SegmentCell(@[@"Same Place", @"Anywhere"], [s[@"search"] boolValue] ? 1 : 0, ^(NSInteger i) { ws.step[@"search"] = @(i == 1); [ws save]; }) to:w tap:nil];
        [self add:SliderCell(@"Similarity", (s[@"threshold"] ? [s[@"threshold"] doubleValue] : 0.9) * 100, 50, 100, ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f%%", v]; }, ^(double v) {
            ws.step[@"threshold"] = @(round(v) / 100.0); [ws save];
        }) to:w tap:nil];
    }
}

- (void)buildIf:(NSMutableDictionary *)s {
    __weak typeof(self) ws = self;
    if (![s[@"found"] isKindOfClass:NSMutableDictionary.class]) s[@"found"] = [@{@"do": @"tap"} mutableCopy];
    if (![s[@"missing"] isKindOfClass:NSMutableDictionary.class]) s[@"missing"] = [@{@"do": @"next"} mutableCopy];
    RFSection *img = [self section:@"Image Check" footer:@"Looks for what's in the yellow box. Tap the picture to draw the box. \"Anywhere\" also finds it if it moved."];
    [self add:SegmentCell(@[@"Same Place", @"Anywhere"], [s[@"search"] boolValue] ? 1 : 0, ^(NSInteger i) { ws.step[@"search"] = @(i == 1); [ws save]; }) to:img tap:nil];
    [self add:SliderCell(@"Similarity", (s[@"threshold"] ? [s[@"threshold"] doubleValue] : 0.9) * 100, 50, 100, ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f%%", v]; }, ^(double v) {
        ws.step[@"threshold"] = @(round(v) / 100.0); [ws save];
    }) to:img tap:nil];
    [self add:StepperCell(@"Wait Up To", [s[@"timeout"] doubleValue], 0, 120, 1, ^NSString *(double v) { return v == 0 ? @"Check once" : [NSString stringWithFormat:@"%.0f s", v]; }, ^(double v) {
        ws.step[@"timeout"] = @(v); [ws save];
    }) to:img tap:nil];

    NSArray *foundOpts = @[@"next", @"tap", @"goto", @"stop", @"finish"];
    NSInteger fi = [foundOpts indexOfObject:s[@"found"][@"do"] ?: @"tap"];
    RFSection *fs = [self section:@"When Found (success)" footer:@"Tap touches the middle of the box, where the image was found. Go To can tap it first, then jump. Abort ends the replay; Finish ends this run."];
    [self add:SegmentCell(@[@"Next", @"Tap", @"Go To", @"Abort", @"Finish"], fi == NSNotFound ? 1 : fi, ^(NSInteger i) {
        ws.step[@"found"][@"do"] = foundOpts[i]; [ws save]; [ws rebuild];
    }) to:fs tap:nil];
    if ([s[@"found"][@"do"] isEqualToString:@"goto"])
        [self add:SwitchCell(@"Tap It First", [s[@"found"][@"tap"] boolValue], ^(BOOL on) { ws.step[@"found"][@"tap"] = @(on); [ws save]; }) to:fs tap:nil];
    if ([s[@"found"][@"do"] isEqualToString:@"goto"])
        [self add:ValueCell(@"Go To", DestText(self.steps, s[@"found"], @"target", @"label"), YES) to:fs tap:^{
            PickStep(ws, ws.steps, ws.index, ^(NSString *sid) { ws.step[@"found"][@"target"] = sid; [ws.step[@"found"] removeObjectForKey:@"label"]; [ws save]; [ws rebuild]; });
        }];

    NSArray *missOpts = @[@"next", @"goto", @"stop", @"finish"];
    NSInteger mi = [missOpts indexOfObject:s[@"missing"][@"do"] ?: @"next"];
    RFSection *ms = [self section:@"When Not Found (fail)" footer:nil];
    [self add:SegmentCell(@[@"Next", @"Go To", @"Abort", @"Finish"], mi == NSNotFound ? 0 : mi, ^(NSInteger i) {
        ws.step[@"missing"][@"do"] = missOpts[i]; [ws save]; [ws rebuild];
    }) to:ms tap:nil];
    if ([s[@"missing"][@"do"] isEqualToString:@"goto"])
        [self add:ValueCell(@"Go To", DestText(self.steps, s[@"missing"], @"target", @"label"), YES) to:ms tap:^{
            PickStep(ws, ws.steps, ws.index, ^(NSString *sid) { ws.step[@"missing"][@"target"] = sid; [ws.step[@"missing"] removeObjectForKey:@"label"]; [ws save]; [ws rebuild]; });
        }];
    BOOL jumps = [s[@"found"][@"do"] isEqualToString:@"goto"] || [s[@"missing"][@"do"] isEqualToString:@"goto"];
    if (jumps) {
        RFSection *mx = [self section:nil footer:@"\"At Most\" limits how many times this check jumps (0 = no limit), so a loop made with it ends by itself."];
        [self add:StepperCell(@"At Most", [s[@"max"] doubleValue], 0, 9999, 1, ^NSString *(double v) { return v == 0 ? @"No limit" : [NSString stringWithFormat:@"%.0f×", v]; }, ^(double v) {
            ws.step[@"max"] = @((NSInteger)v); [ws save];
        }) to:mx tap:nil];
    }
}
@end

#pragma mark - Sequence editor (like FRep2's Edit Sequence)

// The steps on the left as numbered items: a status mark at the left end (tap it to skip / unskip),
// the function icon with its success destination (bottom left) and fail destination (bottom right),
// loop contents indented under their Loop/Section item, jumps drawn as arrows in the margin.
// The right column shows the selected item. Hold an item for its menu (insert, jump, select contents,
// edit, duplicate, adjust wait / timeout, skip, delete). Undo keeps every change.
static UIColor *Hex(uint32_t h) { return [UIColor colorWithRed:((h >> 16) & 255) / 255.0 green:((h >> 8) & 255) / 255.0 blue:(h & 255) / 255.0 alpha:1]; }
// one colour for dark mode, another for light
static UIColor *Dyn(uint32_t dark, uint32_t light) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) { return Hex(t.userInterfaceStyle == UIUserInterfaceStyleLight ? light : dark); }];
}

static NSString *StepSymbol(NSDictionary *s) {
    NSString *type = s[@"type"] ?: @"touch";
    if ([type isEqualToString:@"if"]) return @"eye.fill";
    if ([type isEqualToString:@"label"]) return @"flag.fill";
    if ([type isEqualToString:@"goto"]) return @"arrow.uturn.up";
    if ([type isEqualToString:@"wait"]) return @"pause.fill";
    if ([type isEqualToString:@"screen"]) return @"camera.fill";
    if ([type isEqualToString:@"stop"]) return @"xmark.octagon.fill";
    if ([type isEqualToString:@"finish"]) return @"flag.checkered";
    if ([type isEqualToString:@"loop"]) return @"repeat";
    if ([type isEqualToString:@"loopEnd"]) return @"arrow.uturn.left";
    NSString *k = [RFStore kindOf:s];
    return [k isEqualToString:@"Swipe"] ? @"hand.draw.fill" : [k isEqualToString:@"Long Press"] ? @"hand.point.up.fill" : @"hand.tap.fill";
}
// FRep-style loop arrows, drawn as shapes at the screen's resolution.
// Start Loop: goes up, over and down (↴). End Loop: comes up from below and turns back up.
static UIImage *LoopArrow(BOOL begin, CGFloat side) {
    static NSMutableDictionary *cache;
    if (!cache) cache = [NSMutableDictionary dictionary];
    NSString *key = [NSString stringWithFormat:@"%d/%.0f", begin, side];
    if (cache[key]) return cache[key];
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
    f.opaque = NO;
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
        CGFloat u = side / 44.0, lw = 5 * u;
        UIColor *col = Hex(0xF2A20C);
        UIBezierPath *p = [UIBezierPath bezierPath];
        CGPoint tip; CGFloat dir;   // arrowhead
        if (begin) {
            [p moveToPoint:CGPointMake(9 * u, 34 * u)];
            [p addLineToPoint:CGPointMake(9 * u, 18 * u)];
            [p addArcWithCenter:CGPointMake(19 * u, 18 * u) radius:10 * u startAngle:M_PI endAngle:0 clockwise:YES];
            [p addLineToPoint:CGPointMake(29 * u, 27 * u)];
            tip = CGPointMake(29 * u, 37 * u); dir = M_PI_2;   // pointing down
        } else {
            [p moveToPoint:CGPointMake(35 * u, 8 * u)];
            [p addLineToPoint:CGPointMake(35 * u, 24 * u)];
            [p addArcWithCenter:CGPointMake(25 * u, 24 * u) radius:10 * u startAngle:0 endAngle:M_PI clockwise:YES];
            [p addLineToPoint:CGPointMake(15 * u, 17 * u)];
            tip = CGPointMake(15 * u, 7 * u); dir = -M_PI_2;   // pointing up
        }
        p.lineWidth = lw;
        p.lineCapStyle = kCGLineCapRound;
        p.lineJoinStyle = kCGLineJoinRound;
        [col setStroke];
        [p stroke];
        CGFloat hl = 11 * u, hw = 8 * u;
        CGPoint back = CGPointMake(tip.x - cos(dir) * hl, tip.y - sin(dir) * hl);
        UIBezierPath *h = [UIBezierPath bezierPath];
        [h moveToPoint:tip];
        [h addLineToPoint:CGPointMake(back.x + sin(dir) * hw, back.y - cos(dir) * hw)];
        [h addLineToPoint:CGPointMake(back.x - sin(dir) * hw, back.y + cos(dir) * hw)];
        [h closePath];
        h.lineJoinStyle = kCGLineJoinRound;
        h.lineWidth = 2 * u;
        [col setFill];
        [h fill];
        [h stroke];
    }];
    cache[key] = img;
    return img;
}
static UIColor *StepColor(NSDictionary *s) {
    NSString *type = s[@"type"] ?: @"touch";
    if ([type isEqualToString:@"if"]) return Hex(0x2A3BAE);
    if ([type isEqualToString:@"label"]) return Hex(0x2FB66A);
    if ([type isEqualToString:@"goto"] || [type isEqualToString:@"wait"] || [type isEqualToString:@"loop"] || [type isEqualToString:@"loopEnd"]) return Hex(0xF2A20C);
    if ([type isEqualToString:@"screen"]) return Hex(0x6B7280);
    if ([type isEqualToString:@"stop"] || [type isEqualToString:@"finish"]) return Hex(0xE5484D);
    return Hex(0x1A73D9);
}
// Small picture for menus: the item's screenshot crop, the loop arrow, or its symbol in its colour.
static UIImage *StepMenuImage(NSString *rid, NSDictionary *s) {
    NSString *type = s[@"type"] ?: @"touch";
    if ([type isEqualToString:@"loop"] || [type isEqualToString:@"loopEnd"])
        return [LoopArrow([type isEqualToString:@"loop"], 30) imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    UIImage *crop = rid ? [RFStore cropFor:rid step:s size:30] : nil;
    if (crop) {
        UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat];
        f.opaque = NO;
        crop = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(30, 30) format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) {
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 30, 30) cornerRadius:6] addClip];
            [crop drawInRect:CGRectMake(0, 0, 30, 30)];
        }];
        return [crop imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    }
    return [[UIImage systemImageNamed:StepSymbol(s)] imageWithTintColor:StepColor(s) renderingMode:UIImageRenderingModeAlwaysOriginal];
}

// Every jump: from step -> to step. kind 0 success / go to (orange), 1 fail (red), 2 loop back (orange, dashed)
typedef struct { NSInteger from, to; int kind; } RFJump;
static NSInteger ResolveDest(NSArray *steps, NSDictionary *labels, NSString *target, NSString *label) {
    NSInteger i = IndexOfStep(steps, target);
    if (i != NSNotFound) return i;
    NSNumber *l = labels[label ?: @""];
    return l ? l.integerValue : NSNotFound;
}
static NSArray<NSValue *> *JumpsOf(NSArray *steps) {
    NSMutableDictionary *labels = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < steps.count; i++)
        if ([steps[i][@"type"] isEqualToString:@"label"] && [steps[i][@"name"] length]) labels[steps[i][@"name"]] = @(i);
    NSMutableArray *out = [NSMutableArray array];
    void (^add)(NSInteger, NSInteger, int) = ^(NSInteger from, NSInteger to, int kind) {
        if (to == NSNotFound) return;
        RFJump j = {from, to, kind};
        [out addObject:[NSValue valueWithBytes:&j objCType:@encode(RFJump)]];
    };
    for (NSUInteger i = 0; i < steps.count; i++) {
        NSDictionary *s = steps[i];
        NSString *t = s[@"type"];
        if ([t isEqualToString:@"goto"]) add(i, ResolveDest(steps, labels, s[@"target"], s[@"label"]), 0);
        else if ([t isEqualToString:@"if"]) {
            if ([s[@"found"][@"do"] isEqualToString:@"goto"]) add(i, ResolveDest(steps, labels, s[@"found"][@"target"], s[@"found"][@"label"]), 0);
            if ([s[@"missing"][@"do"] isEqualToString:@"goto"]) add(i, ResolveDest(steps, labels, s[@"missing"][@"target"], s[@"missing"][@"label"]), 1);
        } else if ([t isEqualToString:@"touch"] && [s[@"cond"][@"fail"] intValue] == RFFailGoto && [s[@"cond"][@"on"] boolValue])
            add(i, ResolveDest(steps, labels, s[@"cond"][@"failTarget"], s[@"cond"][@"failLabel"]), 1);
    }
    [LoopPairs(steps) enumerateKeysAndObjectsUsingBlock:^(NSNumber *a, NSNumber *b, BOOL *stop) {
        if ([steps[a.integerValue][@"type"] isEqualToString:@"loopEnd"]) add(a.integerValue, b.integerValue, 2);   // End -> Begin
    }];
    return out;
}
// how deep each step sits in loops (for the indent); Begin and End sit at the loop's own level
static NSArray<NSNumber *> *DepthsOf(NSArray *steps) {
    NSMutableArray *d = [NSMutableArray array];
    NSInteger depth = 0;
    NSDictionary *pairs = LoopPairs(steps);
    for (NSUInteger i = 0; i < steps.count; i++) {
        NSString *t = steps[i][@"type"];
        if ([t isEqualToString:@"loopEnd"] && pairs[@(i)]) depth = MAX(0, depth - 1);
        [d addObject:@(depth)];
        if ([t isEqualToString:@"loop"] && pairs[@(i)]) depth++;
    }
    return d;
}
// small destination marks: success (bottom left) and fail (bottom right)
static NSString *DestMark(NSArray *steps, NSDictionary *d, NSString *targetKey, NSString *labelKey, NSString *what) {
    if ([what isEqualToString:@"stop"]) return @"⛔";
    if ([what isEqualToString:@"finish"]) return @"■";
    if ([what isEqualToString:@"tap"]) return @"✋";
    if ([what isEqualToString:@"goto"]) {
        NSMutableDictionary *labels = [NSMutableDictionary dictionary];
        for (NSUInteger i = 0; i < steps.count; i++) if ([steps[i][@"type"] isEqualToString:@"label"] && [steps[i][@"name"] length]) labels[steps[i][@"name"]] = @(i);
        NSInteger t = ResolveDest(steps, labels, d[targetKey], d[labelKey]);
        return t == NSNotFound ? @"→?" : [NSString stringWithFormat:@"→%ld", (long)t + 1];
    }
    return @"";
}

@interface RFStepCard : UITableViewCell
@property (nonatomic, strong) UIView *card, *iconBg, *strip;
@property (nonatomic, strong) UIImageView *icon, *thumb;
@property (nonatomic, strong) UILabel *number, *title, *detail, *ok, *fail, *count;
@property (nonatomic) NSInteger depth;
@property (nonatomic) int loopIcon;   // 1 Start Loop, 2 End Loop
@property (nonatomic, copy) void (^onStrip)(void);
@property (nonatomic, copy) void (^onPen)(void);   // tapping the picture: opens the editor
@property (nonatomic, strong) UIButton *pen;
@end
@implementation RFStepCard
- (UILabel *)mark {
    UILabel *l = [UILabel new];
    l.font = [UIFont systemFontOfSize:10 weight:UIFontWeightHeavy];
    l.textAlignment = NSTextAlignmentCenter;
    l.layer.cornerRadius = 6;
    l.clipsToBounds = YES;
    [self.card addSubview:l];
    return l;
}
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:style reuseIdentifier:rid])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.card = [UIView new];
        self.card.backgroundColor = Dyn(0x2B3038, 0xFFFFFF);
        self.card.layer.cornerRadius = 6;
        self.card.layer.borderWidth = 2;
        [self.contentView addSubview:self.card];
        self.strip = [UIView new];
        self.strip.layer.cornerRadius = 2;
        [self.card addSubview:self.strip];
        UIButton *hit = [UIButton buttonWithType:UIButtonTypeCustom];
        hit.tag = 9;
        [hit addTarget:self action:@selector(stripTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.card addSubview:hit];
        self.number = [UILabel new];
        self.number.font = [UIFont monospacedDigitSystemFontOfSize:18 weight:UIFontWeightBold];
        self.number.textColor = UIColor.labelColor;
        self.number.textAlignment = NSTextAlignmentRight;
        [self.card addSubview:self.number];
        self.thumb = [UIImageView new];
        self.thumb.contentMode = UIViewContentModeScaleAspectFill;
        self.thumb.layer.cornerRadius = 6;
        self.thumb.layer.borderWidth = 2;
        self.thumb.clipsToBounds = YES;
        [self.card addSubview:self.thumb];
        self.iconBg = [UIView new];
        [self.card addSubview:self.iconBg];
        self.icon = [UIImageView new];
        self.icon.tintColor = UIColor.whiteColor;
        self.icon.contentMode = UIViewContentModeCenter;
        [self.iconBg addSubview:self.icon];
        self.title = [UILabel new];
        self.title.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        self.title.textColor = UIColor.labelColor;
        [self.card addSubview:self.title];
        self.detail = [UILabel new];
        self.detail.font = [UIFont systemFontOfSize:11];
        self.detail.textColor = UIColor.secondaryLabelColor;
        self.detail.numberOfLines = 2;
        [self.card addSubview:self.detail];
        self.ok = [self mark];
        self.fail = [self mark];
        self.count = [self mark];
        self.pen = [UIButton buttonWithType:UIButtonTypeCustom];   // invisible, over the picture
        [self.pen addTarget:self action:@selector(penTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.card addSubview:self.pen];
    }
    return self;
}
- (void)stripTapped { if (self.onStrip) self.onStrip(); }
- (void)penTapped { if (self.onPen) self.onPen(); }
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize b = self.contentView.bounds.size;
    CGFloat indent = 22 + self.depth * 16;   // the arrows sit in the left margin; the right one matches it
    self.card.frame = CGRectMake(indent, 3, b.width - indent - 22, b.height - 6);
    CGSize c = self.card.bounds.size;
    self.strip.frame = CGRectMake(3, 6, 4, c.height - 12);
    [self.card viewWithTag:9].frame = CGRectMake(0, 0, 34, c.height);
    self.number.frame = CGRectMake(6, 0, 30, c.height);
    BOOL thumb = self.thumb.image != nil && !self.loopIcon;
    self.thumb.hidden = !thumb;
    CGRect iconArea = CGRectMake(40, (c.height - 44) / 2, 44, 44);
    self.thumb.frame = iconArea;
    self.iconBg.frame = thumb ? CGRectMake(CGRectGetMaxX(iconArea) - 16, iconArea.origin.y - 4, 20, 20) : iconArea;
    self.iconBg.layer.cornerRadius = thumb ? 10 : 8;
    self.icon.frame = self.iconBg.bounds;
    // destination marks on the icon's bottom corners
    [self.ok sizeToFit]; [self.fail sizeToFit]; [self.count sizeToFit];
    // destinations between the picture and the text: success (green) above, fail (red) below
    CGFloat ow = self.ok.text.length ? self.ok.bounds.size.width + 10 : 0, fw = self.fail.text.length ? self.fail.bounds.size.width + 10 : 0;
    CGFloat mw = self.loopIcon ? 0 : MAX(ow, fw), mh = 17, mid = c.height / 2;
    BOOL both = ow > 0 && fw > 0;
    CGFloat mx = CGRectGetMaxX(iconArea) + 8;
    self.ok.frame = CGRectMake(mx, both ? mid - mh - 2 : mid - mh / 2, ow, mh);
    self.fail.frame = CGRectMake(mx, both ? mid + 2 : mid - mh / 2, fw, mh);
    self.ok.layer.cornerRadius = self.fail.layer.cornerRadius = 6;
    CGFloat cw = self.count.text.length ? self.count.bounds.size.width + 8 : 0;
    CGFloat right = 0;
    self.count.frame = CGRectMake(c.width - cw - 6, 6, cw, 15);
    if (self.loopIcon) {   // number under the arrow's tail: bottom right on Start Loop, bottom left on End Loop
        UILabel *m = self.loopIcon == 1 ? self.fail : self.ok;
        [m sizeToFit];
        CGFloat w = m.bounds.size.width;
        m.frame = self.loopIcon == 1 ? CGRectMake(CGRectGetMaxX(iconArea) - w + 2, CGRectGetMaxY(iconArea) - 14, w, 16)
                                     : CGRectMake(iconArea.origin.x - 2, CGRectGetMaxY(iconArea) - 14, w, 16);
    }
    for (UIView *v in @[self.iconBg, self.ok, self.fail]) [self.card bringSubviewToFront:v];
    self.pen.hidden = self.onPen == nil;
    self.pen.frame = CGRectInset(iconArea, -4, -4);
    [self.card bringSubviewToFront:self.pen];
    CGFloat x = 92 + (mw > 0 ? mw + 8 : 0);   // text starts after the marks
    self.title.frame = CGRectMake(x, 7, c.width - x - right - cw - 10, 17);
    self.detail.frame = CGRectMake(x, 24, c.width - x - right - 6, c.height - 28);
}
@end

// Arrows for the jumps, in the steps list's left margin (scrolls with the list)
@interface RFJumpOverlay : UIView
@property (nonatomic, weak) UITableView *table;
@property (nonatomic, copy) NSArray<NSValue *> *jumps;
@property (nonatomic, copy) NSArray<NSNumber *> *depths;
@end
@implementation RFJumpOverlay
- (void)drawRect:(CGRect)rect {
    NSInteger rows = [self.table numberOfRowsInSection:0];
    int lane = 0;
    for (NSValue *v in self.jumps) {
        RFJump j; [v getValue:&j];
        if (j.from >= rows || j.to >= rows) continue;
        CGRect a = [self.table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:j.from inSection:0]];
        CGRect b = [self.table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:j.to inSection:0]];
        CGFloat ea = 22 + [self.depths[MIN(j.from, (NSInteger)self.depths.count - 1)] integerValue] * 16;
        CGFloat eb = 22 + [self.depths[MIN(j.to, (NSInteger)self.depths.count - 1)] integerValue] * 16;
        CGFloat x = 18 - (lane % 4) * 4, ya = CGRectGetMidY(a) + (j.kind == 1 ? 8 : j.kind == 2 ? 12 : -6), yb = CGRectGetMidY(b) + (j.kind == 2 ? -12 : 0);
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(ea, ya)];
        [p addLineToPoint:CGPointMake(x + 4, ya)];
        [p addQuadCurveToPoint:CGPointMake(x, ya + (yb > ya ? 4 : -4)) controlPoint:CGPointMake(x, ya)];
        [p addLineToPoint:CGPointMake(x, yb + (yb > ya ? -4 : 4))];
        [p addQuadCurveToPoint:CGPointMake(x + 4, yb) controlPoint:CGPointMake(x, yb)];
        [p addLineToPoint:CGPointMake(eb - 2, yb)];
        p.lineWidth = 2.5;
        p.lineCapStyle = kCGLineCapRound;
        p.lineJoinStyle = kCGLineJoinRound;
        if (j.kind == 2) { CGFloat dash[] = {5, 3}; [p setLineDash:dash count:2 phase:0]; }
        UIColor *col = j.kind == 1 ? Hex(0xE5484D) : Hex(0xF2A20C);
        [col setStroke];
        [p stroke];
        UIBezierPath *head = [UIBezierPath bezierPath];
        [head moveToPoint:CGPointMake(eb, yb)];
        [head addLineToPoint:CGPointMake(eb - 6, yb - 4)];
        [head addLineToPoint:CGPointMake(eb - 6, yb + 4)];
        [head closePath];
        [col setFill];
        [head fill];
        lane++;
    }
}
@end

// The right column: what the selected item does, with its picture and quick buttons.
@interface RFInfoPanel : UIScrollView
@property (nonatomic, strong) RFPreview *preview;
@property (nonatomic, strong) UILabel *title, *kind, *details, *empty;
@property (nonatomic, strong) UIButton *edit, *toggle, *add, *del;
@end
@implementation RFInfoPanel
- (UIButton *)button:(NSString *)t symbol:(NSString *)sym color:(UIColor *)c {
    UIButtonConfiguration *cfg = [UIButtonConfiguration filledButtonConfiguration];
    cfg.title = t;
    cfg.image = [UIImage systemImageNamed:sym];
    cfg.imagePadding = 6;
    cfg.baseBackgroundColor = c;
    cfg.baseForegroundColor = UIColor.whiteColor;
    cfg.cornerStyle = UIButtonConfigurationCornerStyleMedium;
    cfg.buttonSize = UIButtonConfigurationSizeSmall;
    UIButton *b = [UIButton buttonWithConfiguration:cfg primaryAction:nil];
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    [self addSubview:b];
    return b;
}
- (UILabel *)label:(CGFloat)size weight:(UIFontWeight)w alpha:(CGFloat)a {
    UILabel *l = [UILabel new];
    l.font = [UIFont systemFontOfSize:size weight:w];
    l.textColor = [UIColor colorWithWhite:1 alpha:a];
    l.numberOfLines = 0;
    [self addSubview:l];
    return l;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = Hex(0x1F252C);
        self.alwaysBounceVertical = YES;
        self.preview = [[RFPreview alloc] initWithFrame:CGRectZero];
        self.preview.backgroundColor = Hex(0x14181D);
        [self addSubview:self.preview];
        self.title = [self label:15 weight:UIFontWeightBold alpha:1];
        self.kind = [self label:12 weight:UIFontWeightSemibold alpha:0.6];
        self.details = [self label:12 weight:UIFontWeightRegular alpha:0.85];
        self.empty = [self label:13 weight:UIFontWeightMedium alpha:0.6];
        self.empty.text = @"Tap an item to see it here; tap it again to edit it.\n\nHold an item for its menu: insert after / before, jump, select contents, edit, duplicate, adjust wait, skip, delete.\n\nTap an item's number to skip it.";
        self.edit = [self button:@"Edit" symbol:@"pencil" color:Hex(0x1A73D9)];
        self.toggle = [self button:@"Skip" symbol:@"nosign" color:Hex(0x4B5563)];
        self.add = [self button:@"Insert After" symbol:@"plus" color:Hex(0xF2A20C)];
        self.add.showsMenuAsPrimaryAction = YES;
        self.del = [self button:@"Delete" symbol:@"trash" color:Hex(0xB4373B)];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width - 20, y = 10;
    if (!self.empty.hidden) {
        self.empty.frame = CGRectMake(10, y, w, [self.empty sizeThatFits:CGSizeMake(w, 1000)].height);
        y = CGRectGetMaxY(self.empty.frame) + 14;
        self.add.frame = CGRectMake(10, y, w, 34);
        self.contentSize = CGSizeMake(self.bounds.size.width, CGRectGetMaxY(self.add.frame) + 20);
        return;
    }
    if (!self.preview.hidden) {
        self.preview.frame = CGRectMake(10, y, w, MIN(w * 1.9, 330));
        y = CGRectGetMaxY(self.preview.frame) + 10;
    }
    for (UILabel *l in @[self.title, self.kind, self.details]) {
        l.frame = CGRectMake(10, y, w, [l sizeThatFits:CGSizeMake(w, 1000)].height);
        y = CGRectGetMaxY(l.frame) + 6;
    }
    y += 6;
    for (UIButton *b in @[self.edit, self.toggle, self.add, self.del]) { b.frame = CGRectMake(10, y, w, 34); y += 40; }
    self.contentSize = CGSizeMake(self.bounds.size.width, y + 10);
}
@end

@interface RFScriptEditor : UIViewController <UITableViewDataSource, UITableViewDelegate, UITableViewDragDelegate, UITableViewDropDelegate>
@property (nonatomic, strong) NSMutableDictionary *record;
@property (nonatomic, strong) NSMutableArray *steps;
@property (nonatomic, strong) NSMutableArray<NSData *> *undo;
@property (nonatomic, strong) UITableView *list;
@property (nonatomic, strong) RFJumpOverlay *overlay;
@property (nonatomic, strong) RFInfoPanel *info;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, copy) NSArray<NSNumber *> *depths;
@property (nonatomic) NSInteger selected;   // -1: none
@property (nonatomic) BOOL hideSkipped;
@property (nonatomic, strong) UIButton *menuAnchor;
@end

@implementation RFScriptEditor
- (CGSize)screen {
    NSArray *s = self.record[@"screen"];
    return s.count == 2 ? CGSizeMake([s[0] doubleValue], [s[1] doubleValue]) : UIScreen.mainScreen.bounds.size;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = Dyn(0x1B1F24, 0xF2F2F7);
    self.title = self.record[@"label"];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.undo = [NSMutableArray array];
    self.selected = -1;
    UIBarButtonItem *undo = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.uturn.backward"] style:UIBarButtonItemStylePlain target:self action:@selector(undoLast)];
    UIBarButtonItem *more = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"ellipsis.circle"] menu:[self topMenu]];
    self.navigationItem.rightBarButtonItems = @[more, undo];

    self.countLabel = [UILabel new];
    self.countLabel.textColor = UIColor.labelColor;
    self.countLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
    self.countLabel.backgroundColor = Dyn(0x39424E, 0xE5E5EA);
    self.countLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:self.countLabel];

    self.list = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.list.backgroundColor = Dyn(0x1B1F24, 0xF2F2F7);
    self.list.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.list.dataSource = self; self.list.delegate = self;
    self.list.dragDelegate = self; self.list.dropDelegate = self; self.list.dragInteractionEnabled = YES;
    self.list.rowHeight = 64;
    [self.list registerClass:RFStepCard.class forCellReuseIdentifier:@"step"];
    [self.view addSubview:self.list];
    self.menuAnchor = [UIButton buttonWithType:UIButtonTypeCustom];
    self.menuAnchor.frame = CGRectMake(0, 0, 1, 1);
    self.menuAnchor.alpha = 0.02;
    self.menuAnchor.menu = [UIMenu menuWithChildren:@[]];
    [self.view addSubview:self.menuAnchor];
    self.overlay = [RFJumpOverlay new];
    self.overlay.table = self.list;
    self.overlay.backgroundColor = UIColor.clearColor;
    self.overlay.userInteractionEnabled = NO;
    [self.list addSubview:self.overlay];

}
- (UIMenu *)topMenu {
    __weak typeof(self) ws = self;
    UIAction *skipVis = [UIAction actionWithTitle:@"Show / Hide Skipped" image:[UIImage systemImageNamed:@"eye.slash"] identifier:nil handler:^(UIAction *a) {
        ws.hideSkipped = !ws.hideSkipped; [ws reload];
    }];
    UIAction *reorder = [UIAction actionWithTitle:@"Move Items" image:[UIImage systemImageNamed:@"arrow.up.arrow.down"] identifier:nil handler:^(UIAction *a) {
        [ws.list setEditing:!ws.list.editing animated:YES];
    }];
    UIAction *waits = [UIAction actionWithTitle:@"Adjust All Waits…" image:[UIImage systemImageNamed:@"timer"] identifier:nil handler:^(UIAction *a) { [ws adjustAllWaits]; }];
    UIAction *unskip = [UIAction actionWithTitle:@"Unskip All" image:[UIImage systemImageNamed:@"checkmark.circle"] identifier:nil handler:^(UIAction *a) {
        [ws change:^{ for (NSMutableDictionary *s in ws.steps) [s removeObjectForKey:@"off"]; }];
    }];
    return [UIMenu menuWithTitle:@"" children:@[reorder, waits, skipVis, unskip]];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSMutableDictionary *fresh = [RFStore recordWithID:self.record[@"id"]];
    if (fresh) { self.record = fresh; self.steps = RFStepsOf(fresh); }
    self.overlay.hidden = ![[RFStore settings][@"jumpLines"] boolValue];   // Settings → Show Jump Lines
    [self reload];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGRect r = UIEdgeInsetsInsetRect(self.view.bounds, safe);
    // one column: the list uses the whole width
    self.countLabel.frame = CGRectMake(r.origin.x, r.origin.y, r.size.width, 40);
    self.list.frame = CGRectMake(r.origin.x, r.origin.y + 40, r.size.width, r.size.height - 40);
    [self layoutOverlay];
}
- (void)layoutOverlay {
    CGFloat h = MAX(self.list.contentSize.height, self.list.bounds.size.height);
    self.overlay.frame = CGRectMake(0, 0, 60, h);
    self.overlay.jumps = JumpsOf(self.steps);
    self.overlay.depths = self.depths;
    [self.list bringSubviewToFront:self.overlay];
    [self.overlay setNeedsDisplay];
}
- (void)reload {
    self.depths = DepthsOf(self.steps ?: @[]);
    self.countLabel.text = [NSString stringWithFormat:@"%lu items · %@", (unsigned long)self.steps.count, Secs([RFStore lengthOf:@{@"steps": self.steps ?: @[]}])];
    if (self.selected >= (NSInteger)self.steps.count) self.selected = (NSInteger)self.steps.count - 1;
    [self.list reloadData];
    [self.list layoutIfNeeded];
    [self layoutOverlay];
    [self showInfo];
}
- (void)snapshot {
    NSData *d = [NSJSONSerialization dataWithJSONObject:self.steps options:0 error:nil];
    if (d) [self.undo addObject:d];
    if (self.undo.count > 60) [self.undo removeObjectAtIndex:0];
}
- (void)save {
    self.record[@"steps"] = self.steps;
    [RFStore saveRecord:self.record];
    [self reload];
}
- (void)change:(void (^)(void))block { [self snapshot]; block(); [self save]; }
- (void)undoLast {
    NSData *d = self.undo.lastObject;
    if (!d) return;
    [self.undo removeLastObject];
    self.steps = [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil] ?: [NSMutableArray array];
    [self save];
}

#pragma mark items in and out
- (void)insertStep:(NSMutableDictionary *)st at:(NSInteger)i joinAfter:(NSInteger)after {
    if (![st[@"id"] length]) st[@"id"] = RFNewStepID();
    [self.steps insertObject:st atIndex:MIN(MAX(0, i), (NSInteger)self.steps.count)];
}
- (void)removeStepAt:(NSInteger)i {
    NSNumber *partner = LoopPairs(self.steps)[@(i)];
    if (partner) {   // a loop goes as a pair (the items between stay)
        NSInteger a = MAX(i, partner.integerValue), b = MIN(i, partner.integerValue);
        [self.steps removeObjectAtIndex:a];
        [self.steps removeObjectAtIndex:b];
        return;
    }
    [self.steps removeObjectAtIndex:i];
}
- (void)moveStepFrom:(NSInteger)from to:(NSInteger)to {
    NSMutableDictionary *st = self.steps[from];
    [self.steps removeObjectAtIndex:from];
    [self.steps insertObject:st atIndex:MIN(MAX(0, to), (NSInteger)self.steps.count)];
}
- (NSMutableDictionary *)copyOf:(NSDictionary *)st {
    NSData *d = [NSJSONSerialization dataWithJSONObject:st options:0 error:nil];
    NSMutableDictionary *c = [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil];
    c[@"id"] = RFNewStepID();
    return c;
}

- (NSString *)lastShot {
    NSInteger from = self.selected >= 0 ? self.selected : (NSInteger)self.steps.count - 1;
    for (NSInteger i = MIN(from, (NSInteger)self.steps.count - 1); i >= 0; i--) if (self.steps[i][@"shot"]) return self.steps[i][@"shot"];
    NSString *mine = [RFStore shotsIn:self.record[@"id"]].lastObject;
    if (mine) return mine;
    NSDictionary *e = [RFStore shotsForApp:self.record[@"app"] current:self.record[@"id"]].lastObject;
    return e ? [RFStore importShot:e[@"file"] from:e[@"rid"] into:self.record[@"id"]] : nil;
}
- (NSArray *)centerBox:(double)pts {
    CGSize scr = [self screen];
    double w = pts / scr.width, h = pts / scr.height;
    return @[@(0.5 - w / 2), @(0.5 - h / 2), @(w), @(h)];
}

#pragma mark presets (the "Insert" list)
- (NSArray<NSDictionary *> *)presetList {
    return @[
        @{@"p": @0, @"t": @"Touch Screen", @"d": @"A tap, placed on a screenshot", @"i": @"hand.tap.fill", @"c": @0x1A73D9},
        @{@"p": @9, @"t": @"Swipe", @"d": @"Drawn on a screenshot, fine-tune by numbers", @"i": @"hand.draw.fill", @"c": @0x1A73D9},
        @{@"p": @1, @"t": @"Image: Tap It", @"d": @"Find it (anywhere, 90%), tap it", @"i": @"eye.fill", @"c": @0x2A3BAE},
        @{@"p": @2, @"t": @"Image: Branch", @"d": @"Found → go to item, else → next", @"i": @"eye.trianglebadge.exclamationmark.fill", @"c": @0x2A3BAE},
        @{@"p": @3, @"t": @"Loop", @"d": @"Begin + End: items dragged between them repeat N times", @"i": @"repeat", @"c": @0xF2A20C},
        @{@"p": @4, @"t": @"Loop While Image Shown", @"d": @"Begin + End: repeat while it's on screen", @"i": @"repeat.circle.fill", @"c": @0xF2A20C},
        @{@"p": @5, @"t": @"Wait", @"d": @"Pause 1 s", @"i": @"pause.fill", @"c": @0xF2A20C},
        @{@"p": @6, @"t": @"Go To Item", @"d": @"Jump to another item", @"i": @"arrow.uturn.up", @"c": @0xF2A20C},
        @{@"p": @7, @"t": @"Finish", @"d": @"End this run (Repeat goes on)", @"i": @"flag.checkered", @"c": @0xE5484D},
        @{@"p": @8, @"t": @"Abort", @"d": @"Stop the replay", @"i": @"xmark.octagon.fill", @"c": @0xE5484D},
    ];
}
- (NSMutableDictionary *)makePreset:(NSInteger)p {
    NSString *shot = [self lastShot];
    NSMutableDictionary *st = nil;
    switch (p) {
        case 0: st = [@{@"type": @"touch", @"name": @"", @"delay": @1.0, @"points": [@[@[@0, @0.5, @0.5], @[@0.08, @0.5, @0.5]] mutableCopy]} mutableCopy]; break;
        case 1: case 2:
            st = [@{@"type": @"if", @"name": @"", @"delay": @0.5, @"rect": [self centerBox:120], @"search": @YES, @"threshold": @0.9, @"timeout": @3, @"max": @0,
                    @"found": [@{@"do": p == 1 ? @"tap" : @"goto"} mutableCopy], @"missing": [@{@"do": @"next"} mutableCopy]} mutableCopy];
            break;
        case 3: st = [@{@"type": @"loop", @"name": @"", @"delay": @0, @"count": @5, @"while": @"none"} mutableCopy]; break;
        case 4: st = [@{@"type": @"loop", @"name": @"", @"delay": @0, @"count": @0, @"while": @"found",
                        @"rect": [self centerBox:120], @"search": @YES, @"threshold": @0.9} mutableCopy]; break;
        case 5: st = [@{@"type": @"wait", @"name": @"", @"delay": @0, @"seconds": @1.0} mutableCopy]; break;
        case 6: st = [@{@"type": @"goto", @"name": @"", @"delay": @0, @"max": @0} mutableCopy]; break;
        case 7: st = [@{@"type": @"finish", @"name": @"", @"delay": @0} mutableCopy]; break;
        case 9: st = [@{@"type": @"touch", @"name": @"", @"delay": @1.0, @"points": RFSwipePoints(0.5, 0.7, 0.5, 0.3, 0.3), @"swipe": @YES} mutableCopy]; break;
        default: st = [@{@"type": @"stop", @"name": @"", @"delay": @0} mutableCopy]; break;
    }
    if (shot && (p <= 2 || p == 4 || p == 9)) st[@"shot"] = shot;
    st[@"id"] = RFNewStepID();
    return st;
}
// insert a preset after (or before) item i; loops ask which items they hold
- (void)applyPreset:(NSInteger)p at:(NSInteger)i before:(BOOL)before {
    NSMutableDictionary *st = [self makePreset:p];
    NSInteger n = (NSInteger)self.steps.count;
    NSInteger at = before ? MAX(0, i) : (i >= 0 ? i + 1 : n);
    if (p == 3 || p == 4) {
        // a loop: Loop Begin and Loop End; drag the items to repeat between them
        NSMutableDictionary *end = [@{@"type": @"loopEnd", @"name": @"", @"delay": @0, @"id": RFNewStepID()} mutableCopy];
        [self change:^{
            [self insertStep:st at:at joinAfter:-1];
            [self insertStep:end at:at + 1 joinAfter:-1];
            self.selected = at;
        }];
        if (p == 4) [self openStep:at];   // set the image
        return;
    }
    [self change:^{ [self insertStep:st at:at joinAfter:before ? -1 : i]; self.selected = at; }];
    [self.list scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:self.selected inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
    if (p == 6 || p == 9) [self openStep:at];   // choose where it goes / draw the swipe
}
- (UIMenu *)insertMenuAt:(NSInteger)i before:(BOOL)before {
    NSMutableArray *acts = [NSMutableArray array];
    NSArray *list = [self presetList];
    __weak typeof(self) ws = self;
    for (NSUInteger p = 0; p < list.count; p++) {
        UIImage *img = [[UIImage systemImageNamed:list[p][@"i"]] imageWithTintColor:Hex([list[p][@"c"] unsignedIntValue]) renderingMode:UIImageRenderingModeAlwaysOriginal];
        NSInteger code = [list[p][@"p"] integerValue];
        UIAction *a = [UIAction actionWithTitle:list[p][@"t"] image:img identifier:nil handler:^(UIAction *x) { [ws applyPreset:code at:i before:before]; }];
        a.subtitle = list[p][@"d"];
        [acts addObject:a];
    }
    NSString *title = i < 0 ? @"Insert at the End" : [NSString stringWithFormat:@"Insert %@ Item %ld", before ? @"Before" : @"After", (long)i + 1];
    return [UIMenu menuWithTitle:title image:[UIImage systemImageNamed:before ? @"arrow.up.to.line" : @"plus.circle"] identifier:nil options:0 children:acts];
}

#pragma mark item menu
- (void)adjust:(NSString *)what at:(NSInteger)i {
    NSMutableDictionary *s = self.steps[i];
    BOOL timeout = [what isEqualToString:@"timeout"];
    UIAlertController *a = [UIAlertController alertControllerWithTitle:timeout ? @"Adjust Timeout" : @"Adjust Wait"
        message:timeout ? @"How long it waits for the image, in seconds." : @"Seconds after the previous item started." preferredStyle:UIAlertControllerStyleAlert];
    double cur = timeout ? ([s[@"type"] isEqualToString:@"if"] ? [s[@"timeout"] doubleValue] : [s[@"cond"][@"timeout"] doubleValue]) : [s[@"delay"] doubleValue];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.keyboardType = UIKeyboardTypeDecimalPad; t.text = [NSString stringWithFormat:@"%g", cur]; }];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) ws = self;
    __weak UIAlertController *wa = a;
    [a addAction:[UIAlertAction actionWithTitle:@"Set" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        double v = MAX(0, [[wa.textFields[0].text stringByReplacingOccurrencesOfString:@"," withString:@"."] doubleValue]);
        [ws change:^{
            if (!timeout) s[@"delay"] = @(v);
            else if ([s[@"type"] isEqualToString:@"if"]) s[@"timeout"] = @(v);
            else if ([s[@"cond"] isKindOfClass:NSMutableDictionary.class]) s[@"cond"][@"timeout"] = @(v);
        }];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)adjustAllWaits {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Adjust All Waits" message:@"Multiply every item's wait by:" preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) ws = self;
    for (NSNumber *f in @[@0.25, @0.5, @2, @4])
        [a addAction:[UIAlertAction actionWithTitle:[NSString stringWithFormat:@"× %g", f.doubleValue] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            [ws change:^{ for (NSMutableDictionary *s in ws.steps) s[@"delay"] = @(round([s[@"delay"] doubleValue] * f.doubleValue * 1000) / 1000); }];
        }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}
- (NSInteger)destinationOf:(NSInteger)i {
    for (NSValue *v in JumpsOf(self.steps)) { RFJump j; [v getValue:&j]; if (j.from == i && j.kind != 2) return j.to; }
    return NSNotFound;
}
- (UIMenu *)itemMenu:(NSInteger)i {
    __weak typeof(self) ws = self;
    NSDictionary *s = self.steps[i];
    NSString *type = s[@"type"] ?: @"touch";
    BOOL off = [s[@"off"] boolValue];
    NSMutableArray *top = [NSMutableArray array];
    NSInteger dest = [self destinationOf:i];
    if (dest != NSNotFound)
        [top addObject:[UIAction actionWithTitle:[NSString stringWithFormat:@"Jump to Item %ld", (long)dest + 1] image:[UIImage systemImageNamed:@"arrow.turn.down.right"] identifier:nil handler:^(UIAction *a) {
            ws.selected = dest; [ws reload];
            [ws.list scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:dest inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
        }]];
    [top addObject:[self insertMenuAt:i before:NO]];
    [top addObject:[self insertMenuAt:i before:YES]];
    NSNumber *partner = LoopPairs(self.steps)[@(i)];
    if (partner)
        [top addObject:[UIAction actionWithTitle:[NSString stringWithFormat:@"Jump to Loop %@ (Item %ld)", [type isEqualToString:@"loop"] ? @"End" : @"Begin", (long)partner.integerValue + 1]
                                           image:[UIImage systemImageNamed:@"arrow.up.arrow.down"] identifier:nil handler:^(UIAction *a) {
            ws.selected = partner.integerValue; [ws reload];
            [ws.list scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:partner.integerValue inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
        }]];
    UIAction *edit = [UIAction actionWithTitle:@"Edit" image:[UIImage systemImageNamed:@"pencil"] identifier:nil handler:^(UIAction *a) { [ws openStep:i]; }];
    UIAction *dup = [UIAction actionWithTitle:@"Duplicate" image:[UIImage systemImageNamed:@"plus.square.on.square"] identifier:nil handler:^(UIAction *a) {
        [ws change:^{ [ws insertStep:[ws copyOf:ws.steps[i]] at:i + 1 joinAfter:i]; ws.selected = i + 1; }];
    }];
    NSArray *mid = @[edit, dup];   // Edit: also by tapping the item's picture
    UIAction *skip = [UIAction actionWithTitle:off ? @"Unskip" : @"Toggle Skip" image:[UIImage systemImageNamed:off ? @"checkmark.circle" : @"nosign"] identifier:nil handler:^(UIAction *a) {
        [ws change:^{ ws.steps[i][@"off"] = @(!off); }];
    }];
    UIAction *del = [UIAction actionWithTitle:@"Delete" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *a) {
        [ws change:^{ [ws removeStepAt:i]; ws.selected = MIN(i, (NSInteger)ws.steps.count - 1); }];
    }];
    del.attributes = UIMenuElementAttributesDestructive;
    return [UIMenu menuWithTitle:StepTitle(self.steps, i) children:@[
        [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:top],
        [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:mid],
        [UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[skip, del]]]];
}

#pragma mark table
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)self.steps.count + 1; }
- (CGFloat)tableView:(UITableView *)t heightForRowAtIndexPath:(NSIndexPath *)ip {
    if (self.hideSkipped && ip.row < (NSInteger)self.steps.count && [self.steps[ip.row][@"off"] boolValue]) return 0;
    return 64;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    RFStepCard *c = [t dequeueReusableCellWithIdentifier:@"step" forIndexPath:ip];
    c.clipsToBounds = YES;
    c.ok.text = c.fail.text = c.count.text = @"";
    c.ok.backgroundColor = c.fail.backgroundColor = c.count.backgroundColor = UIColor.clearColor;
    if (ip.row == (NSInteger)self.steps.count) {   // "+" at the end
        c.depth = 0;
        c.loopIcon = 0;
        c.icon.contentMode = UIViewContentModeCenter;
        c.number.text = @"";
        c.strip.backgroundColor = UIColor.clearColor;
        c.thumb.image = nil;
        c.iconBg.backgroundColor = UIColor.clearColor;
        c.icon.image = [UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:24 weight:UIImageSymbolWeightBold]];
        c.icon.tintColor = Hex(0xF2A20C);
        c.title.text = @"Insert";
        c.detail.text = @"Add an item at the end";
        c.card.layer.borderColor = UIColor.clearColor.CGColor;
        c.card.alpha = 1;
        c.onStrip = nil;
        c.onPen = nil;
        [c setNeedsLayout];
        return c;
    }
    NSDictionary *s = self.steps[ip.row];
    BOOL off = [s[@"off"] boolValue];
    NSString *type = s[@"type"] ?: @"touch";
    c.depth = [self.depths[ip.row] integerValue];
    NSMutableAttributedString *num = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"%ld.", (long)ip.row + 1]];
    if (off) [num addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleThick) range:NSMakeRange(0, num.length)];
    c.number.attributedText = num;
    c.strip.backgroundColor = off ? Hex(0x6B7280) : (ip.row == self.selected ? Hex(0x4DA3FF) : StepColor(s));
    BOOL isLoop = [type isEqualToString:@"loop"] || [type isEqualToString:@"loopEnd"];
    c.loopIcon = !isLoop ? 0 : [type isEqualToString:@"loop"] ? 1 : 2;
    c.thumb.image = isLoop ? nil : [RFStore cropFor:self.record[@"id"] step:s size:44];
    c.thumb.layer.borderColor = StepColor(s).CGColor;
    c.iconBg.backgroundColor = isLoop ? UIColor.clearColor : StepColor(s);
    c.icon.tintColor = UIColor.whiteColor;
    c.icon.contentMode = isLoop ? UIViewContentModeScaleToFill : UIViewContentModeCenter;
    c.icon.image = isLoop ? LoopArrow(c.loopIcon == 1, 44)
                          : [UIImage systemImageNamed:StepSymbol(s) withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:c.thumb.image ? 11 : 20 weight:UIImageSymbolWeightBold]];
    c.title.text = [s[@"name"] length] ? s[@"name"] : isLoop ? (c.loopIcon == 1 ? @"Start Loop" : @"End Loop") : [RFStore kindOf:s];
    c.detail.text = [self describe:s];
    // success / fail destinations on the icon's corners
    NSString *okM = @"", *failM = @"";
    if ([type isEqualToString:@"if"]) {
        okM = DestMark(self.steps, s[@"found"], @"target", @"label", s[@"found"][@"do"] ?: @"tap");
        if ([s[@"found"][@"do"] isEqualToString:@"goto"] && [s[@"found"][@"tap"] boolValue]) okM = [@"✋" stringByAppendingString:okM];
        failM = DestMark(self.steps, s[@"missing"], @"target", @"label", s[@"missing"][@"do"] ?: @"next");
    } else if ([type isEqualToString:@"touch"] && [s[@"cond"][@"on"] boolValue]) {
        int f = [s[@"cond"][@"fail"] intValue];
        failM = f == RFFailStop ? @"⛔" : f == RFFailFinish ? @"■" : f == RFFailSkip ? @"⤼" : f == RFFailGoto ? DestMark(self.steps, s[@"cond"], @"failTarget", @"failLabel", @"goto") : @"";
        okM = @"👁";
    } else if ([type isEqualToString:@"goto"]) okM = DestMark(self.steps, s, @"target", @"label", @"goto");
    c.ok.text = okM; c.fail.text = failM;
    c.ok.textColor = UIColor.whiteColor; c.fail.textColor = UIColor.whiteColor;
    c.ok.backgroundColor = okM.length ? Hex(0x2E9E48) : UIColor.clearColor;
    c.fail.backgroundColor = failM.length ? Hex(0xC0392B) : UIColor.clearColor;
    // loops: their count, top right
    if (isLoop) {
        NSNumber *partner = LoopPairs(self.steps)[@(ip.row)];
        UILabel *m = c.loopIcon == 1 ? c.fail : c.ok;
        (c.loopIcon == 1 ? c.ok : c.fail).text = @"";
        m.text = partner ? [NSString stringWithFormat:@"%ld", (long)partner.integerValue + 1] : @"?";
        m.font = [UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightHeavy];
        m.textColor = Hex(0xF2A20C);
        m.backgroundColor = UIColor.clearColor;
    } else {
        c.ok.font = c.fail.font = [UIFont systemFontOfSize:12 weight:UIFontWeightHeavy];
    }
    if (isLoop) {}
    else if ([type isEqualToString:@"goto"]) {
        NSInteger mx = [s[@"max"] integerValue];
        if (mx) { c.count.text = mx < 0 ? @"×1" : [NSString stringWithFormat:@"×%ld", (long)mx + 1]; c.count.textColor = UIColor.blackColor; c.count.backgroundColor = Hex(0xF2A20C); }
    }
    c.card.layer.borderColor = ip.row == self.selected ? Hex(0x4DA3FF).CGColor : UIColor.clearColor.CGColor;
    c.card.alpha = off ? 0.45 : 1;
    __weak typeof(self) ws = self;
    NSInteger row = ip.row;
    c.onStrip = ^{ [ws change:^{ ws.steps[row][@"off"] = @(![ws.steps[row][@"off"] boolValue]); }]; };
    c.onPen = ^{ [ws openStep:row]; };
    [c setNeedsLayout];
    return c;
}
- (NSString *)describe:(NSDictionary *)s {
    NSString *type = s[@"type"];
    NSMutableArray *parts = [NSMutableArray array];
    if ([s[@"delay"] doubleValue] > 0) [parts addObject:[@"wait " stringByAppendingString:Secs([s[@"delay"] doubleValue])]];
    if ([type isEqualToString:@"touch"]) {
        if ([s[@"name"] length]) [parts insertObject:[RFStore kindOf:s] atIndex:0];
        if ([s[@"cond"][@"on"] boolValue]) [parts addObject:[NSString stringWithFormat:@"image %.0f%% · %.0fs", [s[@"cond"][@"threshold"] doubleValue] * 100, [s[@"cond"][@"timeout"] doubleValue]]];
    } else if ([type isEqualToString:@"if"]) {
        [parts addObject:[NSString stringWithFormat:@"image %.0f%% · %.0fs", ([s[@"threshold"] doubleValue] ?: 0.9) * 100, [s[@"timeout"] doubleValue]]];
    } else if ([type isEqualToString:@"goto"]) {
        NSInteger d = [self destinationOf:[self.steps indexOfObjectIdenticalTo:s]];
        [parts addObject:d == NSNotFound ? @"choose item" : [NSString stringWithFormat:@"to item %ld", (long)d + 1]];
    } else if ([type isEqualToString:@"wait"]) [parts addObject:Secs([s[@"seconds"] doubleValue])];
    else if ([type isEqualToString:@"loop"] || [type isEqualToString:@"loopEnd"]) {
        NSInteger i = (NSInteger)[self.steps indexOfObjectIdenticalTo:s];
        NSNumber *partner = LoopPairs(self.steps)[@(i)];
        if (!partner) [parts addObject:[type isEqualToString:@"loop"] ? @"needs an End Loop below" : @"needs a Start Loop above"];
        else {
            NSInteger b = [type isEqualToString:@"loop"] ? i : partner.integerValue, e = [type isEqualToString:@"loop"] ? partner.integerValue : i;
            NSDictionary *ls = self.steps[b];
            NSInteger cnt = [ls[@"count"] integerValue];
            NSString *w = ls[@"while"] ?: @"none";
            NSString *how = [w isEqualToString:@"found"] ? @"Loop while image shown" : [w isEqualToString:@"missing"] ? @"Loop until image shown"
                          : cnt ? [NSString stringWithFormat:@"Loop %ld time%@", (long)cnt, cnt == 1 ? @"" : @"s"] : @"Loop forever";
            [parts addObject:[NSString stringWithFormat:@"From %ld. to %ld.\n%@", (long)b + 1, (long)e + 1, how]];
            if (e == b + 1) [parts addObject:@"empty"];
        }
    } else if ([type isEqualToString:@"screen"]) [parts addObject:@"edit to turn into an item"];
    if ([s[@"off"] boolValue]) [parts addObject:@"skipped"];
    return [parts componentsJoinedByString:@" · "];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.row == (NSInteger)self.steps.count) {   // "+": the insert list as a small popup
        RFStepCard *cell = (RFStepCard *)[t cellForRowAtIndexPath:ip];
        PresentCompactMenu(self, self.menuAnchor, [self insertMenuAt:(NSInteger)self.steps.count - 1 before:NO], cell.card ?: t);
        return;
    }
    self.selected = ip.row;   // also where "Insert" puts new items
    [self reload];
    RFStepCard *cell = (RFStepCard *)[t cellForRowAtIndexPath:ip];
    PresentCompactMenu(self, self.menuAnchor, [self itemMenu:ip.row], cell.card ?: t);
}
- (void)openStep:(NSInteger)i {
    if (i < 0 || i >= (NSInteger)self.steps.count) return;
    RFStepController *sc = [RFStepController new];
    sc.record = self.record;
    sc.steps = self.steps;
    sc.index = i;
    [self snapshot];
    [self.navigationController pushViewController:sc animated:YES];
}
// A menu shown as an action sheet, so a plain tap can open it (holding an item only moves it).
static void RunMenuAction(UIAction *a) {
    void (^h)(UIAction *) = nil;
    @try { h = [a valueForKey:@"handler"]; } @catch (id e) {}
    if (h) { h(a); return; }
    SEL sel = NSSelectorFromString(@"performWithSender:target:");
    if ([a respondsToSelector:sel]) ((void (*)(id, SEL, id, id))objc_msgSend)(a, sel, nil, nil);
}
static void FlattenMenu(UIMenu *m, NSMutableArray *out) {
    for (UIMenuElement *e in m.children) {
        if ([e isKindOfClass:UIMenu.class] && (((UIMenu *)e).options & UIMenuOptionsDisplayInline)) FlattenMenu((UIMenu *)e, out);
        else [out addObject:e];
    }
}
static void PresentMenuSheet(UIViewController *vc, UIMenu *m, UIView *src);
// The small iOS popup menu, opened by a plain tap: a 1-pt button carries the menu and is told to show it.
// Falls back to an action sheet if this iOS can't.
static void PresentCompactMenu(UIViewController *vc, UIButton *anchor, UIMenu *m, UIView *src) {
    if (!anchor) {   // one hidden 1-pt button per screen
        static char key;
        anchor = objc_getAssociatedObject(vc, &key);
        if (!anchor) {
            anchor = [UIButton buttonWithType:UIButtonTypeCustom];
            anchor.frame = CGRectMake(0, 0, 1, 1);
            anchor.alpha = 0.02;
            anchor.menu = [UIMenu menuWithChildren:@[]];
            objc_setAssociatedObject(vc, &key, anchor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        UIView *host = vc.view;
        if ([host isKindOfClass:UIScrollView.class] && vc.navigationController) host = vc.navigationController.view;   // a table scrolls: keep the anchor still
        if (anchor.superview != host) [host addSubview:anchor];
    }
    SEL sel = NSSelectorFromString(@"_presentMenuAtLocation:");
    UIContextMenuInteraction *ci = nil;
    if ([anchor respondsToSelector:@selector(contextMenuInteraction)]) ci = anchor.contextMenuInteraction;
    if (!anchor || !ci || ![ci respondsToSelector:sel]) { PresentMenuSheet(vc, m, src); return; }
    UIView *host = anchor.superview ?: vc.view;
    CGRect r = [src convertRect:src.bounds toView:host];
    anchor.frame = CGRectMake(CGRectGetMidX(r), CGRectGetMidY(r), 1, 1);
    [host bringSubviewToFront:anchor];
    anchor.menu = m;
    if (@available(iOS 16.0, *)) anchor.preferredMenuElementOrder = UIContextMenuConfigurationElementOrderFixed;   // keep item 1 at the top, even when the menu opens upward
    @try { ((void (*)(id, SEL, CGPoint))objc_msgSend)(ci, sel, CGPointMake(0.5, 0.5)); }
    @catch (id e) { PresentMenuSheet(vc, m, src); }
}
static void PresentMenuSheet(UIViewController *vc, UIMenu *m, UIView *src) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:m.title.length ? m.title : nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSMutableArray *els = [NSMutableArray array];
    FlattenMenu(m, els);
    for (UIMenuElement *e in els) {
        NSString *title = e.title;
        if ([e isKindOfClass:UIMenu.class]) {
            UIMenu *sub = (UIMenu *)e;
            [a addAction:[UIAlertAction actionWithTitle:[title stringByAppendingString:@" …"] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
                dispatch_async(dispatch_get_main_queue(), ^{ PresentMenuSheet(vc, sub, src); });
            }]];
        } else if ([e isKindOfClass:UIAction.class]) {
            UIAction *act = (UIAction *)e;
            if (act.attributes & UIMenuElementAttributesDisabled) continue;
            UIAlertActionStyle st = (act.attributes & UIMenuElementAttributesDestructive) ? UIAlertActionStyleDestructive : UIAlertActionStyleDefault;
            [a addAction:[UIAlertAction actionWithTitle:title style:st handler:^(UIAlertAction *x) {
                dispatch_async(dispatch_get_main_queue(), ^{ RunMenuAction(act); });
            }]];
        }
    }
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = src;
    a.popoverPresentationController.sourceRect = src.bounds;
    [vc presentViewController:a animated:YES completion:nil];
}

#pragma mark right column
- (void)showInfo {
    RFInfoPanel *p = self.info;
    if (!p) return;   // the right column is gone
    BOOL has = self.selected >= 0 && self.selected < (NSInteger)self.steps.count;
    p.empty.hidden = has;
    for (UIView *v in @[p.preview, p.title, p.kind, p.details, p.edit, p.toggle, p.del]) v.hidden = !has;
    p.add.menu = [self insertMenuAt:has ? self.selected : (NSInteger)self.steps.count - 1 before:NO];
    if (!has) { [p setNeedsLayout]; return; }
    NSArray *steps = self.steps;
    NSDictionary *s = steps[self.selected];
    NSString *type = s[@"type"] ?: @"touch";
    p.title.text = StepTitle(steps, self.selected);
    p.kind.text = [[RFStore kindOf:s] uppercaseString];
    NSString *shot = s[@"shot"];
    UIImage *img = shot ? [UIImage imageWithContentsOfFile:[[RFStore dirFor:self.record[@"id"]] stringByAppendingPathComponent:shot]] : nil;
    BOOL ownRect = [type isEqualToString:@"if"] || [type isEqualToString:@"loop"];
    BOOL pic = img && ([type isEqualToString:@"touch"] || ownRect || [type isEqualToString:@"screen"]);
    p.preview.hidden = !pic;
    if (pic) {
        p.preview.screen = [self screen];
        p.preview.imageView.image = img;
        p.preview.overlay.points = [type isEqualToString:@"touch"] ? s[@"points"] : nil;
        p.preview.overlay.rect = ownRect ? s[@"rect"] : ([s[@"cond"][@"on"] boolValue] ? s[@"cond"][@"rect"] : nil);
        p.preview.hint.text = @"Tap to edit";
        [p.preview setNeedsLayout];
    }
    NSString *(^dest)(NSDictionary *, NSString *, NSString *, NSString *) = ^NSString *(NSDictionary *d, NSString *what, NSString *tk, NSString *lk) {
        if ([what isEqualToString:@"tap"]) return @"taps it";
        if ([what isEqualToString:@"stop"]) return @"aborts the replay";
        if ([what isEqualToString:@"finish"]) return @"finishes this run";
        if ([what isEqualToString:@"goto"]) return [NSString stringWithFormat:@"goes to %@", DestText(steps, d, tk, lk)];
        return @"goes to the next item";
    };
    NSMutableArray *lines = [NSMutableArray array];
    if ([s[@"delay"] doubleValue] > 0) [lines addObject:[NSString stringWithFormat:@"Starts %@ after the previous item.", Secs([s[@"delay"] doubleValue])]];
    if ([type isEqualToString:@"touch"]) {
        [lines addObject:[NSString stringWithFormat:@"%@ lasting %@.", [RFStore kindOf:s], Secs([RFStore durationOf:s])]];
        NSDictionary *c = s[@"cond"];
        if ([c[@"on"] boolValue]) {
            [lines addObject:[NSString stringWithFormat:@"First waits up to %.0f s for the boxed image (%@, %.0f%% alike).", [c[@"timeout"] doubleValue],
                              [c[@"search"] boolValue] ? @"anywhere" : @"same place", [c[@"threshold"] doubleValue] * 100]];
            int f = [c[@"fail"] intValue];
            [lines addObject:[NSString stringWithFormat:@"Fail: %@.", f == RFFailStop ? @"aborts the replay" : f == RFFailSkip ? @"skips this touch" : f == RFFailContinue ? @"touches anyway" :
                              f == RFFailFinish ? @"finishes this run" : [NSString stringWithFormat:@"goes to %@", DestText(steps, c, @"failTarget", @"failLabel")]]];
        }
    } else if ([type isEqualToString:@"if"]) {
        NSArray *r = s[@"rect"];
        CGSize scr = [self screen];
        if (r.count == 4) [lines addObject:[NSString stringWithFormat:@"Looks for the boxed image (%.0f×%.0f pt) %@, %.0f%% alike, for up to %.0f s.",
                                            [r[2] doubleValue] * scr.width, [r[3] doubleValue] * scr.height, [s[@"search"] boolValue] ? @"anywhere" : @"at the same place",
                                            ([s[@"threshold"] doubleValue] ?: 0.9) * 100, [s[@"timeout"] doubleValue]]];
        [lines addObject:[NSString stringWithFormat:@"Success: %@.", dest(s[@"found"], s[@"found"][@"do"] ?: @"tap", @"target", @"label")]];
        [lines addObject:[NSString stringWithFormat:@"Fail: %@.", dest(s[@"missing"], s[@"missing"][@"do"] ?: @"next", @"target", @"label")]];
    } else if ([type isEqualToString:@"goto"]) {
        NSInteger mx = [s[@"max"] integerValue];
        [lines addObject:[NSString stringWithFormat:@"Goes to %@. %@", DestText(steps, s, @"target", @"label"),
                          mx == 0 ? @"Every time." : mx < 0 ? @"Never (runs once)." : [NSString stringWithFormat:@"The items from there to here run %ld times in total.", (long)mx + 1]]];
    } else if ([type isEqualToString:@"loop"]) {
        NSInteger cnt = [s[@"count"] integerValue];
        NSNumber *e = LoopPairs(steps)[@(self.selected)];
        NSString *w = s[@"while"] ?: @"none";
        [lines addObject:!e ? @"Add a Loop End below it." : e.integerValue > self.selected + 1 ?
            [NSString stringWithFormat:@"Repeats items %ld–%ld, up to its Loop End (item %ld).", (long)self.selected + 2, (long)e.integerValue, (long)e.integerValue + 1] :
            @"Empty: drag the items to repeat between this and its Loop End."];
        [lines addObject:[w isEqualToString:@"found"] ? @"While the boxed image is on screen." : [w isEqualToString:@"missing"] ? @"Until the boxed image appears." : @"Every round."];
        [lines addObject:cnt ? [NSString stringWithFormat:@"%ld rounds at most.", (long)cnt] : @"No limit on rounds."];
    } else if ([type isEqualToString:@"loopEnd"]) {
        NSNumber *b = LoopPairs(steps)[@(self.selected)];
        [lines addObject:b ? [NSString stringWithFormat:@"End of the loop that begins at item %ld: goes back there for the next round.", (long)b.integerValue + 1] : @"Add a Loop Begin above it."];
    } else if ([type isEqualToString:@"label"]) [lines addObject:@"A label (from older scripts). Go To items can point at it."];
    else if ([type isEqualToString:@"wait"]) [lines addObject:[NSString stringWithFormat:@"Waits %@.", Secs([s[@"seconds"] doubleValue])]];
    else if ([type isEqualToString:@"screen"]) [lines addObject:@"A screenshot. Edit it to turn it into a touch or an image check."];
    else if ([type isEqualToString:@"stop"]) [lines addObject:@"Aborts the replay here."];
    else if ([type isEqualToString:@"finish"]) [lines addObject:@"Ends this run here; the record's Repeat goes on."];
    NSInteger incoming = 0;
    for (NSValue *v in JumpsOf(steps)) { RFJump j; [v getValue:&j]; if (j.to == self.selected && j.kind != 2) incoming++; }
    if (incoming) [lines addObject:[NSString stringWithFormat:@"%ld item%@ jump here.", (long)incoming, incoming == 1 ? @"" : @"s"]];
    if ([s[@"off"] boolValue]) [lines addObject:@"Skipped: not played."];
    p.details.text = [lines componentsJoinedByString:@"\n"];
    UIButtonConfiguration *tc = p.toggle.configuration;
    tc.title = [s[@"off"] boolValue] ? @"Unskip" : @"Skip";
    tc.image = [UIImage systemImageNamed:[s[@"off"] boolValue] ? @"checkmark.circle" : @"nosign"];
    p.toggle.configuration = tc;
    [p setNeedsLayout];
}
- (void)editSelected { [self openStep:self.selected]; }
- (void)toggleSelected {
    NSInteger i = self.selected;
    if (i < 0 || i >= (NSInteger)self.steps.count) return;
    [self change:^{ self.steps[i][@"off"] = @(![self.steps[i][@"off"] boolValue]); }];
}
- (void)deleteSelected {
    NSInteger i = self.selected;
    if (i < 0 || i >= (NSInteger)self.steps.count) return;
    [self change:^{ [self removeStepAt:i]; self.selected = MIN(i, (NSInteger)self.steps.count - 1); }];
}

#pragma mark moving
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)ip { return ip.row < (NSInteger)self.steps.count; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)ip { return ip.row < (NSInteger)self.steps.count; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)ip { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)ip { return NO; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {
    return to.row >= (NSInteger)self.steps.count ? [NSIndexPath indexPathForRow:(NSInteger)self.steps.count - 1 inSection:0] : to;
}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    [self snapshot];
    [self moveStepFrom:from.row to:to.row];
    self.selected = to.row;
    self.record[@"steps"] = self.steps;
    [RFStore saveRecord:self.record];
    dispatch_async(dispatch_get_main_queue(), ^{ [self reload]; });
}
- (NSArray<UIDragItem *> *)tableView:(UITableView *)t itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)ip {
    if (ip.row >= (NSInteger)self.steps.count) return @[];
    UIDragItem *item = [[UIDragItem alloc] initWithItemProvider:[[NSItemProvider alloc] initWithObject:@"step"]];
    item.localObject = @(ip.row);
    return @[item];
}
- (UITableViewDropProposal *)tableView:(UITableView *)t dropSessionDidUpdate:(id<UIDropSession>)session withDestinationIndexPath:(NSIndexPath *)ip {
    return [[UITableViewDropProposal alloc] initWithDropOperation:UIDropOperationMove intent:UITableViewDropIntentInsertAtDestinationIndexPath];
}
- (void)tableView:(UITableView *)t performDropWithCoordinator:(id<UITableViewDropCoordinator>)coord {}
- (void)scrollViewDidScroll:(UIScrollView *)sv { if (sv == self.list) [self.list bringSubviewToFront:self.overlay]; }
@end

#pragma mark - Record editor

@interface RFRecordController : RFFormController
@property (nonatomic, strong) NSMutableDictionary *record;
@property (nonatomic, strong) NSMutableArray *steps;
@property (nonatomic) NSInteger stepsSection;
@end

// Full-size look at one screenshot (pinch to zoom).
@interface RFShotViewer : UIViewController <UIScrollViewDelegate>
@property (nonatomic, strong) UIImage *image;
@end
@implementation RFShotViewer { UIScrollView *_sv; UIImageView *_iv; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    _sv = [[UIScrollView alloc] initWithFrame:self.view.bounds];
    _sv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _sv.delegate = self; _sv.maximumZoomScale = 6;
    [self.view addSubview:_sv];
    _iv = [[UIImageView alloc] initWithImage:self.image];
    _iv.contentMode = UIViewContentModeScaleAspectFit;
    [_sv addSubview:_iv];
}
- (void)viewDidLayoutSubviews { [super viewDidLayoutSubviews]; if (_sv.zoomScale == 1) { _iv.frame = _sv.bounds; _sv.contentSize = _sv.bounds.size; } }
- (UIView *)viewForZoomingInScrollView:(UIScrollView *)sv { return _iv; }
@end

// A record's screenshots: see which items were cut from each, delete by swiping or several at once.
@interface RFShotsController : UITableViewController
@property (nonatomic, strong) NSMutableDictionary *record;   // nil for an app's screenshot library
@property (nonatomic, copy) NSString *rid;                    // the record's id, or the library's
@property (nonatomic, copy) void (^changed)(void);
@end
@implementation RFShotsController { NSArray<NSString *> *_shots; NSString *_name; }
- (NSString *)libTitle { return _name ?: @"Screenshots"; }
- (void)viewDidLoad {
    [super viewDidLoad];
    if (!self.rid) self.rid = self.record[@"id"];
    if (!self.title) self.title = @"Screenshots";
    _name = self.title;
    self.tableView.rowHeight = 76;
    self.tableView.allowsMultipleSelectionDuringEditing = YES;
    [self reload];
}
- (void)reload {
    _shots = [RFStore shotsIn:self.rid];
    [self.tableView reloadData];
    [self updateBars];
}
- (NSString *)usageOf:(NSString *)f {
    if (!self.record) return nil;
    NSArray *steps = self.record[@"steps"];
    NSMutableArray *nums = [NSMutableArray array];
    for (NSDictionary *u in [RFStore usesOf:f in:self.record]) {
        NSUInteger i = [steps indexOfObjectIdenticalTo:u];
        if (i != NSNotFound) [nums addObject:[NSString stringWithFormat:@"%lu", (unsigned long)i + 1]];
    }
    if (!nums.count) return nil;
    return [NSString stringWithFormat:@"Cut from by item%@ %@", nums.count == 1 ? @"" : @"s", [nums componentsJoinedByString:@", "]];
}
- (void)updateBars {
    BOOL ed = self.tableView.editing;
    if (!ed) {
        self.navigationItem.leftBarButtonItem = nil;
        self.navigationItem.rightBarButtonItem = _shots.count ? [[UIBarButtonItem alloc] initWithTitle:@"Select" style:UIBarButtonItemStylePlain target:self action:@selector(toggleSelect)] : nil;
        [self.navigationController setToolbarHidden:YES animated:YES];
        self.navigationItem.hidesBackButton = NO;
        self.title = self.record ? @"Screenshots" : self.libTitle;
        return;
    }
    NSUInteger n = self.tableView.indexPathsForSelectedRows.count;
    self.title = n ? [NSString stringWithFormat:@"%lu Selected", (unsigned long)n] : @"Select";
    self.navigationItem.hidesBackButton = YES;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:n == _shots.count && n ? @"Deselect All" : @"Select All" style:UIBarButtonItemStylePlain target:self action:@selector(selectAll)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(toggleSelect)];
    UIBarButtonItem *unused = [[UIBarButtonItem alloc] initWithTitle:@"Select Unused" style:UIBarButtonItemStylePlain target:self action:@selector(selectUnused)];
    if (!self.record) unused = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
    UIBarButtonItem *del = [[UIBarButtonItem alloc] initWithTitle:n ? [NSString stringWithFormat:@"Delete (%lu)", (unsigned long)n] : @"Delete" style:UIBarButtonItemStylePlain target:self action:@selector(deleteSelected)];
    del.tintColor = UIColor.systemRedColor;
    del.enabled = n > 0;
    self.toolbarItems = @[unused, [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil], del];
    [self.navigationController setToolbarHidden:NO animated:YES];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [self.navigationController setToolbarHidden:YES animated:animated]; }
- (void)toggleSelect { [self.tableView setEditing:!self.tableView.editing animated:YES]; [self updateBars]; }
- (void)selectAll {
    BOOL all = self.tableView.indexPathsForSelectedRows.count == _shots.count;
    for (NSUInteger i = 0; i < _shots.count; i++) {
        NSIndexPath *ip = [NSIndexPath indexPathForRow:i inSection:0];
        if (all) [self.tableView deselectRowAtIndexPath:ip animated:NO]; else [self.tableView selectRowAtIndexPath:ip animated:NO scrollPosition:UITableViewScrollPositionNone];
    }
    [self updateBars];
}
- (void)selectUnused {
    for (NSUInteger i = 0; i < _shots.count; i++) {
        NSIndexPath *ip = [NSIndexPath indexPathForRow:i inSection:0];
        if (![self usageOf:_shots[i]]) [self.tableView selectRowAtIndexPath:ip animated:NO scrollPosition:UITableViewScrollPositionNone];
        else [self.tableView deselectRowAtIndexPath:ip animated:NO];
    }
    [self updateBars];
}
- (void)deleteShots:(NSArray<NSString *> *)files from:(UIView *)src {
    if (!files.count) return;
    NSUInteger used = 0;
    for (NSString *f in files) if ([self usageOf:f]) used++;
    void (^go)(void) = ^{
        if (self.record) [RFStore deleteShots:files fromRecord:self.record];
        else for (NSString *f in files) [NSFileManager.defaultManager removeItemAtPath:[[RFStore dirFor:self.rid] stringByAppendingPathComponent:f] error:nil];
        if (self.tableView.editing && files.count == self->_shots.count) [self.tableView setEditing:NO animated:NO];
        [self reload];
        if (self.changed) self.changed();
    };
    if (!used) { go(); return; }
    NSString *msg = @"Items keep their cut-out pieces, so they still work. Their boxes can then only be moved a little; to move one further, choose another screenshot.";
    UIAlertController *a = [UIAlertController alertControllerWithTitle:files.count == 1 ? @"Delete This Screenshot?" : [NSString stringWithFormat:@"Delete %lu Screenshots?", (unsigned long)files.count] message:msg preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) { go(); }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = src ?: self.view;
    [self presentViewController:a animated:YES completion:nil];
}
- (void)deleteSelected {
    NSMutableArray *files = [NSMutableArray array];
    for (NSIndexPath *ip in self.tableView.indexPathsForSelectedRows) [files addObject:_shots[ip.row]];
    [self deleteShots:files from:nil];
}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)_shots.count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    if (!_shots.count) return nil;
    double mb = [RFStore sizeOfShots:_shots in:self.rid] / 1048576.0;
    return [NSString stringWithFormat:@"%lu screenshot%@ · %.1f MB", (unsigned long)_shots.count, _shots.count == 1 ? @"" : @"s", mb];
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (!self.record) return _shots.count ? @"Taken with the console's camera. Use them in any item of this app with \"Use Screenshot\": the item gets its own copy, so deleting them here never breaks a script." : @"No screenshots.";
    return _shots.count ? @"Items keep only their cut-out pieces, so deleting a screenshot never breaks the script." : @"No screenshots in this record.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"shot"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"shot"];
    NSString *f = _shots[ip.row];
    c.textLabel.text = [NSString stringWithFormat:@"Screen %ld", (long)ip.row + 1];
    NSString *use = [self usageOf:f];
    c.detailTextLabel.text = use ?: @"Not used";
    c.detailTextLabel.textColor = use ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
    if (!self.record) {   // library: when it was taken
        NSDate *d = [[NSFileManager.defaultManager attributesOfItemAtPath:[[RFStore dirFor:self.rid] stringByAppendingPathComponent:f] error:nil] fileModificationDate];
        c.detailTextLabel.text = d ? [NSDateFormatter localizedStringFromDate:d dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle] : @"";
        c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    }
    UIImage *th = [RFStore thumbFor:self.rid shot:f];
    if (th) {
        CGFloat h = 64, w = round(h * th.size.width / MAX(1, th.size.height));
        c.imageView.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(w, h)] imageWithActions:^(UIGraphicsImageRendererContext *x) {
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, w, h) cornerRadius:5] addClip];
            [th drawInRect:CGRectMake(0, 0, w, h)];
        }];
    } else c.imageView.image = [UIImage systemImageNamed:@"photo"];
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    if (t.editing) { [self updateBars]; return; }
    [t deselectRowAtIndexPath:ip animated:YES];
    RFShotViewer *v = [RFShotViewer new];
    v.image = [UIImage imageWithContentsOfFile:[[RFStore dirFor:self.rid] stringByAppendingPathComponent:_shots[ip.row]]];
    v.title = [NSString stringWithFormat:@"Screen %ld", (long)ip.row + 1];
    [self.navigationController pushViewController:v animated:YES];
}
- (void)tableView:(UITableView *)t didDeselectRowAtIndexPath:(NSIndexPath *)ip { if (t.editing) [self updateBars]; }
- (UISwipeActionsConfiguration *)tableView:(UITableView *)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    if (t.editing) return nil;
    NSString *f = _shots[ip.row];
    __weak typeof(self) ws = self;
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [ws deleteShots:@[f] from:[t cellForRowAtIndexPath:ip]];
        done(YES);
    }];
    del.image = [UIImage systemImageNamed:@"trash"];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
}
@end

// The console's screenshots, by app.
@interface RFLibraryController : UITableViewController
@end
@implementation RFLibraryController { NSArray *_apps; }
- (void)viewDidLoad { [super viewDidLoad]; self.title = @"Screenshots"; }
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; _apps = [RFStore libraryApps]; [self.tableView reloadData]; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)_apps.count; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return _apps.count ? @"Pictures taken with the console's camera, by app. Use them in an item with \"Use Screenshot\"."
                       : @"No screenshots yet. In any app, flick the console's upper button to the camera and tap the lower one.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    NSDictionary *a = _apps[ip.row];
    UITableViewCell *c = ValueCell(a[@"name"], [a[@"count"] stringValue], YES);
    UIImage *icon = [RFStore iconFor:a[@"app"]];
    if (icon) {
        c.imageView.image = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(30, 30)] imageWithActions:^(UIGraphicsImageRendererContext *x) {
            [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 30, 30) cornerRadius:7] addClip];
            [icon drawInRect:CGRectMake(0, 0, 30, 30)];
        }];
    }
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    RFShotsController *c = [[RFShotsController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    c.rid = _apps[ip.row][@"rid"];
    c.title = _apps[ip.row][@"name"];
    [self.navigationController pushViewController:c animated:YES];
}
@end

// The last 20 items of the record's last replay, newest first, and why it stopped.
@interface RFLastRunController : UITableViewController
@property (nonatomic, strong) NSDictionary *record;
@property (nonatomic, strong) NSArray *steps;
@property (nonatomic, strong) NSDictionary *run;
@end
@implementation RFLastRunController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Last Run";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 60;
}
- (NSArray *)items { return [[self.run[@"items"] reverseObjectEnumerator] allObjects]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 2; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? 1 : (NSInteger)[self items].count; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 0 ? @"Why it stopped" : @"Last items, newest first"; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    return s == 1 ? @"The top item is the last one that ran. Tap an item to open it." : nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.numberOfLines = 0;
    c.detailTextLabel.numberOfLines = 0;
    c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    if (ip.section == 0) {
        c.textLabel.text = self.run[@"reason"];
        c.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        NSDateFormatter *f = [NSDateFormatter new];
        f.dateStyle = NSDateFormatterShortStyle; f.timeStyle = NSDateFormatterMediumStyle;
        NSInteger rep = [self.run[@"repeat"] integerValue];
        c.detailTextLabel.text = [NSString stringWithFormat:@"%@ · ran %@ · %ld round%@ done%@", [f stringFromDate:self.run[@"ended"]], Secs([self.run[@"seconds"] doubleValue]),
                                  (long)[self.run[@"rounds"] integerValue], [self.run[@"rounds"] integerValue] == 1 ? @"" : @"s",
                                  rep > 0 ? [NSString stringWithFormat:@" of %ld", (long)rep] : @""];
        c.imageView.image = [UIImage systemImageNamed:[self.run[@"reason"] hasPrefix:@"Finished"] ? @"checkmark.circle.fill" : @"exclamationmark.octagon.fill"];
        c.imageView.tintColor = [self.run[@"reason"] hasPrefix:@"Finished"] ? UIColor.systemGreenColor : UIColor.systemRedColor;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    NSDictionary *e = [self items][ip.row];
    NSInteger n = [e[@"n"] integerValue];
    c.textLabel.text = [NSString stringWithFormat:@"%ld. %@", (long)n, [e[@"name"] length] ? e[@"name"] : e[@"kind"]];
    if (ip.row == 0) c.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    NSMutableArray *parts = [NSMutableArray arrayWithObject:[NSString stringWithFormat:@"at %@", Secs([e[@"t"] doubleValue])]];
    if ([e[@"round"] integerValue] > 1) [parts addObject:[NSString stringWithFormat:@"round %@", e[@"round"]]];
    if ([e[@"name"] length]) [parts addObject:e[@"kind"]];
    if ([e[@"out"] length]) [parts addObject:e[@"out"]];
    c.detailTextLabel.text = [parts componentsJoinedByString:@" · "];
    if (n >= 1 && n <= (NSInteger)self.steps.count) c.imageView.image = StepMenuImage(self.record[@"id"], self.steps[n - 1]);
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0) return;
    NSInteger n = [[self items][ip.row][@"n"] integerValue];
    if (n < 1 || n > (NSInteger)self.steps.count) return;
    RFStepController *sc = [RFStepController new];
    sc.record = (NSMutableDictionary *)self.record;
    sc.steps = (NSMutableArray *)self.steps;
    sc.index = n - 1;
    [self.navigationController pushViewController:sc animated:YES];
}
@end

@implementation RFRecordController
- (void)save { self.record[@"steps"] = self.steps; [RFStore saveRecord:self.record]; }
- (void)viewDidLoad {
    self.title = self.record[@"label"];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.steps = RFStepsOf(self.record);
    [super viewDidLoad];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSMutableDictionary *fresh = [RFStore recordWithID:self.record[@"id"]];
    if (fresh) { self.record = fresh; self.steps = RFStepsOf(fresh); }
    [self rebuild];
}
- (CGSize)screen {
    NSArray *s = self.record[@"screen"];
    return s.count == 2 ? CGSizeMake([s[0] doubleValue], [s[1] doubleValue]) : UIScreen.mainScreen.bounds.size;
}

// FRep's "Adjust Interval": multiply the pauses before steps
- (void)scaleWaits:(double)f {
    for (NSMutableDictionary *s in self.steps) s[@"delay"] = @(round([s[@"delay"] doubleValue] * f * 1000) / 1000);
    [self save];
    [self rebuild];
}

- (void)openStep:(NSInteger)i {
    RFStepController *sc = [RFStepController new];
    sc.record = self.record;
    sc.steps = self.steps;
    sc.index = i;
    [self.navigationController pushViewController:sc animated:YES];
}

- (void)addStep {
    __weak typeof(self) ws = self;
    NSString *lastShot = nil;
    for (NSDictionary *s in self.steps.reverseObjectEnumerator) if (s[@"shot"]) { lastShot = s[@"shot"]; break; }
    if (!lastShot) lastShot = [RFStore shotsIn:self.record[@"id"]].lastObject;
    void (^add)(NSMutableDictionary *) = ^(NSMutableDictionary *st) {
        [ws.steps addObject:st];
        [ws save];
        [ws openStep:ws.steps.count - 1];
    };
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Add Step" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [a addAction:[UIAlertAction actionWithTitle:@"Tap" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        NSMutableDictionary *st = [@{@"type": @"touch", @"name": @"", @"delay": @1.0,
                                     @"points": [@[@[@0, @0.5, @0.5], @[@0.08, @0.5, @0.5]] mutableCopy]} mutableCopy];
        if (lastShot) st[@"shot"] = lastShot;
        add(st);
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Image Check (If)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        CGSize scr = [ws screen];
        double w = 120 / scr.width, h = 120 / scr.height;
        NSMutableDictionary *st = [@{@"type": @"if", @"name": @"", @"delay": @0.5, @"rect": @[@(0.5 - w / 2), @(0.5 - h / 2), @(w), @(h)],
                                     @"search": @YES, @"threshold": @0.9, @"timeout": @3, @"max": @0,
                                     @"found": [@{@"do": @"tap"} mutableCopy], @"missing": [@{@"do": @"next"} mutableCopy]} mutableCopy];
        if (lastShot) st[@"shot"] = lastShot;
        add(st);
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Label" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        add([@{@"type": @"label", @"name": [NSString stringWithFormat:@"Label %lu", (unsigned long)LabelsOf(ws.steps).count + 1], @"delay": @0} mutableCopy]);
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Go To" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        add([@{@"type": @"goto", @"name": @"", @"delay": @0, @"label": LabelsOf(ws.steps).firstObject ?: @"", @"max": @0} mutableCopy]);
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Wait" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
        add([@{@"type": @"wait", @"name": @"", @"delay": @0, @"seconds": @1.0} mutableCopy]);
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.view;
    a.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:a animated:YES completion:nil];
}

- (NSString *)describe:(NSDictionary *)s {
    NSString *type = s[@"type"];
    NSMutableArray *parts = [NSMutableArray array];
    if ([s[@"delay"] doubleValue] > 0) [parts addObject:[@"after " stringByAppendingString:Secs([s[@"delay"] doubleValue])]];
    if ([type isEqualToString:@"touch"]) {
        [parts addObject:Secs([RFStore durationOf:s])];
        if ([s[@"cond"][@"on"] boolValue]) [parts addObject:@"waits for image"];
    } else if ([type isEqualToString:@"if"]) {
        NSString *f = s[@"found"][@"do"] ?: @"tap", *m = s[@"missing"][@"do"] ?: @"next";
        NSString *(^say)(NSString *, NSDictionary *) = ^NSString *(NSString *d, NSDictionary *b) {
            if ([d isEqualToString:@"tap"]) return @"tap it";
            if ([d isEqualToString:@"goto"]) return [NSString stringWithFormat:@"go to %@", b[@"label"] ?: @"?"];
            if ([d isEqualToString:@"stop"]) return @"stop";
            return @"continue";
        };
        [parts addObject:[NSString stringWithFormat:@"found: %@, else: %@", say(f, s[@"found"]), say(m, s[@"missing"])]];
    } else if ([type isEqualToString:@"goto"]) [parts addObject:[NSString stringWithFormat:@"→ %@%@", s[@"label"] ?: @"?", [s[@"max"] integerValue] ? [NSString stringWithFormat:@" (%ld×)", (long)[s[@"max"] integerValue]] : @""]];
    else if ([type isEqualToString:@"wait"]) [parts addObject:Secs([s[@"seconds"] doubleValue])];
    else if ([type isEqualToString:@"screen"]) [parts addObject:@"tap to turn into a step"];
    return [parts componentsJoinedByString:@" · "];
}

- (void)build {
    NSMutableDictionary *r = self.record;
    __weak typeof(self) ws = self;

    RFSection *gen = [self section:nil footer:@"The label is shown on the console. \"All Apps\" shows this record in every app."];
    [self add:TextCell(@"Label", r[@"label"], ^(NSString *t) { ws.record[@"label"] = t.length ? t : @"Rec"; ws.title = ws.record[@"label"]; [ws save]; }) to:gen tap:nil];
    [self add:ValueCell(@"App", [RFStore nameFor:r[@"app"]], YES) to:gen tap:^{
        RFAppPicker *p = [RFAppPicker new];
        p.title = @"App";
        p.chosen = [NSMutableSet setWithObject:ws.record[@"app"] ?: @""];
        p.done = ^(NSArray *ids) { ws.record[@"app"] = ids.firstObject; ws.record[@"appName"] = [RFStore nameFor:ids.firstObject]; [ws save]; };
        [ws.navigationController pushViewController:p animated:YES];
    }];
    [self add:SegmentCell(@[@"This App", @"All Apps"], [r[@"scope"] integerValue], ^(NSInteger i) { ws.record[@"scope"] = @(i); [ws save]; }) to:gen tap:nil];

    RFSection *list = [self section:@"Script" footer:@"Taps, swipes, image checks, loops, jumps and waits, run one after the other."];
    self.stepsSection = -1;
    UITableViewCell *sc = ValueCell(@"Edit Script", [NSString stringWithFormat:@"%lu steps · %@", (unsigned long)self.steps.count, Secs([RFStore lengthOf:@{@"steps": self.steps}])], YES);
    sc.imageView.image = [UIImage systemImageNamed:@"list.bullet.rectangle.portrait"];
    [self add:sc to:list tap:^{
        RFScriptEditor *e = [RFScriptEditor new];
        e.record = ws.record;
        e.steps = ws.steps;
        [ws.navigationController pushViewController:e animated:YES];
    }];

    NSDictionary *lastRun = [NSDictionary dictionaryWithContentsOfFile:[[RFStore dirFor:self.record[@"id"]] stringByAppendingPathComponent:@"lastrun.plist"]];
    RFSection *lr = [self section:@"Last Run" footer:@"The last 20 items before the replay stopped, and why it stopped."];
    UITableViewCell *lc = ValueCell(@"Last Run", lastRun ? lastRun[@"reason"] : @"Not played yet", lastRun != nil);
    lc.imageView.image = [UIImage systemImageNamed:@"clock.arrow.circlepath"];
    [self add:lc to:lr tap:lastRun ? ^{
        RFLastRunController *c = [[RFLastRunController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        c.record = ws.record;
        c.steps = ws.steps;
        c.run = lastRun;
        [ws.navigationController pushViewController:c animated:YES];
    } : nil];

    NSArray *shotFiles = [RFStore shotsIn:self.record[@"id"]];
    RFSection *shs = [self section:nil footer:nil];
    UITableViewCell *shc = ValueCell(@"Screenshots", shotFiles.count ? [NSString stringWithFormat:@"%lu", (unsigned long)shotFiles.count] : @"None", YES);
    shc.imageView.image = [UIImage systemImageNamed:@"photo.stack"];
    [self add:shc to:shs tap:^{
        RFShotsController *c = [[RFShotsController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        c.record = [RFStore recordWithID:ws.record[@"id"]] ?: ws.record;   // this screen reloads when you come back
        [ws.navigationController pushViewController:c animated:YES];
    }];

    RFSection *page = [self section:@"Console Page" footer:@"Double-tap the console's upper button to switch between pages."];
    [self add:SegmentCell(@[@"Main", @"Sub", @"Back"], [r[@"page"] integerValue], ^(NSInteger i) { ws.record[@"page"] = @(i); [ws save]; }) to:page tap:nil];

    RFSection *rep = [self section:@"Replay" footer:@"Repeat 0 replays until you stop it (tap the console, touch the screen or press a button)."];
    [self add:StepperCell(@"Repeat", r[@"repeat"] ? [r[@"repeat"] doubleValue] : 1, 0, 9999, 1, ^NSString *(double v) { return v == 0 ? @"∞" : [NSString stringWithFormat:@"%.0f×", v]; }, ^(double v) {
        ws.record[@"repeat"] = @((NSInteger)v); [ws save];
    }) to:rep tap:nil];
    [self add:StepperCell(@"Wait Between", [r[@"interval"] doubleValue], 0, 3600, 0.5, ^NSString *(double v) { return [NSString stringWithFormat:@"%.1f s", v]; }, ^(double v) {
        ws.record[@"interval"] = @(v); [ws save];
    }) to:rep tap:nil];
    [self add:StepperCell(@"Speed", r[@"speed"] ? [r[@"speed"] doubleValue] : 1, 0.25, 8, 0.25, ^NSString *(double v) { return [NSString stringWithFormat:@"%g×", v]; }, ^(double v) {
        ws.record[@"speed"] = @(v); [ws save];
    }) to:rep tap:nil];


    RFSection *more = [self section:nil footer:nil];
    [self add:ButtonCell(@"Share Record…", NO) to:more tap:^{
        NSString *err = nil;
        NSURL *url = [RFStore exportRecord:ws.record[@"id"] error:&err];
        if (!url) { Alert(ws, @"Can't Share", err); return; }
        UIActivityViewController *a = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
        a.popoverPresentationController.sourceView = ws.view;
        [ws presentViewController:a animated:YES completion:nil];
    }];
    [self add:ButtonCell(@"Duplicate", NO) to:more tap:^{
        [RFStore duplicateRecord:ws.record[@"id"]];
        [ws.navigationController popViewControllerAnimated:YES];
    }];
    [self add:ButtonCell(@"Delete Record", YES) to:more tap:^{
        UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Delete Record?" message:@"This can't be undone." preferredStyle:UIAlertControllerStyleAlert];
        [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [a addAction:[UIAlertAction actionWithTitle:@"Delete" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x) {
            [RFStore deleteRecord:ws.record[@"id"]];
            [ws.navigationController popViewControllerAnimated:YES];
        }]];
        [ws presentViewController:a animated:YES completion:nil];
    }];
}

// reorder and delete steps (only in the Steps section, not the Add row)
- (BOOL)isStepRow:(NSIndexPath *)ip { return ip.section == self.stepsSection && ip.row < (NSInteger)self.steps.count; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)ip { return [self isStepRow:ip]; }
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)ip { return [self isStepRow:ip]; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)ip {
    return [self isStepRow:ip] ? UITableViewCellEditingStyleDelete : UITableViewCellEditingStyleNone;
}
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)ip { return [self isStepRow:ip]; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {
    if (to.section < self.stepsSection) return [NSIndexPath indexPathForRow:0 inSection:self.stepsSection];
    if (to.section > self.stepsSection || to.row >= (NSInteger)self.steps.count)
        return [NSIndexPath indexPathForRow:(NSInteger)self.steps.count - 1 inSection:self.stepsSection];
    return to;
}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    id s = self.steps[from.row];
    [self.steps removeObjectAtIndex:from.row];
    [self.steps insertObject:s atIndex:to.row];
    [self save];
    dispatch_async(dispatch_get_main_queue(), ^{ [self rebuild]; });
}
- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)ip {
    if (style != UITableViewCellEditingStyleDelete || ![self isStepRow:ip]) return;
    [self.steps removeObjectAtIndex:ip.row];
    [self save];
    [self rebuild];
}
@end

#pragma mark - Settings

@interface RFLogController : UIViewController
@end
@implementation RFLogController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Log";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    UITextView *t = [[UITextView alloc] initWithFrame:self.view.bounds];
    t.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    t.editable = NO;
    t.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightRegular];
    t.text = [NSString stringWithContentsOfFile:[RF_DIR stringByAppendingPathComponent:@"Reflex-SpringBoard.txt"] encoding:NSUTF8StringEncoding error:nil] ?: @"(empty)";
    [self.view addSubview:t];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAction target:self action:@selector(share)];
    dispatch_async(dispatch_get_main_queue(), ^{ [t scrollRangeToVisible:NSMakeRange(t.text.length, 0)]; });
}
- (void)share {
    NSURL *u = [NSURL fileURLWithPath:[RF_DIR stringByAppendingPathComponent:@"Reflex-SpringBoard.txt"]];
    UIActivityViewController *a = [[UIActivityViewController alloc] initWithActivityItems:@[u] applicationActivities:nil];
    a.popoverPresentationController.barButtonItem = self.navigationItem.rightBarButtonItem;
    [self presentViewController:a animated:YES completion:nil];
}
@end

@interface RFSettingsController : RFFormController
@property (nonatomic, strong) NSMutableDictionary *settings;
@end

// Settings → Appearance, on every window of the app
void RFApplyTheme(void) {
    NSInteger t = [[RFStore settings][@"theme"] integerValue];
    UIUserInterfaceStyle st = t == 1 ? UIUserInterfaceStyleDark : t == 2 ? UIUserInterfaceStyleLight : UIUserInterfaceStyleUnspecified;
    for (UIWindow *w in UIApplication.sharedApplication.windows) w.overrideUserInterfaceStyle = st;
}

@implementation RFSettingsController
- (void)save { [RFStore saveSettings:self.settings]; }
- (void)viewDidLoad {
    self.title = @"Settings";
    self.settings = [RFStore settings];
    [super viewDidLoad];
}
- (void)build {
    NSMutableDictionary *st = self.settings;
    __weak typeof(self) ws = self;

    RFSection *svc = [self section:nil footer:@"Turns Reflex off without removing it: the console disappears and nothing is recorded."];
    [self add:SwitchCell(@"Reflex Enabled", [st[@"enabled"] boolValue], ^(BOOL v) { st[@"enabled"] = @(v); [ws save]; }) to:svc tap:nil];

    RFSection *con = [self section:@"Console" footer:@"\"With Records\" shows the console only in apps that have records."];
    [self add:SegmentCell(@[@"Always", @"With Records", @"Hidden"], [st[@"consoleMode"] integerValue], ^(NSInteger i) { st[@"consoleMode"] = @(i); [ws save]; }) to:con tap:nil];
    [self add:SliderCell(@"Size", [st[@"consoleScale"] doubleValue], 0.6, 1.6, ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f%%", v * 100]; }, ^(double v) {
        st[@"consoleScale"] = @(round(v * 20) / 20); [ws save];
    }) to:con tap:nil];
    [self add:SliderCell(@"Opacity", [st[@"consoleAlpha"] doubleValue], 0.2, 1, ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f%%", v * 100]; }, ^(double v) {
        st[@"consoleAlpha"] = @(round(v * 20) / 20); [ws save];
    }) to:con tap:nil];

    RFSection *btn = [self section:@"Console Buttons" footer:@"Hidden buttons are skipped when you flick through the console."];
    [self add:SwitchCell(@"Show Record", [st[@"consoleShowRecord"] boolValue], ^(BOOL v) { st[@"consoleShowRecord"] = @(v); [ws save]; }) to:btn tap:nil];
    [self add:SwitchCell(@"Show Screenshot", [st[@"consoleShowShot"] boolValue], ^(BOOL v) { st[@"consoleShowShot"] = @(v); [ws save]; }) to:btn tap:nil];

    RFSection *ed = [self section:@"Script Editor" footer:@"The coloured lines on the left that link jumps and loops."];
    [self add:SwitchCell(@"Show Jump Lines", [st[@"jumpLines"] boolValue], ^(BOOL v) { st[@"jumpLines"] = @(v); [ws save]; }) to:ed tap:nil];

    RFSection *look = [self section:@"Appearance" footer:@"For the app and the floating console. System follows your phone's setting."];
    [self add:SegmentCell(@[@"System", @"Dark", @"Light"], [st[@"theme"] integerValue], ^(NSInteger i) { st[@"theme"] = @(i); [ws save]; RFApplyTheme(); }) to:look tap:nil];

    BOOL gap = [st[@"recordMode"] integerValue] == RFRecordTillGap;
    RFSection *rec = [self section:@"Recording" footer:gap ?
        @"Till Gap: recording ends by itself when you stop touching for this long." :
        @"Simple: recording ends when you tap the console or press a button."];
    [self add:SegmentCell(@[@"Simple", @"Till Gap"], gap ? 1 : 0, ^(NSInteger i) { st[@"recordMode"] = @(i); [ws save]; [ws rebuild]; }) to:rec tap:nil];
    if (gap) [self add:StepperCell(@"Gap", [st[@"gapSeconds"] doubleValue], 0.5, 30, 0.5, ^NSString *(double v) { return [NSString stringWithFormat:@"%.1f s", v]; }, ^(double v) {
        st[@"gapSeconds"] = @(v); [ws save];
    }) to:rec tap:nil];
    [self add:SwitchCell(@"Edit after Recording", [st[@"editAfterRecording"] boolValue], ^(BOOL v) { st[@"editAfterRecording"] = @(v); [ws save]; }) to:rec tap:nil];
    [self add:SwitchCell(@"Save Screens While Recording", [st[@"captureImages"] boolValue], ^(BOOL v) { st[@"captureImages"] = @(v); [ws save]; }) to:rec tap:nil];

    RFSection *play = [self section:@"Replay" footer:@"Touching the screen or pressing the side, volume or Home button stops a replay (and ends a recording)."];
    [self add:SwitchCell(@"Stop on Touch", [st[@"stopOnTouch"] boolValue], ^(BOOL v) { st[@"stopOnTouch"] = @(v); [ws save]; }) to:play tap:nil];
    [self add:SwitchCell(@"Stop on Buttons", [st[@"stopOnButton"] boolValue], ^(BOOL v) { st[@"stopOnButton"] = @(v); [ws save]; }) to:play tap:nil];
    [self add:StepperCell(@"Start Delay", [st[@"startDelay"] doubleValue], 0, 30, 0.5, ^NSString *(double v) { return [NSString stringWithFormat:@"%.1f s", v]; }, ^(double v) {
        st[@"startDelay"] = @(v); [ws save];
    }) to:play tap:nil];

    NSArray *restricted = st[@"restricted"];
    RFSection *apps = [self section:@"Apps" footer:@"Reflex hides its console in these apps. It's always hidden in Reflex itself and on the Lock Screen."];
    [self add:ValueCell(@"Restricted Apps", restricted.count ? [NSString stringWithFormat:@"%lu", (unsigned long)restricted.count] : @"None", YES) to:apps tap:^{
        RFAppPicker *p = [RFAppPicker new];
        p.title = @"Restricted Apps";
        p.multiple = YES;
        p.chosen = [NSMutableSet setWithArray:ws.settings[@"restricted"] ?: @[]];
        p.done = ^(NSArray *ids) { ws.settings[@"restricted"] = ids; [ws save]; [ws rebuild]; };
        [ws.navigationController pushViewController:p animated:YES];
    }];

    RFSection *about = [self section:@"About" footer:@"Reflex records your touches and replays them with one tap, like FRep on Android. Free and open source (GPL-3.0)."];
    [self add:ValueCell(@"Version", NSBundle.mainBundle.infoDictionary[@"CFBundleShortVersionString"] ?: RF_APP_VERSION, NO) to:about tap:nil];
    [self add:ValueCell(@"Log", nil, YES) to:about tap:^{ [ws.navigationController pushViewController:[RFLogController new] animated:YES]; }];
    [self add:ValueCell(@"Source Code", @"GitHub", YES) to:about tap:^{
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"https://github.com/stefanncm/reflex"] options:@{} completionHandler:nil];
    }];
}
@end

#pragma mark - Records list

@interface RFRecordsController () <UIDocumentPickerDelegate>
@property (nonatomic, copy) NSArray<NSString *> *apps;                          // section order
@property (nonatomic, copy) NSDictionary<NSString *, NSArray *> *byApp;
@end

@implementation RFRecordsController
- (instancetype)init { return [super initWithStyle:UITableViewStyleInsetGrouped]; }
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Reflex";
    UIBarButtonItem *gear = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:self action:@selector(openSettings)];
    UIBarButtonItem *plus = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(newRecord)];
    self.navigationItem.rightBarButtonItems = @[gear, plus];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.down"] style:UIBarButtonItemStylePlain target:self action:@selector(pickImport)];
    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(pulled:) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = rc;
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reload) name:UIApplicationWillEnterForegroundNotification object:nil];
}
- (void)viewWillAppear:(BOOL)animated { [super viewWillAppear:animated]; [self reload]; }
- (void)pulled:(UIRefreshControl *)rc { [self reload]; [rc endRefreshing]; }
- (void)reload {
    NSMutableDictionary *by = [NSMutableDictionary dictionary];
    NSMutableArray *order = [NSMutableArray array];
    for (NSDictionary *r in [RFStore allRecords]) {
        NSString *app = r[@"app"] ?: RF_HOME_ID;
        if (!by[app]) { by[app] = [NSMutableArray array]; [order addObject:app]; }
        [by[app] addObject:r];
    }
    [order sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) { return [[RFStore nameFor:a] localizedCaseInsensitiveCompare:[RFStore nameFor:b]]; }];
    self.apps = order;
    self.byApp = by;
    [self.tableView reloadData];
}
// "+": an empty record for an app, to build from steps and screenshots
- (void)newRecord {
    RFAppPicker *p = [RFAppPicker new];
    p.title = @"New Record For…";
    p.chosen = [NSMutableSet set];
    __weak typeof(self) ws = self;
    p.done = ^(NSArray *ids) {
        NSString *app = ids.firstObject;
        if (!app) return;
        NSInteger n = 1;
        for (NSDictionary *r in [RFStore allRecords]) if ([r[@"app"] isEqualToString:app]) n++;
        CGRect fixed = UIScreen.mainScreen.fixedCoordinateSpace.bounds;
        NSString *rid = NSUUID.UUID.UUIDString;
        NSDictionary *rec = @{@"version": @2, @"id": rid, @"label": [NSString stringWithFormat:@"Script %ld", (long)n], @"app": app,
                              @"appName": [RFStore nameFor:app], @"scope": @0, @"page": @(RFPageMain), @"repeat": @1, @"interval": @0,
                              @"speed": @1.0, @"created": @((long long)NSDate.date.timeIntervalSince1970),
                              @"screen": @[@(fixed.size.width), @(fixed.size.height)], @"steps": @[]};
        [RFStore saveRecord:rec];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [ws openRecord:rid]; });
    };
    [self.navigationController pushViewController:p animated:YES];
}
- (void)openSettings { [self.navigationController pushViewController:[RFSettingsController new] animated:YES]; }
- (void)openScript:(NSString *)rid {   // the console's press-and-hold: straight to the script's items
    NSMutableDictionary *r = [RFStore recordWithID:rid];
    if (!r) return;
    [self.navigationController popToRootViewControllerAnimated:NO];
    RFRecordController *c = [RFRecordController new];
    c.record = r;
    [c loadViewIfNeeded];
    RFScriptEditor *e = [RFScriptEditor new];
    e.record = c.record;
    e.steps = c.steps;
    [self.navigationController pushViewController:c animated:NO];
    [self.navigationController pushViewController:e animated:YES];
}
- (void)openRecord:(NSString *)rid {
    NSMutableDictionary *r = [RFStore recordWithID:rid];
    if (!r) return;
    [self.navigationController popToRootViewControllerAnimated:NO];
    RFRecordController *c = [RFRecordController new];
    c.record = r;
    [self.navigationController pushViewController:c animated:YES];
}
- (void)pickImport {
    UTType *t = [UTType typeWithFilenameExtension:@"reflex"] ?: UTTypeData;
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[t, UTTypeZIP, UTTypeData] asCopy:YES];
    p.delegate = self;
    [self presentViewController:p animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)c didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    for (NSURL *u in urls) [self importURL:u];
}
- (void)importURL:(NSURL *)url {
    NSString *err = nil;
    NSString *rid = [RFStore importFile:url error:&err];
    if (!rid) { Alert(self, @"Can't Import", err); return; }
    [self reload];
    [self openRecord:rid];
}

// Section 0: the Show Console switch; then one section per app.
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 1 + MAX(1, (NSInteger)self.apps.count); }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s == 0) return 2;
    s--;
    return self.apps.count ? (NSInteger)self.byApp[self.apps[s]].count : 0;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s > 0 && self.apps.count ? [RFStore nameFor:self.apps[s - 1]] : nil; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"The floating console over your apps. You can also add the Reflex toggle in Settings → Control Center. Screenshots holds the pictures taken with the console's camera.";
    if (self.apps.count) return nil;
    return @"No records yet.\n\nOpen any app and use the floating console: tap ● on its lower button to record your touches, tap it again to stop. "
            "Tap ▶ to replay. Tap or flick the upper button to choose a record (past Record comes the camera, for screenshots), double-tap it to switch pages, "
            "hold it to edit the record here. Drag the lower button to move the console.\n\n"
            "Or tap + to build a script from steps: taps, image checks (\"if this is on screen, tap it or go to…\"), labels, go to, waits.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == 0 && ip.row == 1) {
        NSUInteger n = 0;
        for (NSDictionary *a in [RFStore libraryApps]) n += [a[@"count"] unsignedIntegerValue];
        UITableViewCell *c = ValueCell(@"Screenshots", n ? [NSString stringWithFormat:@"%lu", (unsigned long)n] : @"None", YES);
        c.imageView.image = [UIImage systemImageNamed:@"photo.stack"];
        return c;
    }
    if (ip.section == 0) {
        return SwitchCell(@"Show Console", [[RFStore settings][@"consoleVisible"] boolValue], ^(BOOL on) {
            NSMutableDictionary *st = [RFStore settings];
            st[@"consoleVisible"] = @(on);
            if (on) st[@"enabled"] = @YES;
            [RFStore saveSettings:st];
        });
    }
    ip = [NSIndexPath indexPathForRow:ip.row inSection:ip.section - 1];
    UITableViewCell *c = [t dequeueReusableCellWithIdentifier:@"rec"] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"rec"];
    NSDictionary *r = self.byApp[self.apps[ip.section]][ip.row];
    UIListContentConfiguration *cfg = [UIListContentConfiguration subtitleCellConfiguration];
    cfg.text = r[@"label"];
    NSInteger rep = r[@"repeat"] ? [r[@"repeat"] integerValue] : 1;
    NSArray *steps = RFStepsOf(r);
    NSUInteger n = steps.count, images = 0;
    for (NSDictionary *s in steps) if ([s[@"cond"][@"on"] boolValue] || [s[@"type"] isEqualToString:@"if"]) images++;
    NSMutableArray *parts = [NSMutableArray arrayWithObjects:RFPageName([r[@"page"] integerValue]),
                             [NSString stringWithFormat:@"%lu steps", (unsigned long)n], Secs([RFStore lengthOf:r]), nil];
    if (rep != 1) [parts addObject:rep == 0 ? @"∞" : [NSString stringWithFormat:@"%ld×", (long)rep]];
    if (images) [parts addObject:[NSString stringWithFormat:@"%lu image checks", (unsigned long)images]];
    if ([r[@"scope"] integerValue] == 1) [parts addObject:@"all apps"];
    cfg.secondaryText = [parts componentsJoinedByString:@" · "];
    cfg.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    cfg.image = [RFStore iconFor:r[@"app"]];
    cfg.imageProperties.maximumSize = CGSizeMake(34, 34);
    cfg.imageProperties.cornerRadius = 8;
    c.contentConfiguration = cfg;
    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == 0 && ip.row == 1) { [self.navigationController pushViewController:[[RFLibraryController alloc] initWithStyle:UITableViewStyleInsetGrouped] animated:YES]; return; }
    if (ip.section == 0) return;
    [self openRecord:self.byApp[self.apps[ip.section - 1]][ip.row][@"id"]];
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    if (!self.apps.count || ip.section == 0) return nil;
    ip = [NSIndexPath indexPathForRow:ip.row inSection:ip.section - 1];
    NSString *rid = self.byApp[self.apps[ip.section]][ip.row][@"id"];
    __weak typeof(self) ws = self;
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [RFStore deleteRecord:rid]; [ws reload]; done(YES);
    }];
    UIContextualAction *dup = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:@"Duplicate" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [RFStore duplicateRecord:rid]; [ws reload]; done(YES);
    }];
    dup.backgroundColor = RFTint();
    return [UISwipeActionsConfiguration configurationWithActions:@[del, dup]];
}
@end
