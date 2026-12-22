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

#pragma mark - Touch editor

// Shows the screen saved when the touch started, with its path and the image box.
@interface RFPreview : UIView
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) CAShapeLayer *path, *box;
@property (nonatomic, strong) NSDictionary *stroke;
@property (nonatomic) CGSize screen;   // points, portrait
@property (nonatomic, copy) void (^moved)(double dx, double dy, BOOL done);
@end

@implementation RFPreview {
    CGPoint _panStart;
}
- (instancetype)initWithFrame:(CGRect)f {
    if ((self = [super initWithFrame:f])) {
        self.backgroundColor = UIColor.secondarySystemBackgroundColor;
        self.layer.cornerRadius = 14;
        self.clipsToBounds = YES;
        self.imageView = [UIImageView new];
        self.imageView.contentMode = UIViewContentModeScaleToFill;
        [self addSubview:self.imageView];
        self.box = [CAShapeLayer layer];
        self.box.fillColor = [UIColor colorWithRed:1 green:0.8 blue:0 alpha:0.15].CGColor;
        self.box.strokeColor = UIColor.systemYellowColor.CGColor;
        self.box.lineWidth = 2;
        self.box.lineDashPattern = @[@5, @3];
        [self.layer addSublayer:self.box];
        self.path = [CAShapeLayer layer];
        self.path.fillColor = [RFTint() colorWithAlphaComponent:0.35].CGColor;
        self.path.strokeColor = RFTint().CGColor;
        self.path.lineWidth = 4;
        self.path.lineCap = kCALineCapRound;
        self.path.lineJoin = kCALineJoinRound;
        [self.layer addSublayer:self.path];
        [self addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    }
    return self;
}
- (CGRect)screenFrame {
    // the screen's aspect ratio, fitted in the view
    CGSize b = self.bounds.size;
    double ar = self.screen.width > 0 ? self.screen.width / self.screen.height : 9.0 / 19.5;
    double h = b.height, w = h * ar;
    if (w > b.width) { w = b.width; h = w / ar; }
    return CGRectMake((b.width - w) / 2, (b.height - h) / 2, w, h);
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect sf = [self screenFrame];
    self.imageView.frame = sf;
    UIBezierPath *p = [UIBezierPath bezierPath];
    NSArray *pts = self.stroke[@"points"];
    for (NSUInteger i = 0; i < pts.count; i++) {
        CGPoint q = CGPointMake(sf.origin.x + [pts[i][1] doubleValue] * sf.size.width, sf.origin.y + [pts[i][2] doubleValue] * sf.size.height);
        if (i == 0) { [p moveToPoint:q]; [p appendPath:[UIBezierPath bezierPathWithArcCenter:q radius:9 startAngle:0 endAngle:2 * M_PI clockwise:YES]]; [p moveToPoint:q]; }
        else [p addLineToPoint:q];
    }
    self.path.path = p.CGPath;
    NSDictionary *cond = self.stroke[@"cond"];
    NSArray *r = cond[@"rect"];
    if (r.count == 4) {
        CGRect rr = CGRectMake(sf.origin.x + [r[0] doubleValue] * sf.size.width, sf.origin.y + [r[1] doubleValue] * sf.size.height,
                               [r[2] doubleValue] * sf.size.width, [r[3] doubleValue] * sf.size.height);
        self.box.path = [UIBezierPath bezierPathWithRect:rr].CGPath;
        self.box.opacity = [cond[@"on"] boolValue] ? 1 : 0.35;
    } else self.box.path = nil;
}
- (void)pan:(UIPanGestureRecognizer *)g {
    CGRect sf = [self screenFrame];
    CGPoint t = [g translationInView:self];
    if (g.state == UIGestureRecognizerStateBegan) _panStart = t;
    if (self.moved && sf.size.width > 0)
        self.moved((t.x - _panStart.x) / sf.size.width, (t.y - _panStart.y) / sf.size.height,
                   g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled);
}
@end

@interface RFStrokeController : RFFormController
@property (nonatomic, strong) NSMutableDictionary *record;
@property (nonatomic) NSInteger index;
@property (nonatomic, strong) RFPreview *preview;
@property (nonatomic, copy) NSArray *pointsAtPanStart;
@property (nonatomic, copy) NSArray *rectAtPanStart;
@end

@implementation RFStrokeController
- (NSMutableDictionary *)stroke { return self.record[@"strokes"][self.index]; }
- (CGSize)screen {
    NSArray *s = self.record[@"screen"];
    return s.count == 2 ? CGSizeMake([s[0] doubleValue], [s[1] doubleValue]) : UIScreen.mainScreen.bounds.size;
}
- (void)save { [RFStore saveRecord:self.record]; }
- (void)viewDidLoad {
    self.title = [NSString stringWithFormat:@"Touch %ld", (long)self.index + 1];
    self.preview = [[RFPreview alloc] initWithFrame:CGRectMake(0, 0, 320, 380)];
    self.preview.screen = [self screen];
    NSString *shot = self.stroke[@"shot"];
    if (shot) self.preview.imageView.image = [UIImage imageWithContentsOfFile:[[RFStore dirFor:self.record[@"id"]] stringByAppendingPathComponent:shot]];
    __weak typeof(self) ws = self;
    self.preview.moved = ^(double dx, double dy, BOOL done) { [ws movedBy:dx :dy done:done]; };
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 396)];
    self.preview.frame = CGRectMake(16, 12, 288, 380);
    self.preview.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.preview];
    self.tableView.tableHeaderView = header;
    [super viewDidLoad];
    [self refreshPreview];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *h = self.tableView.tableHeaderView;
    CGFloat w = self.tableView.bounds.size.width;
    if (fabs(h.frame.size.width - w) > 1) {
        h.frame = CGRectMake(0, 0, w, 396);
        self.preview.frame = CGRectMake(16, 12, w - 32, 380);
        self.tableView.tableHeaderView = h;
    }
}
- (void)refreshPreview {
    self.preview.stroke = self.stroke;
    [self.preview setNeedsLayout];
}
- (void)movedBy:(double)dx :(double)dy done:(BOOL)done {
    NSMutableDictionary *s = self.stroke;
    if (!self.pointsAtPanStart) {
        self.pointsAtPanStart = [s[@"points"] copy];
        self.rectAtPanStart = [s[@"cond"][@"rect"] copy];
    }
    NSMutableArray *pts = [NSMutableArray array];
    for (NSArray *p in self.pointsAtPanStart)
        [pts addObject:@[p[0], @(MIN(1, MAX(0, [p[1] doubleValue] + dx))), @(MIN(1, MAX(0, [p[2] doubleValue] + dy)))]];
    s[@"points"] = pts;
    if (self.rectAtPanStart.count == 4) {
        NSArray *r = self.rectAtPanStart;
        s[@"cond"][@"rect"] = @[@(MIN(1, MAX(0, [r[0] doubleValue] + dx))), @(MIN(1, MAX(0, [r[1] doubleValue] + dy))), r[2], r[3]];
    }
    [self refreshPreview];
    if (done) {
        self.pointsAtPanStart = nil;
        self.rectAtPanStart = nil;
        [self save];
        [self rebuild];
    }
}
// image box of `size` points, centred where the finger went down
- (void)setBoxSize:(double)size {
    NSMutableDictionary *s = self.stroke;
    NSArray *p0 = [s[@"points"] firstObject];
    if (!p0) return;
    CGSize scr = [self screen];
    double w = size / scr.width, h = size / scr.height;
    double x = MIN(MAX(0, [p0[1] doubleValue] - w / 2), 1 - w), y = MIN(MAX(0, [p0[2] doubleValue] - h / 2), 1 - h);
    s[@"cond"][@"rect"] = @[@(x), @(y), @(w), @(h)];
}
- (double)boxSize {
    NSArray *r = self.stroke[@"cond"][@"rect"];
    return r.count == 4 ? [r[2] doubleValue] * [self screen].width : 90;
}

