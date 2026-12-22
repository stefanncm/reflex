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
@property (nonatomic, copy) void (^done)(NSArray *points, NSArray *rect);
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIView *canvas;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) RFOverlay *overlay;
@property (nonatomic, strong) UILabel *hint;
@end

@implementation RFZoomEditor {
    CGPoint _boxStart;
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
    } else self.title = self.boxMode ? @"Draw the Box" : @"Place the Touch";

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
    self.hint.text = self.boxMode ? @"Drag with one finger to draw the box.\nPinch to zoom, two fingers to move." :
                                    @"Tap where the touch should go.\nPinch to zoom, two fingers to move.";
}
- (void)modeChanged:(UISegmentedControl *)s { self.boxMode = s.selectedSegmentIndex == 1; [self updateHint]; }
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
    if (!self.boxMode) [self placeTouchAt:[self unitPoint:g]];
}
- (void)drag:(UIPanGestureRecognizer *)g {
    CGPoint u = [self unitPoint:g];
    if (!self.boxMode) { [self placeTouchAt:u]; return; }
    if (g.state == UIGestureRecognizerStateBegan) _boxStart = u;
    double x = MIN(_boxStart.x, u.x), y = MIN(_boxStart.y, u.y), w = fabs(u.x - _boxStart.x), h = fabs(u.y - _boxStart.y);
    if (w < 0.01 || h < 0.005) return;
    self.rect = @[@(x), @(y), @(w), @(h)];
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

#pragma mark - Step editor

static NSArray<NSString *> *LabelsOf(NSArray *steps) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *s in steps) if ([s[@"type"] isEqualToString:@"label"] && [s[@"name"] length]) [out addObject:s[@"name"]];
    return out;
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
- (UIImage *)shotImage { NSString *p = [self shotPath]; return p ? [UIImage imageWithContentsOfFile:p] : nil; }
- (NSArray *)boxArray {
    NSMutableDictionary *s = self.step;
    return [s[@"type"] isEqualToString:@"if"] ? s[@"rect"] : s[@"cond"][@"rect"];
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
    return [t isEqualToString:@"touch"] || [t isEqualToString:@"if"] || [t isEqualToString:@"screen"];
}
- (void)refreshPreview {
    self.preview.imageView.image = [self shotImage];
    BOOL touch = [self.step[@"type"] isEqualToString:@"touch"];
    self.preview.overlay.points = touch ? self.step[@"points"] : nil;
    NSArray *box = [self boxArray];
    BOOL showBox = [self.step[@"type"] isEqualToString:@"if"] || [self.step[@"cond"][@"on"] boolValue];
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
    BOOL isIf = [type isEqualToString:@"if"];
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
    NSArray *shots = [RFStore shotsIn:self.record[@"id"]];
    if (!shots.count) { Alert(self, @"No Screenshots", @"This record has no screen pictures. Take some with the console's 📷 (swipe its upper button past New Recording)."); return; }
    __weak typeof(self) ws = self;
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Use Screenshot" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSUInteger n = 0;
    for (NSString *f in shots) {
        // name it after the step that took it, when there is one
        NSString *title = f;
        for (NSDictionary *s in self.steps) if ([s[@"shot"] isEqualToString:f] && [s[@"name"] length]) { title = [NSString stringWithFormat:@"%@ (%@)", s[@"name"], f]; break; }
        UIAlertAction *act = [UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) {
            ws.step[@"shot"] = f; [ws save]; [ws rebuild];
        }];
        UIImage *t = [RFStore thumbFor:self.record[@"id"] shot:f];
        if (t) [act setValue:[t imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] forKey:@"image"];
        [a addAction:act];
        if (++n >= 40) break;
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
        RFSection *g = [self section:@"Go To" footer:@"Jumps to the label. \"At Most\" limits how often (0 = always), so a loop ends by itself."];
        [self add:ValueCell(@"Label", [s[@"label"] length] ? s[@"label"] : @"Choose…", YES) to:g tap:^{
            PickLabel(ws, ws.steps, ^(NSString *l) { ws.step[@"label"] = l; [ws save]; [ws rebuild]; });
        }];
        [self add:StepperCell(@"At Most", [s[@"max"] doubleValue], 0, 9999, 1, ^NSString *(double v) { return v == 0 ? @"Always" : [NSString stringWithFormat:@"%.0f×", v]; }, ^(double v) {
            ws.step[@"max"] = @((NSInteger)v); [ws save];
        }) to:g tap:nil];
    } else if ([type isEqualToString:@"wait"]) {
        RFSection *w = [self section:@"Wait" footer:nil];
        [self add:StepperCell(@"Seconds", [s[@"seconds"] doubleValue], 0, 3600, 0.5, ^NSString *(double v) { return Secs(v); }, ^(double v) {
            ws.step[@"seconds"] = @(v); [ws save];
        }) to:w tap:nil];
    }

    if ([self hasPictureHeader]) {
        RFSection *pic = [self section:nil footer:nil];
        [self add:ValueCell(@"Screenshot", s[@"shot"] ?: @"None", YES) to:pic tap:^{ [ws pickShot]; }];
    }
    RFSection *more = [self section:nil footer:nil];
    [self add:ButtonCell(@"Duplicate Step", NO) to:more tap:^{
        NSData *d = [NSJSONSerialization dataWithJSONObject:ws.step options:0 error:nil];
        NSMutableDictionary *copy = [NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil];
        if ([copy[@"name"] length]) copy[@"name"] = [copy[@"name"] stringByAppendingString:@" copy"];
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
    RFSection *info = [self section:@"Touch" footer:@"Tap the picture to zoom in and place the touch exactly."];
    [self add:ValueCell(@"Length", Secs([RFStore durationOf:s]), NO) to:info tap:nil];
    if (![self shotPath]) {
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
    RFSection *f = [self section:@"If Not Found" footer:@"Stop ends the replay. Skip leaves out this touch. Continue touches anyway. Go To jumps to a label."];
    [self add:SegmentCell(@[@"Stop", @"Skip", @"Continue", @"Go To"], fail, ^(NSInteger i) { c[@"fail"] = @(i); [ws save]; [ws rebuild]; }) to:f tap:nil];
    if (fail == RFFailGoto)
        [self add:ValueCell(@"Label", [c[@"failLabel"] length] ? c[@"failLabel"] : @"Choose…", YES) to:f tap:^{
            PickLabel(ws, ws.steps, ^(NSString *l) { c[@"failLabel"] = l; [ws save]; [ws rebuild]; });
        }];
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

    NSArray *foundOpts = @[@"next", @"tap", @"goto", @"stop"];
    NSInteger fi = [foundOpts indexOfObject:s[@"found"][@"do"] ?: @"tap"];
    RFSection *fs = [self section:@"When Found" footer:@"Tap It touches the middle of the box, where the image was found."];
    [self add:SegmentCell(@[@"Continue", @"Tap It", @"Go To", @"Stop"], fi == NSNotFound ? 1 : fi, ^(NSInteger i) {
        ws.step[@"found"][@"do"] = foundOpts[i]; [ws save]; [ws rebuild];
    }) to:fs tap:nil];
    if ([s[@"found"][@"do"] isEqualToString:@"goto"])
        [self add:ValueCell(@"Label", [s[@"found"][@"label"] length] ? s[@"found"][@"label"] : @"Choose…", YES) to:fs tap:^{
            PickLabel(ws, ws.steps, ^(NSString *l) { ws.step[@"found"][@"label"] = l; [ws save]; [ws rebuild]; });
        }];

    NSArray *missOpts = @[@"next", @"goto", @"stop"];
    NSInteger mi = [missOpts indexOfObject:s[@"missing"][@"do"] ?: @"next"];
    RFSection *ms = [self section:@"When Not Found" footer:nil];
    [self add:SegmentCell(@[@"Continue", @"Go To", @"Stop"], mi == NSNotFound ? 0 : mi, ^(NSInteger i) {
        ws.step[@"missing"][@"do"] = missOpts[i]; [ws save]; [ws rebuild];
    }) to:ms tap:nil];
    if ([s[@"missing"][@"do"] isEqualToString:@"goto"])
        [self add:ValueCell(@"Label", [s[@"missing"][@"label"] length] ? s[@"missing"][@"label"] : @"Choose…", YES) to:ms tap:^{
            PickLabel(ws, ws.steps, ^(NSString *l) { ws.step[@"missing"][@"label"] = l; [ws save]; [ws rebuild]; });
        }];
    BOOL jumps = [s[@"found"][@"do"] isEqualToString:@"goto"] || [s[@"missing"][@"do"] isEqualToString:@"goto"];
    if (jumps) {
        RFSection *mx = [self section:nil footer:@"Repeat a part while an image is still on screen: put a Label before it, then this check with When Found → Go To that label. \"At Most\" stops the loop after that many jumps (0 = no limit)."];
        [self add:StepperCell(@"At Most", [s[@"max"] doubleValue], 0, 9999, 1, ^NSString *(double v) { return v == 0 ? @"No limit" : [NSString stringWithFormat:@"%.0f×", v]; }, ^(double v) {
            ws.step[@"max"] = @((NSInteger)v); [ws save];
        }) to:mx tap:nil];
    }
}
@end

#pragma mark - Script editor (like FRep2's record editor)

// Two columns: the steps on the left (numbered cards, jumps drawn as arrows in the left margin),
// ready-made blocks ("presets") on the right. Tap a step to select it (new blocks go after it),
// tap it again to edit it, hold it for more. Undo keeps every change.
static UIColor *Hex(uint32_t h) { return [UIColor colorWithRed:((h >> 16) & 255) / 255.0 green:((h >> 8) & 255) / 255.0 blue:(h & 255) / 255.0 alpha:1]; }

static NSString *StepSymbol(NSDictionary *s) {
    NSString *type = s[@"type"] ?: @"touch";
    if ([type isEqualToString:@"if"]) return @"eye.fill";
    if ([type isEqualToString:@"label"]) return @"flag.fill";
    if ([type isEqualToString:@"goto"]) return @"arrow.uturn.up";
    if ([type isEqualToString:@"wait"]) return @"pause.fill";
    if ([type isEqualToString:@"screen"]) return @"camera.fill";
    if ([type isEqualToString:@"stop"]) return @"stop.fill";
    NSString *k = [RFStore kindOf:s];
    return [k isEqualToString:@"Swipe"] ? @"hand.draw.fill" : [k isEqualToString:@"Long Press"] ? @"hand.point.up.fill" : @"hand.tap.fill";
}
static UIColor *StepColor(NSDictionary *s) {
    NSString *type = s[@"type"] ?: @"touch";
    if ([type isEqualToString:@"if"]) return Hex(0x6A4CFF);
    if ([type isEqualToString:@"label"]) return Hex(0x2FB66A);
    if ([type isEqualToString:@"goto"] || [type isEqualToString:@"wait"]) return Hex(0xF5A623);
    if ([type isEqualToString:@"screen"]) return Hex(0x6B7280);
    if ([type isEqualToString:@"stop"]) return Hex(0xE5484D);
    return Hex(0x1F7AE0);
}

// Every jump in the script: from step -> to label step, with a colour (orange: go to / found, red: not found)
typedef struct { NSInteger from, to; int kind; } RFJump;   // kind 0 go to / found, 1 not found / fail
static NSArray<NSValue *> *JumpsOf(NSArray *steps) {
    NSMutableDictionary *labels = [NSMutableDictionary dictionary];
    for (NSUInteger i = 0; i < steps.count; i++)
        if ([steps[i][@"type"] isEqualToString:@"label"] && [steps[i][@"name"] length]) labels[steps[i][@"name"]] = @(i);
    NSMutableArray *out = [NSMutableArray array];
    void (^add)(NSInteger, NSString *, int) = ^(NSInteger from, NSString *label, int kind) {
        NSNumber *to = labels[label ?: @""];
        if (!to) return;
        RFJump j = {from, to.integerValue, kind};
        [out addObject:[NSValue valueWithBytes:&j objCType:@encode(RFJump)]];
    };
    for (NSUInteger i = 0; i < steps.count; i++) {
        NSDictionary *s = steps[i];
        NSString *t = s[@"type"];
        if ([t isEqualToString:@"goto"]) add(i, s[@"label"], 0);
        else if ([t isEqualToString:@"if"]) {
            if ([s[@"found"][@"do"] isEqualToString:@"goto"]) add(i, s[@"found"][@"label"], 0);
            if ([s[@"missing"][@"do"] isEqualToString:@"goto"]) add(i, s[@"missing"][@"label"], 1);
        } else if ([t isEqualToString:@"touch"] && [s[@"cond"][@"fail"] intValue] == RFFailGoto && [s[@"cond"][@"on"] boolValue])
            add(i, s[@"cond"][@"failLabel"], 1);
    }
    return out;
}

@interface RFStepCard : UITableViewCell
@property (nonatomic, strong) UIView *card, *iconBg;
@property (nonatomic, strong) UIImageView *icon, *badge;
@property (nonatomic, strong) UILabel *number, *title, *detail, *jump;
@end
@implementation RFStepCard
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:style reuseIdentifier:rid])) {
        self.backgroundColor = UIColor.clearColor;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.card = [UIView new];
        self.card.backgroundColor = Hex(0x2B3038);
        self.card.layer.cornerRadius = 10;
        self.card.layer.borderWidth = 2;
        [self.contentView addSubview:self.card];
        self.number = [UILabel new];
        self.number.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightBold];
        self.number.textColor = UIColor.whiteColor;
        self.number.textAlignment = NSTextAlignmentRight;
        [self.card addSubview:self.number];
        self.iconBg = [UIView new];
        self.iconBg.layer.cornerRadius = 17;
        [self.card addSubview:self.iconBg];
        self.icon = [UIImageView new];
        self.icon.tintColor = UIColor.whiteColor;
        self.icon.contentMode = UIViewContentModeCenter;
        [self.iconBg addSubview:self.icon];
        self.badge = [UIImageView new];
        self.badge.contentMode = UIViewContentModeScaleAspectFit;
        [self.card addSubview:self.badge];
        self.title = [UILabel new];
        self.title.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        self.title.textColor = UIColor.whiteColor;
        [self.card addSubview:self.title];
        self.detail = [UILabel new];
        self.detail.font = [UIFont systemFontOfSize:11];
        self.detail.textColor = [UIColor colorWithWhite:1 alpha:0.6];
        self.detail.numberOfLines = 2;
        [self.card addSubview:self.detail];
        self.jump = [UILabel new];
        self.jump.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
        self.jump.textAlignment = NSTextAlignmentCenter;
        self.jump.layer.cornerRadius = 7;
        self.jump.clipsToBounds = YES;
        [self.card addSubview:self.jump];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize b = self.contentView.bounds.size;
    self.card.frame = CGRectMake(24, 3, b.width - 28, b.height - 6);
    CGSize c = self.card.bounds.size;
    self.number.frame = CGRectMake(4, 0, 30, c.height);
    self.iconBg.frame = CGRectMake(38, (c.height - 34) / 2, 34, 34);
    self.icon.frame = self.iconBg.bounds;
    self.badge.frame = CGRectMake(60, (c.height - 34) / 2 - 4, 16, 16);
    CGFloat x = 80;
    [self.jump sizeToFit];
    CGFloat jw = self.jump.text.length ? self.jump.bounds.size.width + 10 : 0;
    self.jump.frame = CGRectMake(c.width - jw - 6, 6, jw, 16);
    self.title.frame = CGRectMake(x, 7, c.width - x - jw - 10, 17);
    self.detail.frame = CGRectMake(x, 24, c.width - x - 6, c.height - 28);
}
@end

@interface RFPresetCell : UITableViewCell
@end
@implementation RFPresetCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)rid {
    if ((self = [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid])) {
        self.backgroundColor = Hex(0x2B3038);
        self.textLabel.textColor = UIColor.whiteColor;
        self.textLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        self.textLabel.numberOfLines = 2;
        self.detailTextLabel.textColor = [UIColor colorWithWhite:1 alpha:0.55];
        self.detailTextLabel.font = [UIFont systemFontOfSize:10];
        self.detailTextLabel.numberOfLines = 2;
        UIView *sel = [UIView new];
        sel.backgroundColor = Hex(0x3C4554);
        self.selectedBackgroundView = sel;
    }
    return self;
}
@end

// Arrows for the jumps, in the steps list's left margin (scrolls with the list)
@interface RFJumpOverlay : UIView
@property (nonatomic, weak) UITableView *table;
@property (nonatomic, copy) NSArray<NSValue *> *jumps;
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
        CGFloat x = 20 - (lane % 4) * 4.5, ya = CGRectGetMidY(a) + (j.kind ? 6 : -6), yb = CGRectGetMidY(b);
        UIBezierPath *p = [UIBezierPath bezierPath];
        [p moveToPoint:CGPointMake(26, ya)];
        [p addLineToPoint:CGPointMake(x + 4, ya)];
        [p addQuadCurveToPoint:CGPointMake(x, ya + (yb > ya ? 4 : -4)) controlPoint:CGPointMake(x, ya)];
        [p addLineToPoint:CGPointMake(x, yb + (yb > ya ? -4 : 4))];
        [p addQuadCurveToPoint:CGPointMake(x + 4, yb) controlPoint:CGPointMake(x, yb)];
        [p addLineToPoint:CGPointMake(24, yb)];
        p.lineWidth = 2.5;
        p.lineCapStyle = kCGLineCapRound;
        p.lineJoinStyle = kCGLineJoinRound;
        UIColor *col = j.kind ? Hex(0xE5484D) : Hex(0xF5A623);
        [col setStroke];
        [p stroke];
        UIBezierPath *head = [UIBezierPath bezierPath];
        [head moveToPoint:CGPointMake(26, yb)];
        [head addLineToPoint:CGPointMake(20, yb - 4)];
        [head addLineToPoint:CGPointMake(20, yb + 4)];
        [head closePath];
        [col setFill];
        [head fill];
        lane++;
    }
}
@end