- (void)build {
    NSMutableDictionary *s = self.stroke;
    __weak typeof(self) ws = self;
    NSString *kind = [RFStore kindOf:s];
    RFSection *info = [self section:nil footer:@"Drag on the picture to move this touch."];
    [self add:ValueCell(@"Type", [NSString stringWithFormat:@"%@ · %@", kind, Secs([RFStore durationOf:s])], NO) to:info tap:nil];
    [self add:StepperCell(@"Starts at", [s[@"start"] doubleValue], 0, 3600, 0.1, ^NSString *(double v) { return Secs(v); }, ^(double v) {
        ws.stroke[@"start"] = @(round(v * 1000) / 1000);
        [ws save];
    }) to:info tap:nil];

    NSString *shotPath = s[@"shot"] ? [[RFStore dirFor:self.record[@"id"]] stringByAppendingPathComponent:s[@"shot"]] : nil;
    if (!shotPath || ![NSFileManager.defaultManager fileExistsAtPath:shotPath]) {
        [self section:@"Image" footer:@"No screen was saved for this touch, so it can't wait for an image. Make sure Settings → Save Screens While Recording is on and record again."];
    } else {
        if (![s[@"cond"] isKindOfClass:NSMutableDictionary.class])
            s[@"cond"] = [@{@"on": @NO, @"search": @NO, @"threshold": @0.9, @"timeout": @5, @"tapFound": @YES, @"fail": @(RFFailStop)} mutableCopy];
        if (![s[@"cond"][@"rect"] isKindOfClass:NSArray.class]) [self setBoxSize:90];
        NSMutableDictionary *c = s[@"cond"];
        BOOL on = [c[@"on"] boolValue];
        RFSection *img = [self section:@"Image" footer:on ?
            @"Before this touch, Reflex waits until the screen shows what's in the yellow box. \"Anywhere\" also finds it if it moved, and the touch follows it." :
            @"Wait until the screen shows what's in the yellow box before touching, like FRep's image match."];
        [self add:SwitchCell(@"Wait for Image", on, ^(BOOL v) { c[@"on"] = @(v); [ws save]; [ws rebuild]; [ws refreshPreview]; }) to:img tap:nil];
        if (on) {
            [self add:SliderCell(@"Box Size", [self boxSize], 30, 300, ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f pt", v]; }, ^(double v) {
                [ws setBoxSize:v]; [ws refreshPreview]; [ws save];
            }) to:img tap:nil];
            [self add:SegmentCell(@[@"Same Place", @"Anywhere"], [c[@"search"] boolValue] ? 1 : 0, ^(NSInteger i) {
                c[@"search"] = @(i == 1); [ws save]; [ws rebuild];
            }) to:img tap:nil];
            [self add:SliderCell(@"Similarity", [c[@"threshold"] doubleValue] * 100, 50, 100, ^NSString *(double v) { return [NSString stringWithFormat:@"%.0f%%", v]; }, ^(double v) {
                c[@"threshold"] = @(round(v) / 100.0); [ws save];
            }) to:img tap:nil];
            [self add:StepperCell(@"Wait Up To", [c[@"timeout"] doubleValue], 0, 120, 1, ^NSString *(double v) { return v == 0 ? @"Check once" : [NSString stringWithFormat:@"%.0f s", v]; }, ^(double v) {
                c[@"timeout"] = @(v); [ws save];
            }) to:img tap:nil];
            if ([c[@"search"] boolValue])
                [self add:SwitchCell(@"Touch Where Found", [c[@"tapFound"] boolValue], ^(BOOL v) { c[@"tapFound"] = @(v); [ws save]; }) to:img tap:nil];
            RFSection *fail = [self section:@"If Not Found" footer:@"Stop ends the replay. Skip leaves out this touch. Continue touches anyway."];
            [self add:SegmentCell(@[@"Stop", @"Skip", @"Continue"], [c[@"fail"] integerValue], ^(NSInteger i) { c[@"fail"] = @(i); [ws save]; }) to:fail tap:nil];
        }
    }

    RFSection *del = [self section:nil footer:nil];
    [self add:ButtonCell(@"Delete This Touch", YES) to:del tap:^{
        [ws.record[@"strokes"] removeObjectAtIndex:ws.index];
        [ws save];
        [ws.navigationController popViewControllerAnimated:YES];
    }];
}
@end

#pragma mark - Record editor

@interface RFRecordController : RFFormController
@property (nonatomic, strong) NSMutableDictionary *record;
@end

@implementation RFRecordController
- (void)save { [RFStore saveRecord:self.record]; }
- (void)viewDidLoad {
    self.title = self.record[@"label"];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    [super viewDidLoad];
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSMutableDictionary *fresh = [RFStore recordWithID:self.record[@"id"]];
    if (fresh) self.record = fresh;
    [self rebuild];
}

// FRep's "Adjust Interval": multiply the pauses between touches (touches keep their length)
- (void)scaleWaits:(double)f {
    NSMutableArray *strokes = self.record[@"strokes"];
    NSArray *sorted = [strokes sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [a[@"start"] compare:b[@"start"]]; }];
    double prevOldEnd = 0, prevNewEnd = 0, prevOldStart = 0, prevNewStart = 0;
    BOOL first = YES;
    for (NSMutableDictionary *s in sorted) {
        double oldStart = [s[@"start"] doubleValue], dur = [RFStore durationOf:s];
        double newStart;
        if (first) newStart = oldStart * f;
        else if (oldStart >= prevOldEnd) newStart = prevNewEnd + (oldStart - prevOldEnd) * f;   // a pause after the previous touch
        else newStart = prevNewStart + (oldStart - prevOldStart);                              // overlapping (multi-finger): keep together
        s[@"start"] = @(round(newStart * 1000) / 1000);
        if (first || oldStart + dur >= prevOldEnd) { prevOldEnd = oldStart + dur; prevNewEnd = newStart + dur; }
        prevOldStart = oldStart; prevNewStart = newStart;
        first = NO;
    }
    [self save];
    [self rebuild];
}