@interface RFScriptEditor : UIViewController <UITableViewDataSource, UITableViewDelegate, UITableViewDragDelegate, UITableViewDropDelegate>
@property (nonatomic, strong) NSMutableDictionary *record;
@property (nonatomic, strong) NSMutableArray *steps;
@property (nonatomic, strong) NSMutableArray<NSData *> *undo;
@property (nonatomic, strong) UITableView *list, *presets;
@property (nonatomic, strong) RFJumpOverlay *overlay;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic) NSInteger selected;   // -1: none (new blocks go at the end)
@end

@implementation RFScriptEditor
- (CGSize)screen {
    NSArray *s = self.record[@"screen"];
    return s.count == 2 ? CGSizeMake([s[0] doubleValue], [s[1] doubleValue]) : UIScreen.mainScreen.bounds.size;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = Hex(0x1B1F24);
    self.title = self.record[@"label"];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.undo = [NSMutableArray array];
    self.selected = -1;
    UIBarButtonItem *undo = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.uturn.backward"] style:UIBarButtonItemStylePlain target:self action:@selector(undoLast)];
    UIBarButtonItem *play = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"list.number"] style:UIBarButtonItemStylePlain target:self action:@selector(toggleReorder)];
    self.navigationItem.rightBarButtonItems = @[undo, play];

    // header row: "N steps" | "Presets"
    self.countLabel = [UILabel new];
    self.countLabel.textColor = UIColor.whiteColor;
    self.countLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
    self.countLabel.backgroundColor = Hex(0x39424E);
    self.countLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:self.countLabel];
    UILabel *pre = [UILabel new];
    pre.tag = 77;
    pre.text = @"Presets";
    pre.textColor = UIColor.whiteColor;
    pre.font = [UIFont systemFontOfSize:14 weight:UIFontWeightBold];
    pre.backgroundColor = Hex(0x2C3E50);
    pre.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:pre];

    self.list = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.list.backgroundColor = Hex(0x1B1F24);
    self.list.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.list.dataSource = self; self.list.delegate = self;
    self.list.dragDelegate = self; self.list.dropDelegate = self; self.list.dragInteractionEnabled = YES;
    self.list.rowHeight = 62;
    [self.list registerClass:RFStepCard.class forCellReuseIdentifier:@"step"];
    [self.view addSubview:self.list];
    self.overlay = [RFJumpOverlay new];
    self.overlay.table = self.list;
    self.overlay.backgroundColor = UIColor.clearColor;
    self.overlay.userInteractionEnabled = NO;
    [self.list addSubview:self.overlay];

    self.presets = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.presets.backgroundColor = Hex(0x1F252C);
    self.presets.separatorColor = Hex(0x1B1F24);
    self.presets.dataSource = self; self.presets.delegate = self;
    self.presets.rowHeight = 58;
    [self.presets registerClass:RFPresetCell.class forCellReuseIdentifier:@"preset"];
    [self.view addSubview:self.presets];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSMutableDictionary *fresh = [RFStore recordWithID:self.record[@"id"]];
    if (fresh) { self.record = fresh; self.steps = RFStepsOf(fresh); }
    [self reload];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGRect r = UIEdgeInsetsInsetRect(self.view.bounds, safe);
    CGFloat leftW = round(r.size.width * 0.56);
    self.countLabel.frame = CGRectMake(r.origin.x, r.origin.y, leftW, 40);
    [self.view viewWithTag:77].frame = CGRectMake(r.origin.x + leftW, r.origin.y, r.size.width - leftW, 40);
    self.list.frame = CGRectMake(r.origin.x, r.origin.y + 40, leftW, r.size.height - 40);
    self.presets.frame = CGRectMake(r.origin.x + leftW, r.origin.y + 40, r.size.width - leftW, r.size.height - 40);
    [self layoutOverlay];
}
- (void)layoutOverlay {
    CGFloat h = MAX(self.list.contentSize.height, self.list.bounds.size.height);
    self.overlay.frame = CGRectMake(0, 0, 28, h);
    self.overlay.jumps = JumpsOf(self.steps);
    [self.list bringSubviewToFront:self.overlay];
    [self.overlay setNeedsDisplay];
}
- (void)reload {
    self.countLabel.text = [NSString stringWithFormat:@"%lu steps · %@", (unsigned long)self.steps.count, Secs([RFStore lengthOf:@{@"steps": self.steps ?: @[]}])];
    if (self.selected >= (NSInteger)self.steps.count) self.selected = (NSInteger)self.steps.count - 1;
    [self.list reloadData];
    [self.list layoutIfNeeded];
    [self layoutOverlay];
}
- (void)snapshot {
    NSData *d = [NSJSONSerialization dataWithJSONObject:self.steps options:0 error:nil];
    if (d) [self.undo addObject:d];
    if (self.undo.count > 50) [self.undo removeObjectAtIndex:0];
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
- (void)toggleReorder { [self.list setEditing:!self.list.editing animated:YES]; }

- (NSString *)uniqueLabel:(NSString *)base {
    NSArray *have = LabelsOf(self.steps);
    for (int n = 1; ; n++) { NSString *l = [NSString stringWithFormat:@"%@ %d", base, n]; if (![have containsObject:l]) return l; }
}
- (NSString *)lastShot {
    NSInteger from = self.selected >= 0 ? self.selected : (NSInteger)self.steps.count - 1;
    for (NSInteger i = from; i >= 0; i--) if (self.steps[i][@"shot"]) return self.steps[i][@"shot"];
    return [RFStore shotsIn:self.record[@"id"]].lastObject;
}
- (NSMutableDictionary *)ifStep:(NSString *)found label:(NSString *)label {
    CGSize scr = [self screen];
    double w = 120 / scr.width, h = 120 / scr.height;
    NSMutableDictionary *st = [@{@"type": @"if", @"name": @"", @"delay": @0.5, @"rect": @[@(0.5 - w / 2), @(0.5 - h / 2), @(w), @(h)],
                                 @"search": @YES, @"threshold": @0.9, @"timeout": @3, @"max": @0,
                                 @"found": [@{@"do": found} mutableCopy], @"missing": [@{@"do": @"next"} mutableCopy]} mutableCopy];
    if (label) st[@"found"][@"label"] = label;
    NSString *shot = [self lastShot];
    if (shot) st[@"shot"] = shot;
    return st;
}

#pragma mark presets
- (NSArray<NSDictionary *> *)presetList {
    return @[
        @{@"t": @"Tap", @"d": @"Place it on a screenshot", @"i": @"hand.tap.fill", @"c": @0x1F7AE0},
        @{@"t": @"If image: tap it", @"d": @"Find it anywhere, 90%, wait 3 s", @"i": @"eye.fill", @"c": @0x6A4CFF},
        @{@"t": @"If image: go to…", @"d": @"Jump to a label when it's found", @"i": @"eye.fill", @"c": @0x6A4CFF},
        @{@"t": @"Wait 0.5 s", @"d": @"Pause", @"i": @"pause.fill", @"c": @0xF5A623},
        @{@"t": @"Repeat ×5", @"d": @"Loop around the selected step", @"i": @"repeat", @"c": @0xF5A623},
        @{@"t": @"Repeat while image shown", @"d": @"Loop back while it's on screen", @"i": @"repeat.circle.fill", @"c": @0xF5A623},
        @{@"t": @"Label", @"d": @"A place to jump to", @"i": @"flag.fill", @"c": @0x2FB66A},
        @{@"t": @"Go to", @"d": @"Jump to a label", @"i": @"arrow.uturn.up", @"c": @0xF5A623},
        @{@"t": @"Stop", @"d": @"End the replay here", @"i": @"stop.fill", @"c": @0xE5484D},
    ];
}
- (void)insert:(NSArray<NSMutableDictionary *> *)newSteps at:(NSInteger)at {
    [self change:^{
        NSInteger i = at;
        for (NSMutableDictionary *s in newSteps) [self.steps insertObject:s atIndex:i++];
        self.selected = i - 1;
    }];
    [self.list scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:self.selected inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
}
- (void)applyPreset:(NSInteger)p {
    NSInteger at = self.selected >= 0 ? self.selected + 1 : (NSInteger)self.steps.count;
    switch (p) {
        case 0: {
            NSMutableDictionary *st = [@{@"type": @"touch", @"name": @"", @"delay": @1.0,
                                         @"points": [@[@[@0, @0.5, @0.5], @[@0.08, @0.5, @0.5]] mutableCopy]} mutableCopy];
            NSString *shot = [self lastShot];
            if (shot) st[@"shot"] = shot;
            [self insert:@[st] at:at];
            break;
        }
        case 1: [self insert:@[[self ifStep:@"tap" label:nil]] at:at]; break;
        case 2: [self insert:@[[self ifStep:@"goto" label:LabelsOf(self.steps).firstObject]] at:at]; break;
        case 3: [self insert:@[[@{@"type": @"wait", @"name": @"", @"delay": @0, @"seconds": @0.5} mutableCopy]] at:at]; break;
        case 4: {   // label before the selected step, go to (5x) after it
            NSString *l = [self uniqueLabel:@"Loop"];
            NSMutableDictionary *lab = [@{@"type": @"label", @"name": l, @"delay": @0} mutableCopy];
            NSMutableDictionary *go = [@{@"type": @"goto", @"name": @"", @"delay": @0, @"label": l, @"max": @4} mutableCopy];   // 1 run + 4 jumps = 5
            if (self.selected >= 0) {
                [self change:^{
                    [self.steps insertObject:lab atIndex:self.selected];
                    [self.steps insertObject:go atIndex:self.selected + 2];
                    self.selected += 2;
                }];
            } else [self insert:@[lab, go] at:at];
            break;
        }
        case 5: {
            NSString *l = [self uniqueLabel:@"Loop"];
            NSMutableDictionary *lab = [@{@"type": @"label", @"name": l, @"delay": @0} mutableCopy];
            NSMutableDictionary *chk = [self ifStep:@"goto" label:l];
            chk[@"timeout"] = @1;
            if (self.selected >= 0) {
                [self change:^{
                    [self.steps insertObject:lab atIndex:self.selected];
                    [self.steps insertObject:chk atIndex:self.selected + 2];
                    self.selected += 2;
                }];
            } else [self insert:@[lab, chk] at:at];
            break;
        }
        case 6: [self insert:@[[@{@"type": @"label", @"name": [self uniqueLabel:@"Label"], @"delay": @0} mutableCopy]] at:at]; break;
        case 7: [self insert:@[[@{@"type": @"goto", @"name": @"", @"delay": @0, @"label": LabelsOf(self.steps).firstObject ?: @"", @"max": @0} mutableCopy]] at:at]; break;
        case 8: [self insert:@[[@{@"type": @"stop", @"name": @"", @"delay": @0} mutableCopy]] at:at]; break;
    }
}

#pragma mark table
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    return t == self.presets ? (NSInteger)[self presetList].count : (NSInteger)self.steps.count + 1;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (t == self.presets) {
        RFPresetCell *c = [t dequeueReusableCellWithIdentifier:@"preset" forIndexPath:ip];
        NSDictionary *p = [self presetList][ip.row];
        c.textLabel.text = p[@"t"];
        c.detailTextLabel.text = p[@"d"];
        UIImageSymbolConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightBold];
        c.imageView.image = [[UIImage systemImageNamed:p[@"i"] withConfiguration:cfg] imageWithTintColor:Hex([p[@"c"] unsignedIntValue]) renderingMode:UIImageRenderingModeAlwaysOriginal];
        return c;
    }
    RFStepCard *c = [t dequeueReusableCellWithIdentifier:@"step" forIndexPath:ip];
    if (ip.row == (NSInteger)self.steps.count) {   // the "+" row
        c.number.text = @"";
        c.iconBg.backgroundColor = UIColor.clearColor;
        c.icon.image = [UIImage systemImageNamed:@"plus" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightBold]];
        c.icon.tintColor = Hex(0xF5A623);
        c.title.text = @"Add step";
        c.detail.text = @"Or tap a preset →";
        c.jump.text = @""; c.badge.image = nil;
        c.card.layer.borderColor = UIColor.clearColor.CGColor;
        c.card.alpha = 1;
        return c;
    }
    NSDictionary *s = self.steps[ip.row];
    BOOL off = [s[@"off"] boolValue];
    NSString *type = s[@"type"] ?: @"touch";
    NSMutableAttributedString *num = [[NSMutableAttributedString alloc] initWithString:[NSString stringWithFormat:@"%ld.", (long)ip.row + 1]];
    if (off) [num addAttribute:NSStrikethroughStyleAttributeName value:@(NSUnderlineStyleSingle) range:NSMakeRange(0, num.length)];
    c.number.attributedText = num;
    c.iconBg.backgroundColor = StepColor(s);
    c.iconBg.layer.cornerRadius = [type isEqualToString:@"if"] || [type isEqualToString:@"wait"] ? 6 : 17;
    c.icon.tintColor = UIColor.whiteColor;
    c.icon.image = [UIImage systemImageNamed:StepSymbol(s) withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightBold]];
    c.title.text = [s[@"name"] length] ? s[@"name"] : [RFStore kindOf:s];
    c.detail.text = [self describe:s];
    // badges: waits for an image / has a screenshot
    BOOL waits = [type isEqualToString:@"touch"] && [s[@"cond"][@"on"] boolValue];
    c.badge.image = waits ? [[UIImage systemImageNamed:@"eye.circle.fill"] imageWithTintColor:Hex(0xFFD60A) renderingMode:UIImageRenderingModeAlwaysOriginal] : nil;
    // jump badge: "→ 4" (go to step 4), "↑ 2 ×5"
    NSString *jump = @"";
    UIColor *jc = Hex(0xF5A623);
    for (NSValue *v in JumpsOf(self.steps)) {
        RFJump j; [v getValue:&j];
        if (j.from != ip.row) continue;
        NSInteger max = [s[@"max"] integerValue];
        jump = [NSString stringWithFormat:@"%@ %ld%@", j.to < j.from ? @"↑" : @"↓", (long)j.to + 1, max ? [NSString stringWithFormat:@" ×%ld", (long)max + 1] : @""];
        if (j.kind) jc = Hex(0xE5484D);
        break;
    }
    if ([type isEqualToString:@"stop"]) { jump = @"END"; jc = Hex(0xE5484D); }
    c.jump.text = jump;
    c.jump.textColor = UIColor.blackColor;
    c.jump.backgroundColor = jump.length ? jc : UIColor.clearColor;
    c.card.layer.borderColor = ip.row == self.selected ? Hex(0x4DA3FF).CGColor : UIColor.clearColor.CGColor;
    c.card.alpha = off ? 0.4 : 1;
    [c setNeedsLayout];
    return c;
}
- (NSString *)describe:(NSDictionary *)s {
    NSString *type = s[@"type"];
    NSMutableArray *parts = [NSMutableArray array];
    if ([s[@"delay"] doubleValue] > 0) [parts addObject:[@"after " stringByAppendingString:Secs([s[@"delay"] doubleValue])]];
    if ([type isEqualToString:@"touch"]) {
        if ([s[@"name"] length]) [parts insertObject:[RFStore kindOf:s] atIndex:0];
        if ([s[@"cond"][@"on"] boolValue]) [parts addObject:[NSString stringWithFormat:@"image %.0f%%", [s[@"cond"][@"threshold"] doubleValue] * 100]];
    } else if ([type isEqualToString:@"if"]) {
        NSString *(^say)(NSDictionary *) = ^NSString *(NSDictionary *b) {
            NSString *d = b[@"do"] ?: @"next";
            if ([d isEqualToString:@"tap"]) return @"tap";
            if ([d isEqualToString:@"goto"]) return [NSString stringWithFormat:@"→ %@", b[@"label"] ?: @"?"];
            if ([d isEqualToString:@"stop"]) return @"stop";
            return @"next";
        };
        [parts addObject:[NSString stringWithFormat:@"%.0f%% · found: %@ · else: %@", ([s[@"threshold"] doubleValue] ?: 0.9) * 100, say(s[@"found"]), say(s[@"missing"])]];
    } else if ([type isEqualToString:@"goto"]) [parts addObject:[NSString stringWithFormat:@"→ %@", s[@"label"] ?: @"?"]];
    else if ([type isEqualToString:@"wait"]) [parts addObject:Secs([s[@"seconds"] doubleValue])];
    else if ([type isEqualToString:@"screen"]) [parts addObject:@"tap to turn into a step"];
    else if ([type isEqualToString:@"label"]) [parts addObject:@"jump target"];
    if ([s[@"off"] boolValue]) [parts addObject:@"off"];
    return [parts componentsJoinedByString:@" · "];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (t == self.presets) { [self applyPreset:ip.row]; return; }
    if (ip.row == (NSInteger)self.steps.count) { [self addMenu]; return; }
    if (self.selected == ip.row) { [self openStep:ip.row]; return; }   // second tap edits
    self.selected = ip.row;
    [self reload];
}
- (void)openStep:(NSInteger)i {
    RFStepController *sc = [RFStepController new];
    sc.record = self.record;
    sc.steps = self.steps;
    sc.index = i;
    [self snapshot];
    [self.navigationController pushViewController:sc animated:YES];
}
- (void)addMenu {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Add Step" message:@"New steps go after the selected one (blue outline)." preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *list = [self presetList];
    for (NSUInteger i = 0; i < list.count; i++)
        [a addAction:[UIAlertAction actionWithTitle:list[i][@"t"] style:UIAlertActionStyleDefault handler:^(UIAlertAction *x) { [self applyPreset:i]; }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    a.popoverPresentationController.sourceView = self.list;
    [self presentViewController:a animated:YES completion:nil];
}
- (UIContextMenuConfiguration *)tableView:(UITableView *)t contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)ip point:(CGPoint)pt {
    if (t != self.list || ip.row >= (NSInteger)self.steps.count) return nil;
    NSInteger i = ip.row;
    __weak typeof(self) ws = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil previewProvider:nil actionProvider:^UIMenu *(NSArray *s) {
        BOOL off = [ws.steps[i][@"off"] boolValue];
        UIAction *edit = [UIAction actionWithTitle:@"Edit" image:[UIImage systemImageNamed:@"pencil"] identifier:nil handler:^(UIAction *a) { [ws openStep:i]; }];
        UIAction *toggle = [UIAction actionWithTitle:off ? @"Turn On" : @"Turn Off" image:[UIImage systemImageNamed:off ? @"checkmark.circle" : @"nosign"] identifier:nil handler:^(UIAction *a) {
            [ws change:^{ ws.steps[i][@"off"] = @(!off); }];
        }];
        UIAction *dup = [UIAction actionWithTitle:@"Duplicate" image:[UIImage systemImageNamed:@"plus.square.on.square"] identifier:nil handler:^(UIAction *a) {
            [ws change:^{
                NSData *d = [NSJSONSerialization dataWithJSONObject:ws.steps[i] options:0 error:nil];
                [ws.steps insertObject:[NSJSONSerialization JSONObjectWithData:d options:NSJSONReadingMutableContainers error:nil] atIndex:i + 1];
                ws.selected = i + 1;
            }];
        }];
        UIAction *up = [UIAction actionWithTitle:@"Move Up" image:[UIImage systemImageNamed:@"arrow.up"] identifier:nil handler:^(UIAction *a) {
            if (i == 0) return;
            [ws change:^{ [ws.steps exchangeObjectAtIndex:i withObjectAtIndex:i - 1]; ws.selected = i - 1; }];
        }];
        UIAction *down = [UIAction actionWithTitle:@"Move Down" image:[UIImage systemImageNamed:@"arrow.down"] identifier:nil handler:^(UIAction *a) {
            if (i + 1 >= (NSInteger)ws.steps.count) return;
            [ws change:^{ [ws.steps exchangeObjectAtIndex:i withObjectAtIndex:i + 1]; ws.selected = i + 1; }];
        }];
        UIAction *del = [UIAction actionWithTitle:@"Delete" image:[UIImage systemImageNamed:@"trash"] identifier:nil handler:^(UIAction *a) {
            [ws change:^{ [ws.steps removeObjectAtIndex:i]; ws.selected = MIN(ws.selected, (NSInteger)ws.steps.count - 1); }];
        }];
        del.attributes = UIMenuElementAttributesDestructive;
        return [UIMenu menuWithTitle:@"" children:@[edit, toggle, dup, up, down, del]];
    }];
}
// reorder: Edit mode (list button) or drag and drop
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)ip { return t == self.list && ip.row < (NSInteger)self.steps.count; }
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)ip { return t == self.list && ip.row < (NSInteger)self.steps.count; }
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)ip { return UITableViewCellEditingStyleNone; }
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)ip { return NO; }
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to {
    return to.row >= (NSInteger)self.steps.count ? [NSIndexPath indexPathForRow:(NSInteger)self.steps.count - 1 inSection:0] : to;
}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to {
    [self snapshot];
    id s = self.steps[from.row];
    [self.steps removeObjectAtIndex:from.row];
    [self.steps insertObject:s atIndex:to.row];
    self.selected = to.row;
    self.record[@"steps"] = self.steps;
    [RFStore saveRecord:self.record];
    dispatch_async(dispatch_get_main_queue(), ^{ [self reload]; });
}
- (NSArray<UIDragItem *> *)tableView:(UITableView *)t itemsForBeginningDragSession:(id<UIDragSession>)session atIndexPath:(NSIndexPath *)ip {
    if (t != self.list || ip.row >= (NSInteger)self.steps.count) return @[];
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

    RFSection *timing = [self section:@"Pauses" footer:@"Makes the waits before all steps shorter or longer."];
    [self add:ButtonCell(@"Halve Pauses (÷2)", NO) to:timing tap:^{ [ws scaleWaits:0.5]; }];
    [self add:ButtonCell(@"Double Pauses (×2)", NO) to:timing tap:^{ [ws scaleWaits:2]; }];

    RFSection *list = [self section:@"Script" footer:@"Taps, swipes, image checks, labels, loops and waits, run one after the other."];
    self.stepsSection = -1;
    UITableViewCell *sc = ValueCell(@"Edit Script", [NSString stringWithFormat:@"%lu steps · %@", (unsigned long)self.steps.count, Secs([RFStore lengthOf:@{@"steps": self.steps}])], YES);
    sc.imageView.image = [UIImage systemImageNamed:@"list.bullet.rectangle.portrait"];
    [self add:sc to:list tap:^{
        RFScriptEditor *e = [RFScriptEditor new];
        e.record = ws.record;
        e.steps = ws.steps;
        [ws.navigationController pushViewController:e animated:YES];
    }];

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
    if (s == 0) return 1;
    s--;
    return self.apps.count ? (NSInteger)self.byApp[self.apps[s]].count : 0;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s > 0 && self.apps.count ? [RFStore nameFor:self.apps[s - 1]] : nil; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s {
    if (s == 0) return @"The floating console over your apps. It's turned on each time you open Reflex. You can also add the Reflex toggle in Settings → Control Center.";
    if (self.apps.count) return nil;
    return @"No records yet.\n\nOpen any app and use the floating console: tap ● on its lower button to record your touches, tap it again to stop. "
            "Tap ▶ to replay. Tap or flick the upper button to choose a record (past New Recording comes 📷 Screenshot), double-tap it to switch pages, "
            "hold it to edit the record here. Drag the lower button to move the console.\n\n"
            "Or tap + to build a script from steps: taps, image checks (\"if this is on screen, tap it or go to…\"), labels, go to, waits.";
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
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