- (void)build {
    NSMutableDictionary *r = self.record;
    __weak typeof(self) ws = self;

    RFSection *gen = [self section:nil footer:@"The label is shown on the console. \"All Apps\" shows this record in every app."];
    [self add:TextCell(@"Label", r[@"label"], ^(NSString *t) { ws.record[@"label"] = t.length ? t : @"Rec"; ws.title = ws.record[@"label"]; [ws save]; }) to:gen tap:nil];
    UITableViewCell *app = ValueCell(@"App", [RFStore nameFor:r[@"app"]], YES);
    [self add:app to:gen tap:^{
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

    RFSection *timing = [self section:@"Pauses" footer:@"Makes the pauses between touches shorter or longer. The touches themselves keep their length."];
    [self add:ButtonCell(@"Halve Pauses (÷2)", NO) to:timing tap:^{ [ws scaleWaits:0.5]; }];
    [self add:ButtonCell(@"Double Pauses (×2)", NO) to:timing tap:^{ [ws scaleWaits:2]; }];

    NSArray *strokes = r[@"strokes"];
    RFSection *list = [self section:[NSString stringWithFormat:@"Touches (%lu) · %@", (unsigned long)strokes.count, Secs([RFStore lengthOf:r])]
                             footer:@"Tap a touch to move it, change its time or make it wait for an image."];
    for (NSInteger i = 0; i < (NSInteger)strokes.count; i++) {
        NSDictionary *s = strokes[i];
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        UIListContentConfiguration *cfg = [UIListContentConfiguration subtitleCellConfiguration];
        BOOL img = [s[@"cond"][@"on"] boolValue];
        cfg.text = [NSString stringWithFormat:@"%ld. %@", (long)i + 1, [RFStore kindOf:s]];
        cfg.secondaryText = [NSString stringWithFormat:@"at %@ · %@%@", Secs([s[@"start"] doubleValue]), Secs([RFStore durationOf:s]), img ? @" · waits for image" : @""];
        cfg.secondaryTextProperties.color = UIColor.secondaryLabelColor;
        NSString *kind = [RFStore kindOf:s];
        cfg.image = [UIImage systemImageNamed:img ? @"photo" : [kind isEqualToString:@"Swipe"] ? @"hand.draw" : [kind isEqualToString:@"Long press"] ? @"hand.point.up" : @"hand.tap"];
        cfg.imageProperties.tintColor = img ? UIColor.systemOrangeColor : RFTint();
        c.contentConfiguration = cfg;
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        [self add:c to:list tap:^{
            RFStrokeController *sc = [RFStrokeController new];
            sc.record = ws.record;
            sc.index = i;
            [ws.navigationController pushViewController:sc animated:YES];
        }];
    }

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

- (UISwipeActionsConfiguration *)tableView:(UITableView *)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)ip {
    RFSection *s = self.sections[ip.section];
    if (![s.header hasPrefix:@"Touches"]) return nil;
    __weak typeof(self) ws = self;
    UIContextualAction *del = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Delete" handler:^(UIContextualAction *a, UIView *v, void (^done)(BOOL)) {
        [ws.record[@"strokes"] removeObjectAtIndex:ip.row];
        [ws save];
        [ws rebuild];
        done(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[del]];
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
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:self action:@selector(openSettings)];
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
    if (s == 0) return @"The floating console over your apps. It's turned on each time you open Reflex. You can also add the Reflex toggle to Control Center (needs CCSupport).";
    if (self.apps.count) return nil;
    return @"No records yet.\n\nOpen any app and use the floating console: tap ● on its lower button to record your touches, tap it again to stop. "
            "Tap ▶ to replay. Tap the upper button to choose a record, double-tap it to switch pages, hold it to edit the record here. "
            "Drag the lower button to move the console.";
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
    NSUInteger n = [r[@"strokes"] count], images = 0;
    for (NSDictionary *s in r[@"strokes"]) if ([s[@"cond"][@"on"] boolValue]) images++;
    NSMutableArray *parts = [NSMutableArray arrayWithObjects:RFPageName([r[@"page"] integerValue]),
                             [NSString stringWithFormat:@"%lu touches", (unsigned long)n], Secs([RFStore lengthOf:r]), nil];
    if (rep != 1) [parts addObject:rep == 0 ? @"∞" : [NSString stringWithFormat:@"%ld×", (long)rep]];
    if (images) [parts addObject:[NSString stringWithFormat:@"%lu images", (unsigned long)images]];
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
