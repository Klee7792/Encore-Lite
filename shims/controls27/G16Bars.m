#import "G16ControlPalette.h"

static char slotPaddingKey, barGroupsKey, tabKey, featherKey, actionKey, selectedKey, unselectedKey;

static void clearBar(UIView *bar) {
    for (UIView *v in bar.subviews) {
        if (G16Is(v, @"_UIBarBackground") || G16Is(v, @"UISearchBarBackground") ||
            G16Is(v, @"UITabBarBackgroundView"))
            G16HideBackground(v);
    }
}
// What iOS 27 lays between a bar and the content that scrolls under it: half of the page's own color,
// then a thin film of glass without any lens, and a hairline where it ends.
@interface ELG16Film : UIView
@property (nonatomic, weak) UIScrollView *content;
@property (nonatomic, readonly) BOOL over; // content lies under the bar
@end
@implementation ELG16Film {
    UIView *_color, *_line;
    ELG16Glass *_film;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame]))
        return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    _color = [UIView new];
    _line = [UIView new];
    _film = [[ELG16Glass alloc] initWithStyle:G16Clear];
    _film.kind = G16KindFilm;
    for (UIView *view in @[ _color, _film, _line ])
        [self addSubview:view];
    self.alpha = 0;
    return self;
}
- (void)dealloc {
    self.content = nil;
}
- (void)setContent:(UIScrollView *)content {
    UIScrollView *old = _content;
    if (old == content)
        return;
    [old removeObserver:self forKeyPath:@"contentOffset"];
    _content = content;
    [content addObserver:self forKeyPath:@"contentOffset" options:0 context:NULL];
    [self follow];
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    [self follow];
}
- (void)follow {
    UIScrollView *content = _content;
    // It appears over the first few points that move under the bar.
    CGFloat under = content ? content.contentOffset.y + content.adjustedContentInset.top : 0;
    CGFloat alpha = G16Clamp(under / 10, 0, 1);
    BOOL over = alpha > .5;
    if (fabs(self.alpha - alpha) > .001)
        self.alpha = alpha;
    if (over != _over) {
        _over = over;
        [self.superview setNeedsLayout]; // the buttons above change with it
    }
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (CGRectIsEmpty(b))
        return;
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *page = _content.backgroundColor;
    if (!page || CGColorGetAlpha([page resolvedColorWithTraitCollection:self.traitCollection].CGColor) < .5)
        page = UIColor.systemBackgroundColor;
    BOOL solid = UIAccessibilityIsReduceTransparencyEnabled();
    _color.frame = b;
    _color.backgroundColor = page;
    _color.alpha = solid ? 1 : (dark ? .6 : .5);
    _film.hidden = solid;
    [_film place:b radius:0 animate:NO];
    CGFloat hair = 1 / MAX(1, self.traitCollection.displayScale);
    _line.frame = CGRectMake(0, b.size.height - hair, b.size.width, hair);
    _line.backgroundColor = [UIColor colorWithWhite:dark ? 1 : 0 alpha:.1];
}
@end
static void feather(UIView *bar, UIScrollView *content) {
    ELG16Film *film = objc_getAssociatedObject(bar, &featherKey);
    if (!film) {
        film = [ELG16Film new];
        objc_setAssociatedObject(bar, &featherKey, film, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [bar insertSubview:film atIndex:0];
    }
    CGFloat above = MIN(64, MAX(0, [bar convertPoint:CGPointZero toView:bar.window].y));
    if ([bar.window.rootViewController.presentedViewController isKindOfClass:UINavigationController.class] && above > 70)
        above = 0;
    CGFloat height = MIN(bar.bounds.size.height, bar.bounds.size.height > 69 && bar.bounds.size.height < 71 ? 70 : 54);
    CGRect frame = CGRectMake(0, -above, bar.bounds.size.width, height + above);
    if (!CGRectEqualToRect(film.frame, frame))
        film.frame = frame;
    film.content = content;
}

static NSArray<UIControl *> *tabButtons(UITabBar *bar) {
    NSMutableArray *buttons = [NSMutableArray array];
    for (UIView *v in bar.subviews)
        if ([v isKindOfClass:UIControl.class] && !v.hidden &&
            (G16Is(v, @"UITabBarButton") || G16Is(v, @"_UITabBarButton")))
            [buttons addObject:v];
    [buttons sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        return a.center.x < b.center.x ? NSOrderedAscending
                                       : (a.center.x > b.center.x ? NSOrderedDescending : NSOrderedSame);
    }];
    return buttons;
}

static UIColor *tabInk(UITabBar *bar) {
    if (bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight &&
        !UIAccessibilityDarkerSystemColorsEnabled() &&
        bar.traitCollection.accessibilityContrast != UIAccessibilityContrastHigh)
        return [UIColor colorWithRed:16. / 255. green:15. / 255. blue:16. / 255. alpha:1];
    return [UIColor.labelColor resolvedColorWithTraitCollection:bar.traitCollection];
}
static void normalTabTracking(UILabel *label, CGFloat width, BOOL dense) {
    NSAttributedString *source = label.attributedText;
    if (!source.length || label.font.pointSize != G16_TAB_TITLE_SIZE ||
        UIContentSizeCategoryIsAccessibilityCategory(label.traitCollection.preferredContentSizeCategory))
        return;
    NSNumber *kern = [source attribute:NSKernAttributeName atIndex:0 effectiveRange:NULL];
    CGFloat target = dense ? G16_PHONE_DENSE_TITLE_TRACKING : G16_PHONE_TITLE_TRACKING;
    // Do not expand a compressed title past the slot or override positive tracking.
    if (kern.doubleValue > 0 || fabs(kern.doubleValue - target) < 0.0001 ||
        [label.text sizeWithAttributes:@{NSFontAttributeName : label.font}].width > width - 4)
        return;
    NSMutableAttributedString *full = [source mutableCopy];
    [full addAttribute:NSKernAttributeName value:@(target) range:NSMakeRange(0, source.length)];
    label.attributedText = full;
}

UIView *G16TabArtworkView(UIControl *button);
// A phone on its side: bars keep their 44 point buttons, six points into the space beside the display's sensors,
// and the tabs share one short capsule with symbols beside their titles.
static BOOL sideways(UIView *bar) {
    UITraitCollection *traits = bar.traitCollection;
    return traits.userInterfaceIdiom == UIUserInterfaceIdiomPhone && traits.verticalSizeClass == UIUserInterfaceSizeClassCompact &&
           bar.window && bar.window.bounds.size.width > bar.window.bounds.size.height &&
           !UIContentSizeCategoryIsAccessibilityCategory(traits.preferredContentSizeCategory);
}
static CGFloat sidewaysText(UILabel *label, CGFloat scale) {
    UIFont *font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]; // the wider, selected weight
    return [label isKindOfClass:UILabel.class] && label.text.length
               ? ceil([label.text sizeWithAttributes:@{NSFontAttributeName : font}].width * scale) / scale
               : 0;
}
static CGFloat sidewaysWidth(UIControl *button, CGFloat scale) {
    UIView *image = G16Ivar(button, "_imageView");
    CGFloat text = sidewaysText((id)G16Ivar(button, "_label"), scale);
    return 6 + image.bounds.size.width + (text ? 8 + text + 10 : 6);
}
static void tabButton(UIControl *button) {
    if (![button.superview isKindOfClass:UITabBar.class])
        return;
    UITabBar *bar = (UITabBar *)button.superview;
    BOOL wide = sideways(bar);
    if (!G16Current(bar) || G16Current(bar).hidden ||
        (!wide && (bar.bounds.size.width >= 600 || button.bounds.size.height < 44 ||
                   bar.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact))) {
        G16TabArtwork(button, nil, nil, CGPointZero, nil);
        return;
    }
    UIView *image = G16Ivar(button, "_imageView");
    UILabel *label = (UILabel *)G16Ivar(button, "_label");
    if (![label isKindOfClass:UILabel.class] || !image || ![image isDescendantOfView:button] ||
        ![label isDescendantOfView:button]) {
        G16TabArtwork(button, nil, nil, CGPointZero, nil);
        return;
    }
    if (image.superview != button && [image.superview.superview isKindOfClass:UIVisualEffectView.class]) {
        UIVisualEffectView *vibrancy = (UIVisualEffectView *)image.superview.superview;
        if ([vibrancy.effect isKindOfClass:UIVibrancyEffect.class])
            vibrancy.effect = nil;
    }
    CGFloat w = button.bounds.size.width, h = button.bounds.size.height;
    BOOL title = label.text.length > 0 && !label.hidden;
    CGFloat mid = w / 2;
    BOOL mobile = bar.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
    BOOL selected = [objc_getAssociatedObject(button, &selectedKey) boolValue];
    CGFloat offset = (G16_TAB_HEIGHT - h) * 0.5;
    CGPoint center = CGPointMake(mid, title ? G16_PHONE_TAB_ICON_Y - offset : h * 0.5);
    // Account for the transparent optical margins on older template images.
    CGPoint nativeCenter = center;
    if (title)
        nativeCenter.y = MIN(center.y, G16_PHONE_TAB_TITLE_Y - offset - 6 - image.bounds.size.height / 2);
    if (mobile && title) {
        CGFloat scale = MAX(1, bar.traitCollection.displayScale);
        nativeCenter.y =
            round((G16_PHONE_TAB_ICON_Y - offset - 0.5 - image.bounds.size.height / 2) * scale) / scale +
            image.bounds.size.height / 2;
    }
    if (wide)
        nativeCenter = CGPointMake(6 + image.bounds.size.width / 2, h / 2 + 1. / 3);
    CGPoint converted = [button convertPoint:nativeCenter toView:image.superview];
    if (!CGPointEqualToPoint(image.center, converted))
        image.center = converted;
    if (title && wide) {
        CGFloat scale = MAX(1, bar.traitCollection.displayScale), text = sidewaysText(label, scale);
        UIFont *font = [UIFont systemFontOfSize:12 weight:selected ? UIFontWeightSemibold : UIFontWeightRegular];
        if (![label.font isEqual:font])
            label.font = font;
        label.textAlignment = NSTextAlignmentNatural;
        CGRect place = [button convertRect:CGRectMake(6 + image.bounds.size.width + 8, 11, text, 43. / 3) toView:label.superview];
        if (!CGRectEqualToRect(label.frame, place))
            label.frame = place;
    } else if (title) {
        CGFloat adjust = !mobile && w > 64 && bar.bounds.size.width == G16_PHONE_REFERENCE_WIDTH
                             ? G16_PHONE_LENS_OFFSET
                             : 0;
        label.textAlignment = NSTextAlignmentCenter;
        if (!UIContentSizeCategoryIsAccessibilityCategory(bar.traitCollection.preferredContentSizeCategory)) {
            UIFont *font =
                [UIFont systemFontOfSize:G16_TAB_TITLE_SIZE
                                  weight:mobile && selected ? UIFontWeightSemibold : UIFontWeightMedium];
            if ((mobile || label.font.pointSize != G16_TAB_TITLE_SIZE) && ![label.font isEqual:font])
                label.font = font;
        }
        CGFloat line = mobile ? 12 : 14;
        CGFloat width = w;
        if (mobile &&
            !UIContentSizeCategoryIsAccessibilityCategory(bar.traitCollection.preferredContentSizeCategory)) {
            CGFloat scale = MAX(1, bar.traitCollection.displayScale);
            CGFloat text = [label.text sizeWithAttributes:@{NSFontAttributeName : label.font}].width;
            width = MIN(w, ceil(text * scale) / scale);
            // The title is registered to the pixel grid of the overlapping
            // lens slots. The old buttons themselves do not overlap.
            CGFloat margin = [objc_getAssociatedObject(button, &slotPaddingKey) doubleValue];
            adjust = round(((w - width) / 2 + margin) * scale) / scale - margin;
        }
        CGRect textFrame = CGRectMake(adjust, G16_PHONE_TAB_TITLE_Y - offset - line / 2, width, line);
        textFrame = [button convertRect:textFrame toView:label.superview];
        if (!CGRectEqualToRect(label.frame, textFrame))
            label.frame = textFrame;
    }
    UIColor *color = selected ? bar.tintColor : (bar.unselectedItemTintColor ?: UIColor.labelColor);
    color = [color resolvedColorWithTraitCollection:bar.traitCollection];
    // The stock tint on the light selection is slightly less bright than
    // systemBlue. Leave an application's custom tint and high contrast alone.
    UITraitCollection *traits = bar.traitCollection;
    if (mobile)
        color = G16ControlAccent(button, color);
    if (!mobile && selected && traits.userInterfaceStyle == UIUserInterfaceStyleLight &&
        !UIAccessibilityDarkerSystemColorsEnabled() &&
        traits.accessibilityContrast != UIAccessibilityContrastHigh &&
        [color isEqual:[UIColor.systemBlueColor resolvedColorWithTraitCollection:traits]])
        color = [UIColor colorWithRed:0 green:131. / 255. blue:248. / 255. alpha:1];
    if (![image.tintColor isEqual:color])
        image.tintColor = color;
    if (![label.textColor isEqual:color])
        label.textColor = color;
    if (mobile) {
        BOOL dark = traits.userInterfaceStyle == UIUserInterfaceStyleDark, quiet = UIAccessibilityIsReduceTransparencyEnabled() || UIAccessibilityDarkerSystemColorsEnabled();
        BOOL plain = !selected && !bar.unselectedItemTintColor;
        id ink = quiet ? nil : (plain ? G16PlainInk(dark) : G16TintInk(color, dark));
        UIView *artwork = G16TabArtworkView(button);
        for (UIView *part in @[ image, label, artwork ?: image ])
            part.layer.filters = ink ? @[ ink ] : nil;
    }
    if (title && !mobile)
        normalTabTracking(label, w, w <= 64);
    if (wide)
        G16TabArtwork(button, nil, nil, CGPointZero, nil);
    else
        G16TabArtwork(button, image, title ? label.text : nil, center, color);
    UIView *badge = G16Ivar(button, "_badge");
    if (badge && badge.superview == button) {
        CGFloat direction =
            bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft ? -1 : 1;
        UILabel *count = (id)G16Find(badge, @"UILabel", 1);
        if (wide && [count isKindOfClass:UILabel.class]) {
            CGFloat scale = MAX(1, bar.traitCollection.displayScale), tall = 55. / 3;
            count.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
            CGFloat text = ceil([count.text sizeWithAttributes:@{NSFontAttributeName : count.font}].width * scale) / scale;
            badge.bounds = CGRectMake(0, 0, MAX(tall, text + 8), tall);
            badge.center = CGPointMake(w - 17 + badge.bounds.size.width / 2, tall / 2);
            for (UIView *part in [@[ badge ] arrayByAddingObjectsFromArray:badge.subviews])
                if (part != count && (part.layer.cornerRadius > 0 || part.backgroundColor)) {
                    if (part != badge)
                        part.frame = badge.bounds;
                    part.layer.cornerRadius = tall / 2;
                }
            count.textAlignment = NSTextAlignmentCenter;
            count.frame = CGRectInset(badge.bounds, 4, 2);
        } else if (mobile && [count isKindOfClass:UILabel.class] && count.text.length == 1 &&
            fabs(badge.bounds.size.width - badge.bounds.size.height) <= 1 && badge.bounds.size.height >= 16 &&
            badge.bounds.size.height <= 20 &&
            !UIContentSizeCategoryIsAccessibilityCategory(bar.traitCollection.preferredContentSizeCategory)) {
            CGFloat scale = MAX(1, bar.traitCollection.displayScale);
            CGFloat diameter = 18 + 1 / scale;
            CGPoint pt = [button
                convertPoint:CGPointMake(mid + direction * MIN(18.5, w * 0.4) - diameter / 2, 6 - offset)
                      toView:bar];
            if (wide)
                pt = [button convertPoint:CGPointMake(w - 17, 0) toView:bar];
            pt.x = round(pt.x * scale) / scale;
            pt = [bar convertPoint:pt toView:button];
            CGRect frame = (CGRect){pt, {diameter, diameter}};
            if (!CGRectEqualToRect(frame, badge.frame))
                badge.frame = frame;
        } else
            badge.center = CGPointMake(mid + direction * MIN(G16_PHONE_TAB_BADGE_X, w * 0.4),
                                       MAX(4, G16_PHONE_TAB_BADGE_Y - offset));
    }
}

static UIScrollView *mainScroll(UIView *view, int depth) {
    if (!view || depth < 0 || view.hidden || view.alpha < 0.05)
        return nil;
    if ([view isKindOfClass:UIScrollView.class]) {
        UIScrollView *scroll = (UIScrollView *)view;
        if (scroll.scrollEnabled && view.bounds.size.height > 160 && view.bounds.size.width > 200 &&
            (scroll.alwaysBounceVertical || scroll.contentSize.height > scroll.bounds.size.height))
            return scroll;
    }
    for (UIView *v in view.subviews.reverseObjectEnumerator) {
        if ([v isKindOfClass:UITabBar.class] || [v isKindOfClass:UINavigationBar.class])
            continue;
        UIScrollView *candidate = mainScroll(v, depth - 1);
        if (candidate)
            return candidate;
    }
    return nil;
}

@interface ELG16TabTrack : NSObject <UIGestureRecognizerDelegate>
@property (weak) UITabBar *bar;
@property (nonatomic) ELG16Glass *pill;
@property (nonatomic) NSArray<UIControl *> *buttons;
@property (nonatomic) CGRect content;
@property (nonatomic) NSArray<NSValue *> *itemLenses;
@property (nonatomic) NSInteger previewIndex;
@property (nonatomic) UIPanGestureRecognizer *pan;
@property (weak) UIScrollView *scroll;
@property (weak) UIViewController *owner;
@property BOOL compact;
@property BOOL changing;
@property CGPoint finger;
@property NSInteger shownIndex;
@property CFTimeInterval released; // when a finger last let go of the lens
@property CGFloat down; // where the touch began
@property CGFloat grab; // from the finger to the middle of the lens
@property CGFloat speed;
@property (nonatomic) UISelectionFeedbackGenerator *feedback;
@property CGFloat lastTranslation;
@property CGFloat travel;
@property (nonatomic) NSMapTable<UIControl *, NSNumber *> *originalAlphas;
- (void)bindScroll;
- (void)setCollapsed:(BOOL)collapsed;
- (void)restoreButtons;
- (NSInteger)selected;
- (BOOL)enabledAt:(NSInteger)index;
- (void)update;
@end
@implementation ELG16TabTrack
- (instancetype)initWithBar:(UITabBar *)bar {
    if (!(self = [super init]))
        return nil;
    _bar = bar;
    _previewIndex = _shownIndex = NSNotFound;
    _originalAlphas = [NSMapTable weakToStrongObjectsMapTable];
    _pill = [[ELG16Glass alloc] initWithStyle:G16Selection];
    G16ObserveLens(bar,_pill);
    __weak typeof(self) weakSelf = self;
    _pill.touched = ^{
        ELG16TabTrack *track = weakSelf;
        if (track.buttons.count)
            G16WatchLens(track.bar, track.pill, track.buttons, 1);
    };
    // The rim bends the symbols it covers.
    _pill.overrides = @{
        @"inputEncoreWarp1" : @-17.5, @"inputEncoreWarpHeight1" : @11.2,
        @"inputEncoreOvalization" : @.5, @"inputEncoreRimAmount" : @.5
    };
    _pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    _pan.maximumNumberOfTouches = 1;
    _pan.delegate = self;
    [bar addGestureRecognizer:_pan];
    return self;
}
- (void)dealloc {
    [_scroll.panGestureRecognizer removeTarget:self action:@selector(scrollChanged:)];
}
- (void)restoreButtons {
    for (UIControl *button in _originalAlphas.keyEnumerator)
        button.alpha = [[_originalAlphas objectForKey:button] doubleValue];
    [_originalAlphas removeAllObjects];
}
- (void)bindScroll {
    UITabBar *bar = _bar;
    if (!(G16Flags & G16Minimize) || bar.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone)
        return;
    UIResponder *responder = bar.nextResponder;
    while (responder && ![responder isKindOfClass:UITabBarController.class])
        responder = responder.nextResponder;
    UIViewController *owner = ((UITabBarController *)responder).selectedViewController;
    if ([owner isKindOfClass:UINavigationController.class])
        owner = ((UINavigationController *)owner).visibleViewController;
    if (_owner == owner && _scroll && [_scroll isDescendantOfView:owner.viewIfLoaded])
        return;
    UIScrollView *scroll = mainScroll(owner.viewIfLoaded, 4);
    if (_scroll == scroll && _owner == owner)
        return;
    [_scroll.panGestureRecognizer removeTarget:self action:@selector(scrollChanged:)];
    _scroll = scroll;
    _owner = owner;
    _compact = NO;
    _travel = 0;
    [scroll.panGestureRecognizer addTarget:self action:@selector(scrollChanged:)];
}
- (void)scrollChanged:(UIPanGestureRecognizer *)gesture {
    CGFloat y = [gesture translationInView:_scroll].y;
    if (gesture.state == UIGestureRecognizerStateBegan) {
        _lastTranslation = y;
        _travel = 0;
        return;
    }
    if (gesture.state != UIGestureRecognizerStateChanged)
        return;
    CGFloat delta = y - _lastTranslation;
    _lastTranslation = y;
    if (delta * _travel < 0)
        _travel = 0;
    _travel += delta;
    CGFloat offset = _scroll.contentOffset.y + _scroll.adjustedContentInset.top;
    if (offset <= 0 || _travel > 14)
        [self setCollapsed:NO];
    else if (_travel < -24 && offset > 32)
        [self setCollapsed:YES];
}
- (void)setCollapsed:(BOOL)collapsed {
    if (collapsed && (!G16CanMove() || UIAccessibilityIsVoiceOverRunning() || _buttons.count < 2 ||
                      _bar.bounds.size.height < 62 || [self selected] == NSNotFound))
        return;
    if (_previewIndex != NSNotFound || _compact == collapsed || _changing)
        return;
    _compact = collapsed;
    _changing = YES;
    [_bar setNeedsLayout];
    CGFloat omega = 2 * M_PI / G16_TAB_RESPONSE;
    UISpringTimingParameters *timing =
        [[UISpringTimingParameters alloc] initWithMass:1
                                             stiffness:omega * omega
                                               damping:2 * G16_TAB_DAMPING * omega
                                       initialVelocity:CGVectorMake(0, 0)];
    UIViewPropertyAnimator *animator = [[UIViewPropertyAnimator alloc] initWithDuration:G16_TAB_RESPONSE
                                                                       timingParameters:timing];
    [animator addAnimations:^{
        [self.bar layoutIfNeeded];
    }];
    [animator startAnimation];
    _changing = NO;
}
- (void)expand:(UIControl *)sender {
    if (_compact)
        [self setCollapsed:NO];
}
- (NSInteger)selected {
    UITabBar *bar = _bar;
    if (_previewIndex != NSNotFound)
        return _previewIndex;
    NSInteger index = bar.selectedItem ? [bar.items indexOfObjectIdenticalTo:bar.selectedItem] : NSNotFound;
    if (index == NSNotFound || index >= (NSInteger)_buttons.count) {
        for (UIControl *button in _buttons)
            if (button.selected)
                return [_buttons indexOfObjectIdenticalTo:button];
        return NSNotFound;
    }
    return bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft
               ? (NSInteger)_buttons.count - 1 - index
               : index;
}
- (void)update {
    NSInteger index = [self selected];
    for (NSInteger j = 0; j < (NSInteger)_buttons.count; j++) {
        UIControl *button = _buttons[j];
        BOOL active = (j == index);
        if ([objc_getAssociatedObject(button, &selectedKey) boolValue] != active) {
            objc_setAssociatedObject(button, &selectedKey, @(active), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            tabButton(button);
        }
    }
    _pill.hidden = (_compact || index < 0 || index >= (NSInteger)_buttons.count);
    if (_pill.hidden)
        return;
    G16Rect area = {_content.origin.x, _content.origin.y, _content.size.width, _content.size.height};
    G16Rect f = G16TabLens(area, (int)_buttons.count, (int)index);
    CGRect frame = CGRectMake(f.x, f.y, f.width, f.height);
    if (_itemLenses.count == _buttons.count) {
        frame = _itemLenses[index].CGRectValue;
        f.width = frame.size.width;
    }
    BOOL follow = _previewIndex != NSNotFound && G16CanMove();
    if (follow) {
        CGFloat half = f.width / 2;
        CGFloat x = G16ElasticPosition(_finger.x + _grab, CGRectGetMinX(_content) + half,
                                       CGRectGetMaxX(_content) - half, G16_THUMB_OVERSHOOT);
        CGFloat y = CGRectGetMidY(_content);
        // The bar is drawn a little larger around its middle while the lens is up.
        CGFloat middle = CGRectGetMidX(_bar.bounds);
        x = middle + (x - middle) / (1 + 14 / MAX(100, _bar.bounds.size.width - 42));
        frame.origin = CGPointMake(x - half, y - f.height / 2);
        [_pill.layer removeAnimationForKey:@"position"];
    }
    if (_pill.superview && !CGPointEqualToPoint(_pill.center, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame))))
        G16WatchLens(_bar, _pill, _buttons, .8);
    _pill.faceShape = area.height == G16_TAB_SELECTION_HEIGHT ? G16TabFace : G16DefaultFace;
    // After a tap the lens lifts, carries over to the new tab and comes down there.
    BOOL trip = !follow && _shownIndex != NSNotFound && _shownIndex != index && _pill.window && !_changing && G16CanMove() &&
                !UIAccessibilityIsReduceTransparencyEnabled() && CACurrentMediaTime() - _released > .4;
    _shownIndex = index;
    if (trip) {
        [_pill press:YES at:CGPointMake(CGRectGetMidX(_pill.bounds), CGRectGetMidY(_pill.bounds))];
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.24 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            ELG16TabTrack *track = weakSelf;
            if (track.previewIndex == NSNotFound && track.shownIndex == index)
                [track.pill press:NO at:CGPointZero];
        });
    }
    [_pill place:frame radius:frame.size.height / 2 animate:!follow];
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture shouldReceiveTouch:(UITouch *)touch {
    // A pan only begins some points later.
    _down = [touch locationInView:_bar].x;
    return YES;
}
- (BOOL)gestureRecognizerShouldBegin:(UIPanGestureRecognizer *)gesture {
    CGPoint velocity = [gesture velocityInView:_bar];
    CGPoint point = [gesture locationInView:_bar];
    return !_compact && _buttons.count >= 2 && fabs(velocity.x) > fabs(velocity.y) &&
           CGRectContainsPoint(CGRectInset(_content, -4, -4), point) && !UIAccessibilityIsVoiceOverRunning();
}
- (BOOL)enabledAt:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)_buttons.count)
        return NO;
    UIControl *button = _buttons[index];
    NSInteger logical =
        _bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft
            ? (NSInteger)_buttons.count - 1 - index
            : index;
    return button.enabled && !button.hidden &&
           (logical >= (NSInteger)_bar.items.count || _bar.items[logical].enabled);
}
- (void)trackPoint:(CGPoint)p velocity:(CGFloat)speed state:(UIGestureRecognizerState)state {
    BOOL active = state == UIGestureRecognizerStateBegan || state == UIGestureRecognizerStateChanged;
    if (!_buttons.count || CGRectIsEmpty(_content) || _compact) {
        _previewIndex = NSNotFound;
        [_pill press:NO at:CGPointZero];
        return;
    }
    NSInteger index = 0;
    for (NSInteger j = 1; j < (NSInteger)_buttons.count; j++)
        if (fabs(_buttons[j].center.x - p.x - _grab) < fabs(_buttons[index].center.x - p.x - _grab))
            index = j;
    if (active) {
        BOOL change = _previewIndex != NSNotFound && _previewIndex != index && [self enabledAt:index];
        if ([self enabledAt:index])
            _previewIndex = index;
        else if (_previewIndex == NSNotFound)
            _previewIndex = [self selected];
        if (_previewIndex == NSNotFound)
            return;
        if (state == UIGestureRecognizerStateBegan) {
            // A lens that is taken by its side stays that way. Elsewhere it comes to the finger.
            CGFloat away = _pill.center.x - _down;
            _grab = !_pill.hidden && fabs(away) < _pill.bounds.size.width / 2 ? away : 0;
            _feedback = [[UISelectionFeedbackGenerator alloc] init];
            [_feedback prepare];
        }
        if (change) {
            [_feedback selectionChanged];
            [_feedback prepare];
        }
        _finger = p;
        _speed = speed;
        G16WatchLens(_bar, _pill, _buttons, 1);
        [self update];
        [_pill press:YES at:[_bar convertPoint:p toView:_pill]];
        return;
    }
    _previewIndex = NSNotFound;
    _grab = 0;
    _released = CACurrentMediaTime();
    _feedback = nil;
    [_pill press:NO at:CGPointZero];
    if (state == UIGestureRecognizerStateEnded && CGRectContainsPoint(CGRectInset(_content, -16, -20), p) &&
        [self enabledAt:index]) {
        UIControl *target = _buttons[index];
        UIControlEvents event = [objc_getAssociatedObject(target, &actionKey) unsignedIntegerValue];
        if (event)
            [target sendActionsForControlEvents:event];
        else
            [target accessibilityActivate];
    }
    [self update];
}
- (void)drag:(UIPanGestureRecognizer *)gesture {
    [self trackPoint:[gesture locationInView:_bar]
            velocity:[gesture velocityInView:_bar].x
               state:gesture.state];
}

@end

static void tabs(UITabBar *bar) {
    NSArray<UIControl *> *buttons = tabButtons(bar);
    ELG16TabTrack *track = objc_getAssociatedObject(bar, &tabKey);
    if (!buttons.count || bar.bounds.size.height < 30 || bar.bounds.size.width < 100) {
        track.previewIndex = NSNotFound;
        [track.pill press:NO at:CGPointZero];
        [track restoreButtons];
        track.compact = NO;
        track.pill.hidden = YES;
        for (UIControl *button in track.buttons) {
            if (![buttons containsObject:button] || bar.bounds.size.height < 30 ||
                bar.bounds.size.width < 100)
                G16TabArtwork(button, nil, nil, CGPointZero, nil);
            [button removeTarget:track
                          action:@selector(expand:)
                forControlEvents:UIControlEventTouchUpInside];
        }
        track.buttons = nil;
        G16Current(bar).hidden = YES;
        for (UIView *child in bar.subviews)
            G16RestoreBackground(child);
        return;
    }
    clearBar(bar);
    UIColor *last = objc_getAssociatedObject(bar, &unselectedKey);
    if (!bar.unselectedItemTintColor || [last isEqual:bar.unselectedItemTintColor]) {
        UIColor *normal = tabInk(bar);
        if (![normal isEqual:last]) {
            objc_setAssociatedObject(bar, &unselectedKey, normal, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            bar.unselectedItemTintColor = normal;
        }
    }
    if (!track) {
        track = [[ELG16TabTrack alloc] initWithBar:bar];
        objc_setAssociatedObject(bar, &tabKey, track, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (track.compact && buttons.count == track.buttons.count &&
        [[NSSet setWithArray:buttons] isEqualToSet:[NSSet setWithArray:track.buttons]])
        buttons = track.buttons;
    if (![track.buttons isEqualToArray:buttons]) {
        track.previewIndex = NSNotFound;
        [track.pill press:NO at:CGPointZero];
        track.compact = NO;
        [track restoreButtons];
        for (UIControl *button in track.buttons) {
            if (![buttons containsObject:button] || bar.bounds.size.height < 30 ||
                bar.bounds.size.width < 100)
                G16TabArtwork(button, nil, nil, CGPointZero, nil);
            [button removeTarget:track
                          action:@selector(expand:)
                forControlEvents:UIControlEventTouchUpInside];
        }
        track.buttons = buttons;
        for (UIControl *button in buttons) {
            if (!objc_getAssociatedObject(button, &actionKey)) {
                UIControlEvents events = button.allControlEvents;
                UIControlEvents native=(events&UIControlEventTouchUpInside) ?: (events&UIControlEventTouchDown) ?:
                    (events&UIControlEventPrimaryActionTriggered);
                objc_setAssociatedObject(button, &actionKey, @(native), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [button addTarget:track action:@selector(expand:) forControlEvents:UIControlEventTouchUpInside];
        }
    }
    [track bindScroll];
    NSInteger selected = [track selected];
    if (UIAccessibilityIsVoiceOverRunning() || !G16CanMove() || selected < 0 ||
        selected >= (NSInteger)buttons.count)
        track.compact = NO;
    if (!track.compact)
        [track restoreButtons];
    CGFloat bottom = MAX(bar.safeAreaInsets.bottom, bar.window.safeAreaInsets.bottom);
    if (bar.bounds.size.height < G16_TAB_HEIGHT && bottom > 0)
        bottom = 0;
    if (bottom == 0 && bar.bounds.size.height >= G16_HOME_BAR_HEIGHT) // a phone with a home button
        bottom = G16_PHONE_TAB_BOTTOM;
    UIEdgeInsets safe = bar.safeAreaInsets;
    G16Rect f = G16TabRect(MAX(0, bar.bounds.size.width - safe.left - safe.right), bar.bounds.size.height,
                           bottom, (int)buttons.count);
    f.x += safe.left;
    BOOL mobile =
        bar.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
        bar.traitCollection.verticalSizeClass != UIUserInterfaceSizeClassCompact &&
        f.height == G16_TAB_HEIGHT && buttons.count >= 2 && buttons.count <= 5 &&
        !UIContentSizeCategoryIsAccessibilityCategory(bar.traitCollection.preferredContentSizeCategory);
    CGFloat scale = MAX(1, bar.traitCollection.displayScale);
    BOOL wide = sideways(bar) && buttons.count >= 2 && buttons.count <= 6;
    if (wide) {
        track.compact = NO;
        [track restoreButtons];
        f.width = 8 + 4 * (buttons.count - 1);
        for (UIControl *button in buttons)
            f.width += sidewaysWidth(button, scale);
        f.height = 44;
        f.x = round((bar.bounds.size.width - f.width) / 2 * scale) / scale;
        // Twenty points above the edge of the display, which is a little above the old bar.
        f.y = bar.window.bounds.size.height - 64 - [bar convertPoint:CGPointZero toView:bar.window].y;
    }
    if (mobile && buttons.count <= 3 && f.width > 16 + 86 * buttons.count) {
        f.width = 16 + 86 * buttons.count;
        f.x = round((bar.bounds.size.width - safe.left - safe.right - f.width) * 0.5 * scale) / scale +
              safe.left;
    }
    CGRect frame = CGRectMake(f.x, f.y, f.width, f.height);
    if (track.compact) {
        if (bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
            frame.origin.x = CGRectGetMaxX(frame) - f.height;
        frame.size.width = f.height;
    }
    ELG16Glass *glass = G16Place(bar, G16Regular, frame, f.height / 2);
    glass.hidden = NO;
    if (track.pill.superview != bar && glass)
        [bar insertSubview:track.pill aboveSubview:glass];
    CGFloat inset = wide ? 4 : f.height < 48 ? 2 : (G16_TAB_HEIGHT - G16_TAB_SELECTION_HEIGHT) / 2;
    CGRect content = CGRectInset(frame, inset, inset);
    track.content = content;
    // The lens and button slots share centers. The older control has no
    // provision for overlapping targets, so only the lenses overlap.
    // Measure titles at selected weight to avoid a jump on selection.
    NSMutableArray *frames = [NSMutableArray array];
    if (mobile && !track.compact) {
        CGFloat weights[5] = {0}, total = 0, widest = 0;
        UIFont *font = [UIFont systemFontOfSize:G16_TAB_TITLE_SIZE weight:UIFontWeightSemibold];
        for (NSUInteger i = 0; i < buttons.count; i++) {
            UILabel *text = (id)G16Ivar(buttons[i], "_label");
            CGFloat w = [text isKindOfClass:UILabel.class]
                            ? [text.text sizeWithAttributes:@{NSFontAttributeName : font}].width
                            : 0;
            w = ceil(w * scale) / scale;
            widest = MAX(widest, w);
            weights[i] = MAX(81, 40 + w);
            total += weights[i];
        }
        CGFloat overlap = buttons.count == 5 ? 20 : (buttons.count == 4 ? (widest > 41 ? 28. / 3 : 17) : 8);
        CGFloat extent = content.size.width - overlap, pos = content.origin.x;
        for (NSUInteger i = 0; i < buttons.count; i++) {
            CGFloat share = buttons.count == 5 ? weights[i] / total : 1. / buttons.count;
            CGFloat stride = extent * share;
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(pos, content.origin.y, stride + overlap,
                                                                  content.size.height)]];
            pos += stride;
        }
    }
    if (wide) {
        BOOL mirrored = bar.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGFloat pos = mirrored ? CGRectGetMaxX(content) : content.origin.x;
        for (UIControl *button in buttons) {
            CGFloat w = sidewaysWidth(button, scale);
            [frames addObject:[NSValue valueWithCGRect:CGRectMake(mirrored ? pos - w : pos, content.origin.y, w, content.size.height)]];
            pos += mirrored ? -w - 4 : w + 4;
        }
    }
    track.itemLenses = frames;
    CGFloat padding = G16TabPadding(content.size.width, (int)buttons.count);
    CGFloat slot = (content.size.width - 2 * padding) / buttons.count;
    for (NSUInteger i = 0; i < buttons.count; i++) {
        UIControl *button = buttons[i];
        CGRect item = CGRectMake(content.origin.x + padding + i * slot,
                                 CGRectGetMidY(content) - MIN(content.size.height, 49) / 2, slot,
                                 MIN(content.size.height, 49));
        if (wide) {
            item = [frames[i] CGRectValue];
            objc_setAssociatedObject(button, &slotPaddingKey, nil, OBJC_ASSOCIATION_ASSIGN);
        } else if (frames.count) {
            CGRect lens = [frames[i] CGRectValue];
            CGFloat pad = CGRectGetMinX([frames[1] CGRectValue]) - CGRectGetMaxX([frames[0] CGRectValue]);
            item = CGRectInset(lens, -pad * 0.5, 0);
            objc_setAssociatedObject(button, &slotPaddingKey, @(-pad * 0.5),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else
            objc_setAssociatedObject(button, &slotPaddingKey, nil, OBJC_ASSOCIATION_ASSIGN);
        if (track.compact) {
            if (![track.originalAlphas objectForKey:button])
                [track.originalAlphas setObject:@(button.alpha) forKey:button];
            button.alpha =
                ((NSInteger)i == selected) ? [[track.originalAlphas objectForKey:button] doubleValue] : 0;
            item = content;
        }
        if (!CGRectEqualToRect(button.frame, item) && CGAffineTransformIsIdentity(button.transform))
            button.frame = item;
        tabButton(button);
    }
    [track update];
}

static void collectButtons(UIView *root, NSMutableArray<UIControl *> *result, int depth) {
    if (!depth)
        return;
    for (UIView *v in root.subviews) {
        if (v.hidden || v.alpha < 0.01 || [v isKindOfClass:ELG16Glass.class] ||
            [v isKindOfClass:UISearchBar.class] || [v isKindOfClass:UISegmentedControl.class])
            continue;
        if ([v isKindOfClass:UIControl.class] &&
            (G16Is(v, @"_UIButtonBarButton") || G16Is(v, @"_UIModernBarButton") ||
             G16Is(v, @"UINavigationButton") || G16Is(v, @"UIToolbarButton"))) {
            if (!CGRectIsEmpty(v.bounds))
                [result addObject:(UIControl *)v];
        } else
            collectButtons(v, result, depth - 1);
    }
}

// A stock 16 button includes asymmetric margins in its layout frame. Retain
// UIKit's constraints, then translate the wrapper by the optical correction.
// Store the translation separately to avoid accumulating it on repeated layouts.
static char titleFaceKey, shiftKey, systemItemKey, symbolKey, itemsKey, visualStyleKey;
// Symbols and titles let a little of the bar through.
static UIColor *barInk(UIView *view) {
    BOOL dark = view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *label = [UIColor.labelColor resolvedColorWithTraitCollection:view.traitCollection];
    return G16StandardContrast(view) ? [label colorWithAlphaComponent:dark ? .972 : .947] : label;
}
// Symbols in bars are a step heavier. UIKit sets the plain image again on
// every layout, so it is replaced on the way in and always by the same copy.
static UIImage *heavier(UIView *button, UIImage *image) {
    static char copyKey, sideCopyKey, madeKey;
    NSNumber *style = objc_getAssociatedObject(button, &visualStyleKey);
    if (style.intValue != 1 || !image.isSymbolImage || objc_getAssociatedObject(image, &madeKey))
        return image;
    // Older systems make them smaller while the phone lies on its side.
    BOOL wide = sideways(button);
    const void *key = wide ? &sideCopyKey : &copyKey;
    UIImage *copy = objc_getAssociatedObject(image, key);
    if (!copy) {
        copy = [image imageByApplyingSymbolConfiguration:wide ? [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightMedium scale:UIImageSymbolScaleLarge]
                                                              : [UIImageSymbolConfiguration configurationWithWeight:UIImageSymbolWeightMedium]];
        if (!copy)
            return image;
        objc_setAssociatedObject(copy, &madeKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(image, key, copy, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return copy;
}
static void buttonInk(UIView *view) {
    NSNumber *style = objc_getAssociatedObject(view, &visualStyleKey);
    if (!style)
        return;
    if (![view isKindOfClass:UIButton.class])
        return;
    UIButton *button = (id)view;
    static char backMaskKey;
    CALayer *mask = objc_getAssociatedObject(button, &backMaskKey);
    if (style.intValue >= 2) {
        if (!mask) {
            mask = [CALayer layer];
            objc_setAssociatedObject(button, &backMaskKey, mask, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!button.layer.mask)
            button.layer.mask = mask;
        return;
    }
    // The noninteractive modern button is the wrapper's renderer. An empty mask hides it whatever
    // UIKit does to its alpha, and leaves the wrapper, its gestures and the action in place.
    if (mask && button.layer.mask == mask) {
        button.layer.mask = nil;
    }
    if (style.intValue != 1)
        return;
    // Symbols in bars are a step heavier.
    UIImage *shown = button.currentImage;
    if (shown != heavier(button, shown))
        [button setImage:shown forState:UIControlStateNormal];
    UIColor *ink = barInk(view);
    if (![button.tintColor isEqual:ink])
        button.tintColor = ink;
    if (button.currentImage && ![button.imageView.tintColor isEqual:ink])
        button.imageView.tintColor = ink;
}
static void resetButtonInk(UIControl *button) {
    for (UIView *v in button.subviews)
        if (objc_getAssociatedObject(v, &visualStyleKey)) {
            objc_setAssociatedObject(v, &visualStyleKey, @0, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            buttonInk(v);
            objc_setAssociatedObject(v, &visualStyleKey, nil, OBJC_ASSOCIATION_ASSIGN);
        }
}
static CGPoint shift(UIControl *button) {
    NSValue *value = objc_getAssociatedObject(button, &shiftKey);
    if (value && CGAffineTransformEqualToTransform(button.transform, value.CGAffineTransformValue))
        return CGPointMake(button.transform.tx, button.transform.ty);
    return CGPointZero;
}
static CGRect originalFrame(UIControl *button, UIView *bar) {
    CGPoint p = shift(button);
    return CGRectOffset([button convertRect:button.bounds toView:bar], -p.x, -p.y);
}
static void moveItem(UIControl *button, CGFloat x, CGFloat y) {
    CGPoint p = shift(button);
    if (CGPointEqualToPoint(p, CGPointZero) && !CGAffineTransformIsIdentity(button.transform))
        return;
    CGAffineTransform t = CGAffineTransformMakeTranslation(x, y);
    if (!CGAffineTransformEqualToTransform(t, button.transform)) {
        button.transform = t;
        objc_setAssociatedObject(button, &shiftKey, [NSValue valueWithCGAffineTransform:t],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}
@protocol G16SystemItem <NSObject>
- (BOOL)isBackButton;
- (BOOL)isSystemItem;
- (NSInteger)systemItem;
@end
static void identifyBarItems(void) {
    Class cls = NSClassFromString(@"_UIButtonBarButton");
    SEL sel = NSSelectorFromString(@"configureFromBarItem:withAppearanceDelegate:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 4 || method_getTypeEncoding(m)[0] != 'v')
        return;
    char type[64];
    for (int i = 2; i <= 3; i++) {
        method_getArgumentType(m, i, type, sizeof type);
        if (*type != '@')
            return;
    }
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^(UIControl *button, id<G16SystemItem> item, id delegate) {
        // UIKit configures the same item again for every change of tint. Only another item starts over.
        static char lastKey;
        UIBarButtonItem *shown = [(id)item isKindOfClass:UIBarButtonItem.class] ? (id)item : nil;
        NSString *mark = [NSString stringWithFormat:@"%p %@ %p", item, shown.title, shown.image];
        if (![mark isEqual:objc_getAssociatedObject(button, &lastKey)]) {
            resetButtonInk(button);
            objc_setAssociatedObject(button, &lastKey, mark, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        NSNumber *kind = nil;
        if ([(id)item isKindOfClass:UIBarButtonItem.class] &&
            [item respondsToSelector:@selector(isSystemItem)] &&
            [item respondsToSelector:@selector(systemItem)] && [item isSystemItem])
            kind = @(item.systemItem);
        objc_setAssociatedObject(button, &systemItemKey, kind, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        ((void (*)(id, SEL, id, id))old)(button, sel, item, delegate);
    });
    class_replaceMethod(cls, sel, hook, method_getTypeEncoding(m));
}
// 24C64 standard phone groups. The image and text are centered on their
// plates, independent of the older leading and trailing button margins.
static BOOL phoneGroup(UIView *bar, BOOL nav, NSArray<UIControl *> *buttons, NSUInteger start, NSUInteger end,
                       CGRect natural, ELG16Glass *glass, CGRect *result) {
    NSUInteger count = end - start;
    BOOL wide = sideways(bar), tight = nav || wide; // how close symbols stand together
    if (!count || count > 8 || !bar.window || bar.bounds.size.width < 300 || (!wide && bar.bounds.size.width >= 600) ||
        bar.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
        (!wide && bar.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact) ||
        UIContentSizeCategoryIsAccessibilityCategory(bar.traitCollection.preferredContentSizeCategory) ||
        !G16StandardContrast(bar) || (!wide && bar.bounds.size.height < 44))
        return NO;
    CGFloat widths[8], scale = MAX(1, bar.traitCollection.displayScale);
    CGFloat total = 0, gap = tight ? 16 : 4, h = tight ? 44 : 48, w = bar.bounds.size.width;
    CGFloat side = wide ? MAX(16, MAX(bar.window.safeAreaInsets.left, bar.window.safeAreaInsets.right) - 6) : nav ? 16 : 28;
    NSMutableArray *visuals = [NSMutableArray array];
    NSString *symbol = nil;
    UILabel *stockTitle = nil;
    BOOL prominent = NO, back = NO;
    for (NSUInteger j = start; j < end; j++) {
        UIControl *button = buttons[j];
        if (!G16Is(button, @"_UIButtonBarButton") || (!CGAffineTransformIsIdentity(button.transform) &&
                                                      CGPointEqualToPoint(shift(button), CGPointZero)))
            return NO;
        UILabel *label = (id)G16Find(button, @"UIButtonLabel", 3);
        UIImageView *image = (id)G16Find(button, @"UIImageView", 3);
        if (![label isKindOfClass:UILabel.class] || !label.text.length)
            label = nil;
        if (![image isKindOfClass:UIImageView.class] || !image.image)
            image = nil;
        if (!image && !label)
            return NO;
        NSNumber *kind = objc_getAssociatedObject(button, &systemItemKey);
        if (nav && count == 1 && kind &&
            (kind.integerValue == UIBarButtonSystemItemCancel ||
             kind.integerValue == UIBarButtonSystemItemDone)) {
            prominent = kind.integerValue == UIBarButtonSystemItemDone;
            symbol = prominent ? @"checkmark" : @"xmark";
        }
        if (nav && count == 1 && !kind && image.image.isSymbolImage && !label &&
            [button respondsToSelector:@selector(isBackButton)] && [(id<G16SystemItem>)button isBackButton] &&
            !((UINavigationBar *)bar).backIndicatorImage &&
            !((UINavigationBar *)bar).topItem.leftBarButtonItem) {
            back = YES;
            symbol = @"chevron.backward";
        }
        UIView *visual = image ?: (UIView *)label;
        [visuals addObject:visual];
        CGFloat length = h;
        if (label && !image && !symbol) {
            UIFont *font = [UIFont systemFontOfSize:label.font.pointSize weight:UIFontWeightMedium];
            length = MAX(
                h, ceil([label.text sizeWithAttributes:@{NSFontAttributeName : font}].width * scale) / scale +
                       32);
        } else if (count > 1) {
            CGFloat glyph = CGRectGetWidth(visual.bounds);
            // Pixel-round the source glyph before adding the symbol's side bearings.
            // In a navigation bar: seven points around each, sixteen between two and four at the ends.
            length = tight ? floor(glyph * scale + .5) / scale + 14 : MAX(h, (floor(glyph * scale + .5) + (j == start ? 1 : 0)) / scale + 26);
        }
        widths[j - start] = length;
        total += length + (j > start ? gap : 0);
    }
    CGFloat edge = tight && count > 1 ? 4 : 0;
    total += 2 * edge;
    CGFloat x = CGRectGetMidX(natural) - total / 2;
    CGFloat reach = wide ? 60 : 12;
    if (start == 0 && CGRectGetMinX(natural) < side + reach)
        x = side;
    else if (end == buttons.count && CGRectGetMaxX(natural) > w - side - reach)
        x = w - side - total;
    if (nav && (x < w / 2 && x + total > w / 2))
        return NO;
    if (total > w - 2 * side)
        return NO;
    x = G16Clamp(x, side, w - side - total);
    CGFloat midY = nav ? (wide && bar.bounds.size.height == 78 ? 46 : CGRectGetMidY(natural)) : CGRectGetMidY(natural) + 4;
    if (!nav) {
        CGFloat bottom = [bar convertPoint:CGPointZero toView:bar.window].y;
        CGFloat floating =
            CGRectGetHeight(bar.window.bounds) - G16_PHONE_TAB_BOTTOM - G16_TAB_HEIGHT / 2 - bottom;
        if (wide)
            midY = CGRectGetHeight(bar.window.bounds) - 46 - bottom;
        else if ((bar.window.safeAreaInsets.bottom > 0 || CGRectGetHeight(bar.bounds) >= G16_HOME_BAR_HEIGHT) && floating >= h / 2 &&
            floating <= CGRectGetHeight(bar.bounds))
            midY = floating;
        else
            midY = MIN(midY, CGRectGetHeight(bar.bounds) - h / 2);
    }
    *result = CGRectMake(x, midY - h / 2, total, h);
    CGFloat cursor = x + edge;
    BOOL moved = NO;
    for (NSUInteger j = start; j < end; j++) {
        UIControl *button = buttons[j];
        UIView *visual = visuals[j - start];
        CGFloat length = widths[j - start];
        CGPoint p =
            [visual convertPoint:CGPointMake(CGRectGetMidX(visual.bounds), CGRectGetMidY(visual.bounds))
                          toView:bar];
        CGPoint last = shift(button);
        CGFloat target = cursor + length / 2;
        // While a finger stretches the capsule its symbols are not where they rest.
        if (CATransform3DIsIdentity(button.layer.sublayerTransform)) {
            moved |= fabs(target - p.x) > .5 || fabs(midY - p.y) > .5;
            moveItem(button, target - p.x + last.x, midY - p.y + last.y);
        }
        UIColor *system = [UIColor.systemBlueColor resolvedColorWithTraitCollection:button.traitCollection];
        UIColor *ink = [button.tintColor resolvedColorWithTraitCollection:button.traitCollection];
        BOOL stock =
            G16Is(button, @"_UIButtonBarButton") &&
            ([ink isEqual:system] || [ink isEqual:barInk(button)] ||
             [ink isEqual:[UIColor.labelColor resolvedColorWithTraitCollection:button.traitCollection]]);
        // Behind an alert every tint is gray; what the button had before counts.
        static char stockKey;
        if (button.tintAdjustmentMode == UIViewTintAdjustmentModeDimmed)
            stock = objc_getAssociatedObject(button, &stockKey) ? [objc_getAssociatedObject(button, &stockKey) boolValue] : stock;
        else
            objc_setAssociatedObject(button, &stockKey, @(stock), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *modern = visual.superview;
        if (nav && count == 1 && !symbol && stock && [visual isKindOfClass:UILabel.class])
            stockTitle = (UILabel *)visual;
        if (back) {
            for (UIView *v in button.subviews)
                if (G16Is(v, @"_UIModernBarButton")) {
                    objc_setAssociatedObject(v, &visualStyleKey, @3, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    buttonInk(v);
                }
        } else if (G16Is(modern, @"_UIModernBarButton")) {
            objc_setAssociatedObject(modern, &visualStyleKey, @((symbol || stockTitle) ? 2 : stock),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            buttonInk(modern);
        }
        cursor += length + gap;
    }
    if (moved) {
        // A bar that is still being laid out moves its buttons once more afterwards.
        static char settlingKey;
        if (!objc_getAssociatedObject(bar, &settlingKey)) {
            objc_setAssociatedObject(bar, &settlingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            __weak UIView *weak = bar;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 20), dispatch_get_main_queue(), ^{
                UIView *view = weak;
                if (view)
                    objc_setAssociatedObject(view, &settlingKey, nil, OBJC_ASSOCIATION_ASSIGN);
                [view setNeedsLayout];
            });
        }
    }
    UIImageView *icon = objc_getAssociatedObject(glass, &symbolKey);
    glass.restingFill = prominent ? G16ControlAccent(bar, bar.tintColor) : nil;
    if (symbol) {
        if (!icon) {
            icon = [UIImageView new];
            [glass addSubview:icon];
            objc_setAssociatedObject(glass, &symbolKey, icon, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        icon.image =
            [UIImage systemImageNamed:symbol
                    withConfiguration:[UIImageSymbolConfiguration
                                          configurationWithPointSize:17
                                                              weight:back ? UIImageSymbolWeightSemibold
                                                                          : UIImageSymbolWeightMedium
                                                               scale:UIImageSymbolScaleLarge]];
        icon.tintColor = buttons[start].enabled ? (prominent ? UIColor.whiteColor : barInk(bar))
                                                : UIColor.tertiaryLabelColor;
        if (back &&
            ![[buttons[start].tintColor resolvedColorWithTraitCollection:bar.traitCollection]
                isEqual:[UIColor.systemBlueColor resolvedColorWithTraitCollection:bar.traitCollection]])
            icon.tintColor = buttons[start].tintColor;
        icon.contentMode = UIViewContentModeCenter;
        icon.frame = back ? CGRectMake(floor((h - icon.image.size.width) * scale / 2) / scale,
                                       ceil((h - icon.image.size.height) * scale / 2) / scale,
                                       icon.image.size.width, icon.image.size.height)
                          : CGRectMake(0, 0, h, h);
    }
    icon.hidden = symbol == nil;
    UILabel *caption = objc_getAssociatedObject(glass, &titleFaceKey);
    if (stockTitle) {
        if (!caption) {
            caption = [UILabel new];
            caption.isAccessibilityElement = NO;
            caption.textAlignment = NSTextAlignmentCenter;
            [glass addSubview:caption];
            objc_setAssociatedObject(glass, &titleFaceKey, caption, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        caption.text = stockTitle.text;
        caption.font = [UIFont systemFontOfSize:stockTitle.font.pointSize weight:UIFontWeightMedium];
        // Behind an alert UIKit fades titles far more than iOS 27 does.
        BOOL faded = buttons[start].tintAdjustmentMode == UIViewTintAdjustmentModeDimmed;
        [UIView performWithoutAnimation:^{
            caption.textColor = faded || buttons[start].enabled ? barInk(bar) : UIColor.tertiaryLabelColor;
            caption.alpha = faded ? .8 : 1;
        }];
        CGSize measured = [caption sizeThatFits:CGSizeMake(total, h)];
        caption.frame =
            CGRectMake((total - measured.width) / 2, round((h - measured.height) / 2 * scale) / scale,
                       measured.width, measured.height);
    }
    caption.hidden = stockTitle == nil;
    return YES;
}
// The translated wrappers may extend past their old stack view. Only
// reroute points on a visible plate. Preserve the original action target.
static void groupHits(Class cls) {
    SEL sel = @selector(hitTest:withEvent:);
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 4)
        return;
    IMP native = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^UIView *(UIView *bar, CGPoint point, UIEvent *event) {
        UIView *normal = ((UIView * (*)(id, SEL, CGPoint, id)) native)(bar, sel, point, event);
        if (bar.hidden || bar.alpha <= 0.01 || !bar.userInteractionEnabled ||
            ![bar pointInside:point withEvent:event])
            return normal;
        for (ELG16Glass *g in objc_getAssociatedObject(bar, &barGroupsKey)) {
            if (g.hidden || !CGRectContainsPoint(g.frame, point))
                continue;
            NSArray *targets = objc_getAssociatedObject(g, &itemsKey);
            UIControl *best = nil;
            CGFloat delta = CGFLOAT_MAX;
            for (UIControl *item in targets) {
                if (item.hidden || item.alpha <= 0.01 || ![item isDescendantOfView:bar])
                    continue;
                CGRect area = [item convertRect:item.bounds toView:bar];
                CGFloat d = fabs(CGRectGetMidX(area) - point.x);
                if (d < delta) {
                    best = item;
                    delta = d;
                }
            }
            if (best && best.enabled && best.userInteractionEnabled) {
                if (normal == best || [normal isDescendantOfView:best])
                    return normal;
                if ([normal isKindOfClass:UIControl.class] && ![targets containsObject:normal])
                    return normal;
                return [best hitTest:CGPointMake(CGRectGetMidX(best.bounds), CGRectGetMidY(best.bounds))
                           withEvent:event]
                           ?: normal;
            }
        }
        return normal;
    });
    class_replaceMethod(cls, sel, hook, method_getTypeEncoding(m));
}

// What SwiftUI puts into a bar is not a button of UIKit but a view in a wrapper, and so is an app's own view. iOS 27 lays the same glass under them: one capsule
// for all that stand together, one in the tint for a prominent button. EncoreNoBarGlass (Glass17.swift) marks those that ask for none.
@interface UIView (EncorePlate)
- (BOOL)prominent;
- (UIColor *)tint;
@end
static void collectHosted(UIView *root, NSMutableArray<UIView *> *result, int depth) {
    if (!depth)
        return;
    for (UIView *v in root.subviews) {
        if (v.hidden || v.alpha < 0.01 || [v isKindOfClass:ELG16Glass.class])
            continue;
        if (G16Is(v, @"_UITAMICAdaptorView")) {
            if (G16Is(v.superview, @"_UIButtonBarStackView"))
                [result addObject:v];
        } else
            collectHosted(v, result, depth - 1);
    }
}
// The blue of this iOS or of iOS 27: what an app has that asks for no color.
static BOOL plainBlue(UIColor *color, UITraitCollection *traits) {
    CGFloat r = 0, g = 0, b = 0, a = 0;
    if (![[color resolvedColorWithTraitCollection:traits] getRed:&r green:&g blue:&b alpha:&a])
        return NO;
    return r < .05 && g > .46 && g < .58 && b > .98 && a > .98;
}
static UIView *within(UIView *root, NSString *name, int depth) {
    for (UIView *v in root.subviews) {
        if (G16Is(v, name))
            return v;
        UIView *found = depth > 1 ? within(v, name, depth - 1) : nil;
        if (found)
            return found;
    }
    return nil;
}
// Where the symbol or the words of an item are, without the room that SwiftUI leaves around them.
static void visible(UIView *root, UIView *top, CGRect *area, BOOL *words, int depth) {
    for (UIView *v in root.subviews) {
        if (v.hidden || v.alpha < .01 || G16Is(v, @"EncoreGlassPlate"))
            continue;
        NSString *name = NSStringFromClass(v.class);
        BOOL drawn = [name hasSuffix:@"CGDrawingView"];
        if (drawn || [v isKindOfClass:UILabel.class])
            *words = YES;
        if (!drawn && v.subviews.count && depth > 0)
            visible(v, top, area, words, depth - 1);
        else if (v.bounds.size.width > 1 && v.bounds.size.height > 1)
            *area = CGRectUnion(*area, [v convertRect:v.bounds toView:top]);
    }
}
static CGRect content(UIView *item, UIView *bar, BOOL *words) {
    CGRect area = CGRectNull;
    visible(item, item, &area, words, 9);
    if (CGRectIsNull(area) || area.size.width > item.bounds.size.width + 12)
        area = item.bounds;
    CGPoint moved = shift((id)item);
    return CGRectOffset([item convertRect:area toView:bar], -moved.x, -moved.y);
}
// Where the glass of the items from this one on begins when all of them are at the right edge.
static CGFloat trailing(NSArray<UIView *> *items, NSUInteger from, UIView *bar, CGFloat right, CGFloat h) {
    for (NSUInteger i = items.count; i > from; i--) {
        BOOL words = NO;
        CGFloat c = content(items[i - 1], bar, &words).size.width;
        if (items[i - 1].bounds.size.width >= 4)
            right -= MAX(h, c + (words ? 32 : 14)) + (i - 1 > from ? 8 : 0);
    }
    return right;
}
// On iOS 15 the tint of a prominent button is a shape of SwiftUI's over the glass (tintStaysInside in Glass17.swift). The glass in the bar takes its color.
static UIColor *shapeTint(UIView *plate) {
    static char colorKey;
    for (UIView *v in G16Since(16) ? @[] : plate.superview.superview.subviews) {
        if (![NSStringFromClass(v.class) hasSuffix:@"ShapeHitTestingView"] || fabs(v.bounds.size.width - plate.bounds.size.width) > 1)
            continue;
        CALayer *shape = v.layer;
        CGColorRef color = shape.backgroundColor;
        for (CALayer *inner in shape.sublayers)
            color = color ?: [inner isKindOfClass:CAShapeLayer.class] ? ((CAShapeLayer *)inner).fillColor : inner.backgroundColor;
        if (!color && [shape isKindOfClass:CAShapeLayer.class])
            color = ((CAShapeLayer *)shape).fillColor;
        if (color)
            objc_setAssociatedObject(v, &colorKey, [UIColor colorWithCGColor:color], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIColor *tint = objc_getAssociatedObject(v, &colorKey);
        if (tint)
            v.hidden = YES;
        return tint;
    }
    return nil;
}
static void hosted(UIView *bar, BOOL navigation, BOOL searching) {
    static char surfacesKey, inkKey;
    NSMutableArray<UIView *> *items = [NSMutableArray array];
    BOOL wide = sideways(bar);
    if (!searching && bar.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone && bar.window)
        collectHosted(bar, items, 5);
    NSMutableArray<ELG16Glass *> *surfaces = objc_getAssociatedObject(bar, &surfacesKey);
    if (!surfaces && !items.count)
        return;
    if (!surfaces) {
        surfaces = [NSMutableArray array];
        objc_setAssociatedObject(bar, &surfacesKey, surfaces, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    clearBar(bar);
    [items sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat x1 = originalFrame((id)a, bar).origin.x, x2 = originalFrame((id)b, bar).origin.x;
        return x1 < x2 ? NSOrderedAscending : (x1 > x2 ? NSOrderedDescending : NSOrderedSame);
    }];
    CGFloat h = navigation || wide ? 44 : 48, scale = MAX(1, bar.traitCollection.displayScale);
    CGFloat width = bar.bounds.size.width, edge = navigation ? 8 : 16;
    NSUInteger group = 0;
    CGFloat previous = 0;
    for (NSUInteger i = 0; i < items.count;) {
        UIView *first = items[i++];
        CGRect all = originalFrame((id)first, bar);
        // An empty one is a spacer. What is taller than the bar is not a button.
        if (all.size.width < 4 || all.size.height < 4 || all.size.height > h + 4 || all.size.width > width * .7 ||
            within(first, @"EncoreNoBarGlass", 9) || within(first, @"UISearchBar", 6)) {
            moveItem((id)first, 0, 0); // it may have been taken for a button before its content came
            continue;
        }
        UIView *plate = within(first, @"EncoreGlassPlate", 9);
        if (plate && plate.bounds.size.width < all.size.width * .8) {
            moveItem((id)first, 0, 0);
            continue; // glass of its own somewhere in it
        }
        UIColor *inside = plate ? shapeTint(plate) : nil;
        NSMutableArray *members = [NSMutableArray arrayWithObject:first];
        while (!plate && i < items.count && members.count < 8) {
            UIView *next = items[i];
            CGRect other = originalFrame((id)next, bar);
            if (other.size.width < 4 || CGRectGetMinX(other) - CGRectGetMaxX(all) > 16 || other.size.height > h + 4 ||
                fabs(CGRectGetMidY(all) - CGRectGetMidY(other)) > 6 || within(next, @"EncoreGlassPlate", 9) ||
                within(next, @"EncoreNoBarGlass", 9) ||
                (navigation && (CGRectGetMidX(all) < width / 2) != (CGRectGetMidX(other) < width / 2)))
                break;
            all = CGRectUnion(all, other);
            [members addObject:next];
            i++;
        }
        if (surfaces.count <= group) {
            ELG16Glass *g = [[ELG16Glass alloc] initWithStyle:G16Regular];
            [surfaces addObject:g];
        }
        ELG16Glass *g = surfaces[group++];
        // The sizes of phoneGroup(): what stands together is thirty points apart, and words alone have sixteen at each side.
        BOOL tight = navigation || wide;
        CGFloat widths[8], w = 0, gap = tight ? 16 : 4, end = members.count < 2 ? 0 : tight ? 7.5 : 5;
        CGRect inner[8];
        for (NSUInteger j = 0; j < members.count; j++) {
            BOOL words = NO;
            inner[j] = content(members[j], bar, &words);
            CGFloat c = inner[j].size.width;
            widths[j] = members.count < 2 ? MAX(h, c + (words ? 32 : c > 30 ? 10 : 14)) : tight ? c + 14 : MAX(h, c + 26);
            w += widths[j] + (j ? gap : 0);
        }
        w += 2 * end;
        CGFloat side = wide ? MAX(16, MAX(bar.window.safeAreaInsets.left, bar.window.safeAreaInsets.right) - 6) : navigation ? 16 : 28;
        CGFloat x = CGRectGetMidX(CGRectUnion(inner[0], inner[members.count - 1])) - w / 2, midY = CGRectGetMidY(all);
        // At an edge of the bar the glass begins where that of a button of UIKit does, and grows inwards.
        if (previous == 0 && CGRectGetMinX(all) < side + 24)
            x = side;
        else if (i == items.count && CGRectGetMaxX(all) > width - side - 24)
            x = width - side - w;
        x = G16Clamp(x, previous ? previous + 8 : edge, MAX(edge, width - edge - w));
        if (i < items.count && navigation) { // leaves the next one its place
            CGRect next = originalFrame((id)items[i], bar);
            if (CGRectGetMinX(next) > width / 2 && CGRectGetMinX(all) > width / 2)
                x = MIN(x, trailing(items, i, bar, width - side, h) - 8 - w);
        }
        previous = x + w;
        if (!navigation) {
            CGFloat top = [bar convertPoint:CGPointZero toView:bar.window].y;
            CGFloat floating = CGRectGetHeight(bar.window.bounds) - G16_PHONE_TAB_BOTTOM - G16_TAB_HEIGHT / 2 - top;
            if (floating >= h / 2 && floating <= CGRectGetHeight(bar.bounds) + 40 && !wide)
                midY = floating;
        } else
            midY = round(midY);
        CGFloat cursor = x + end;
        for (NSUInteger j = 0; j < members.count; j++) {
            CGFloat dx = cursor + widths[j] / 2 - CGRectGetMidX(inner[j]), dy = midY - CGRectGetMidY(originalFrame((id)members[j], bar));
            moveItem((id)members[j], round(dx * scale) / scale, round(dy * scale) / scale);
            cursor += widths[j] + gap;
        }
        if (plate && objc_getAssociatedObject(first, &inkKey)) { // it came after its place in the bar
            first.tintColor = nil;
            objc_setAssociatedObject(first, &inkKey, nil, OBJC_ASSOCIATION_ASSIGN);
        }
        BOOL strong = plate && [plate respondsToSelector:@selector(prominent)] && plate.prominent;
        UIColor *tint = plate && [plate respondsToSelector:@selector(tint)] ? plate.tint : nil;
        tint = tint ?: inside;
        plate.alpha = 0;
        g.restingFill = strong || tint ? G16ControlAccent(bar, tint ?: plate.tintColor) : nil;
        for (UIView *member in members) {
            // Symbols are blue only where the app asks for a color.
            BOOL ours = objc_getAssociatedObject(member, &inkKey) != nil;
            if (!plate && member.tintAdjustmentMode != UIViewTintAdjustmentModeDimmed &&
                (ours || plainBlue(member.tintColor, bar.traitCollection))) {
                UIColor *ink = barInk(bar);
                if (![member.tintColor isEqual:ink])
                    member.tintColor = ink;
                objc_setAssociatedObject(member, &inkKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
        BOOL over = navigation && [(ELG16Film *)objc_getAssociatedObject(bar, &featherKey) over];
        g.overrides = over ? @{@"inputBlurFillLightenOpacity" : @0, @"inputBlurFillDarkenOpacity" : @0, @"inputEncoreCaptured" : @.25} : nil;
        UIView *front = first;
        while (front.superview && front.superview != bar)
            front = front.superview;
        if (front.superview == bar &&
            (g.superview != bar || [bar.subviews indexOfObject:g] > [bar.subviews indexOfObject:front]))
            [bar insertSubview:g belowSubview:front];
        [g place:CGRectMake(round(x * scale) / scale, round((midY - h / 2) * scale) / scale, round(w * scale) / scale, h)
            radius:h / 2
            animate:NO];
    }
    while (surfaces.count > group) {
        [surfaces.lastObject removeFromSuperview];
        [surfaces removeLastObject];
    }
    // The glass is wider than the items were: a title that was beside them makes room.
    UIView *title = navigation ? within(bar, @"_UINavigationBarTitleControl", 3) : nil;
    if (title && !title.hidden && title.bounds.size.width > 1) {
        CGRect area = originalFrame((id)title, bar);
        CGFloat from = 0, to = width, move = 0;
        for (ELG16Glass *g in surfaces) {
            if (CGRectGetMidX(g.frame) < width / 2)
                from = MAX(from, CGRectGetMaxX(g.frame) + 8);
            else
                to = MIN(to, CGRectGetMinX(g.frame) - 8);
        }
        if (group && CGRectGetMaxX(area) > to)
            move = MAX(to - CGRectGetMaxX(area), MIN(0, MAX(from, 16) - CGRectGetMinX(area)));
        else if (group && CGRectGetMinX(area) < from)
            move = MIN(from - CGRectGetMinX(area), MAX(0, to - CGRectGetMaxX(area)));
        moveItem((id)title, round(move * scale) / scale, 0);
    }
    // SwiftUI gives its views their sizes after the bar was laid out.
    static char settledKey;
    NSMutableString *now = [NSMutableString string];
    for (UIView *item in items)
        [now appendString:NSStringFromCGRect(originalFrame((id)item, bar))];
    if (![now isEqual:objc_getAssociatedObject(bar, &settledKey)]) {
        objc_setAssociatedObject(bar, &settledKey, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        __weak UIView *weak = bar;
        for (NSNumber *wait in @[ @.05, @.35 ])
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weak setNeedsLayout];
            });
    }
}

BOOL G16SearchHidesBar(UINavigationBar *navigation);
static void groups(UIView *bar, BOOL navigation) {
    NSMutableArray<UIControl *> *buttons = [NSMutableArray array];
    BOOL searching = navigation && G16SearchHidesBar((UINavigationBar *)bar);
    if (!searching)
        collectButtons(bar, buttons, 6);
    NSMutableArray<ELG16Glass *> *surfaces = objc_getAssociatedObject(bar, &barGroupsKey);
    if (!surfaces) {
        surfaces = [NSMutableArray array];
        objc_setAssociatedObject(bar, &barGroupsKey, surfaces, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (navigation || buttons.count) {
        clearBar(bar);
        UIResponder *owner = bar.nextResponder;
        while (owner && ![owner isKindOfClass:UINavigationController.class])
            owner = owner.nextResponder;
        UIView *page = ((UINavigationController *)owner).visibleViewController.viewIfLoaded;
        UIScrollView *content = navigation ? mainScroll(page, 4) : nil;
        if (content)
            feather(bar, content);
        [(UIView *)objc_getAssociatedObject(bar, &featherKey) setHidden:!content || searching];
    }
    [buttons sortUsingComparator:^NSComparisonResult(UIControl *a, UIControl *b) {
        CGFloat x1 = originalFrame(a, bar).origin.x, x2 = originalFrame(b, bar).origin.x;
        return x1 < x2 ? NSOrderedAscending : (x1 > x2 ? NSOrderedDescending : NSOrderedSame);
    }];
    CGFloat width = bar.bounds.size.width;
    NSUInteger group = 0;
    for (NSUInteger i = 0; i < buttons.count;) {
        UIControl *first = buttons[i];
        CGRect unionFrame = originalFrame(first, bar);
        NSUInteger start = i++;
        if (!CGRectIntersectsRect(unionFrame, bar.bounds) || unionFrame.size.height > (navigation ? 76 : 80))
            continue;
        while (i < buttons.count) {
            UIControl *next = buttons[i];
            CGRect other = originalFrame(next, bar);
            if (CGRectGetMinX(other) - CGRectGetMaxX(unionFrame) > 16 ||
                fabs(CGRectGetMidY(unionFrame) - CGRectGetMidY(other)) > 6 ||
                (navigation && (CGRectGetMidX(unionFrame) < width / 2) != (CGRectGetMidX(other) < width / 2)))
                break;
            unionFrame = CGRectUnion(unionFrame, other);
            i++;
        }
        CGFloat h = MIN(navigation ? G16_PHONE_BUTTON : G16_TOOLBAR_HEIGHT, bar.bounds.size.height);
        CGFloat w = MIN(width - 2 * G16_BUTTON_EDGE,
                        MAX(h, unionFrame.size.width +
                                   (unionFrame.size.width > h ? G16_BACK_LEADING + G16_BACK_TRAILING : 0)));
        if (w < 10 || h < 18)
            continue;
        CGFloat x = G16Clamp(CGRectGetMidX(unionFrame) - w / 2, G16_BUTTON_EDGE, width - G16_BUTTON_EDGE - w);
        CGRect frame = CGRectMake(x, CGRectGetMidY(unionFrame) - h / 2, w, h);
        if (surfaces.count <= group) {
            ELG16Glass *g = [[ELG16Glass alloc] initWithStyle:G16Regular];
            [surfaces addObject:g];
            UIView *fade = objc_getAssociatedObject(bar, &featherKey);
            if (fade.superview == bar)
                [bar insertSubview:g aboveSubview:fade];
            else
                [bar insertSubview:g atIndex:0];
        }
        ELG16Glass *g = surfaces[group++];
        BOOL adapted = phoneGroup(bar, navigation, buttons, start, i, unionFrame, g, &frame);
        objc_setAssociatedObject(g, &itemsKey,
                                 adapted ? [buttons subarrayWithRange:NSMakeRange(start, i - start)] : nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!adapted) {
            for (NSUInteger j = start; j < i; j++) {
                moveItem(buttons[j], 0, 0);
                resetButtonInk(buttons[j]);
                G16RestoreBackground(G16Find(buttons[j], @"UIButtonLabel", 3));
                G16RestoreBackground(G16Find(buttons[j], @"UIImageView", 3));
            }
            [(UIView *)objc_getAssociatedObject(g, &symbolKey) setHidden:YES];
            [(UIView *)objc_getAssociatedObject(g, &titleFaceKey) setHidden:YES];
            g.restingFill = nil;
        }
        // Over content the buttons are clearer: the film below them already evens it out.
        BOOL over = navigation && [(ELG16Film *)objc_getAssociatedObject(bar, &featherKey) over];
        g.overrides = over ? @{@"inputBlurFillLightenOpacity" : @0, @"inputBlurFillDarkenOpacity" : @0, @"inputEncoreCaptured" : @.25} : nil;
        [g place:frame radius:frame.size.height / 2 animate:NO];
        if (adapted)
            G16ObserveGroup([buttons subarrayWithRange:NSMakeRange(start, i - start)], g);
        else
            for (NSUInteger j = start; j < i; j++)
                G16ObserveControl(buttons[j], g);
    }
    // UINavigationBar can insert a new content view below our existing
    // surfaces during presentation. Restore the order even when all the
    // frames stayed the same. Keep the content's hit-test order intact.
    UIView *fade = objc_getAssociatedObject(bar, &featherKey);
    UIView *front = nil;
    for (UIView *view in bar.subviews)
        if (view != fade && !view.hidden && ![view isKindOfClass:ELG16Glass.class] &&
            !G16Is(view, @"_UIBarBackground") && !CGRectIsEmpty(view.bounds)) {
            front = view;
            break;
        }
    if (front) {
        for (NSUInteger i = 0; i < group; i++) {
            ELG16Glass *plate = surfaces[i];
            if (plate.superview != bar ||
                [bar.subviews indexOfObject:plate] > [bar.subviews indexOfObject:front])
                [bar insertSubview:plate belowSubview:front];
        }
        if (fade && bar.subviews.firstObject != fade)
            [bar insertSubview:fade atIndex:0];
    }
    while (surfaces.count > group) {
        [surfaces.lastObject removeFromSuperview];
        [surfaces removeLastObject];
    }
    hosted(bar, navigation, searching);
}
void G16InstallSearch(void);
void G16PlaceSearch(UINavigationBar *navigation);
void G16InstallMusic(void);

#ifdef G16_HOST_TEST
void G16TestDrag(UITabBar *bar, CGPoint point, CGFloat speed, UIGestureRecognizerState state) {
    ELG16TabTrack *track = objc_getAssociatedObject(bar, &tabKey);
    [track trackPoint:point velocity:speed state:state];
}
void G16TestCollapse(UITabBar *bar, BOOL collapsed) {
    ELG16TabTrack *track = objc_getAssociatedObject(bar, &tabKey);
    [track setCollapsed:collapsed];
    [bar layoutIfNeeded];
}
#endif

// The legacy UITabBar still occupies a rectangular strip. Let underlying
// content receive touches in the empty corners and around a collapsed bar.
static void floatingHitTest(void) {
    SEL selector = @selector(hitTest:withEvent:);
    Method method = class_getInstanceMethod(UITabBar.class, selector);
    if (!method)
        return;
    IMP original = method_getImplementation(method);
    IMP hook = imp_implementationWithBlock(^UIView *(UITabBar *bar, CGPoint p, UIEvent *event) {
        UIView *native = ((UIView * (*)(id, SEL, CGPoint, id)) original)(bar, selector, p, event);
        ELG16TabTrack *track = objc_getAssociatedObject(bar, &tabKey);
        ELG16Glass *glass = G16Current(bar);
        if (!native || !track.buttons.count || !glass || glass.hidden ||
            UIAccessibilityIsVoiceOverRunning() ||
            (native != bar && ![track.buttons containsObject:(UIControl *)native] &&
             !G16Is(native, @"_UIBarBackground")))
            return native;
        CGRect f = glass.frame;
        CGFloat r = MIN(f.size.width, f.size.height) / 2;
        CGFloat nearX = G16Clamp(p.x, CGRectGetMinX(f) + r, CGRectGetMaxX(f) - r);
        if (hypot(p.x - nearX, p.y - CGRectGetMidY(f)) > r)
            return nil;
        if (native != bar)
            return native;
        NSInteger index = [track selected];
        if (!track.compact) {
            index = 0;
            for (NSInteger j = 1; j < (NSInteger)track.buttons.count; j++)
                if (fabs(track.buttons[j].center.x - p.x) < fabs(track.buttons[index].center.x - p.x))
                    index = j;
        }
        if ([track enabledAt:index]) {
            UIControl *button = track.buttons[index];
            if (button.userInteractionEnabled && button.alpha > 0.01)
                return button;
        }
        return native;
    });
    class_replaceMethod(UITabBar.class, selector, hook, method_getTypeEncoding(method));
}

static void prepareBackButton(void) {
    SEL push = @selector(pushViewController:animated:);
    Method method = class_getInstanceMethod(UINavigationController.class, push);
    IMP original = method_getImplementation(method);
    method_setImplementation(
        method, imp_implementationWithBlock(^(UINavigationController *navigation, UIViewController *next,
                                              BOOL animated) {
            UINavigationItem *back = navigation.topViewController.navigationItem;
            if (back && back.backButtonDisplayMode == UINavigationItemBackButtonDisplayModeDefault &&
                !back.backBarButtonItem && !back.backButtonTitle &&
                navigation.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone)
                back.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
            ((void (*)(id, SEL, id, BOOL))original)(navigation, push, next, animated);
        }));
}

// The regular inline bar reserves a 10-point strip below the buttons.
// Request that height from the navigation controller before it computes
// content insets. Do not resize large titles, custom heights or compact bars.
typedef struct {
    CGFloat low, normal, high;
} G16BarHeights;
static void inlineBarHeight(void) {
    Class cls = UINavigationBar.class;
    SEL sel = NSSelectorFromString(@"_layoutHeightsForNavigationItem:fittingWidth:");
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 4)
        return;
    char type[96] = {0};
    method_getReturnType(m, type, sizeof type);
    if (!strstr(type, "=ddd}") || type[0] != '{')
        return;
    method_getArgumentType(m, 2, type, sizeof type);
    if (*type != '@')
        return;
    method_getArgumentType(m, 3, type, sizeof type);
    if (strcmp(type, @encode(CGFloat)))
        return;
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(
        ^G16BarHeights(UINavigationBar *bar, UINavigationItem *item, CGFloat width) {
            G16BarHeights native = ((G16BarHeights (*)(id, SEL, id, CGFloat))old)(bar, sel, item, width);
            if (width >= 300 && width < 600 &&
                bar.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
                bar.traitCollection.verticalSizeClass != UIUserInterfaceSizeClassCompact && !item.titleView &&
                !item.prompt && native.low == 44)
                // The row of buttons is 54 points tall now. Large titles and search keep their own height.
                return (G16BarHeights){54, native.normal + 10, native.high + 10};
            // On its side the phone shows no status bar, but its place stays: 24 points, then 54 for the buttons.
            if (width >= 480 && native.low == 32 && bar.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
                bar.traitCollection.verticalSizeClass == UIUserInterfaceSizeClassCompact && !item.titleView && !item.prompt)
                return (G16BarHeights){78, native.normal + 46, native.high + 46};
            // In a sheet the bar also begins 16 points further down.
            if (width >= 300 && width < 600 && native.low == 56 && !item.titleView && !item.prompt)
                return (G16BarHeights){70, native.normal + 14, native.high + 14};
            return native;
        });
    class_replaceMethod(cls, sel, hook, method_getTypeEncoding(m));
}

void G16InstallBars(void) {
    inlineBarHeight();
    G16InstallSearch();
    G16InstallMusic();
    identifyBarItems();
    // Request the built-in idle indicator fade. UIKit still reveals the
    // indicator in response to a system gesture, and app overrides win.
    SEL idle = @selector(prefersHomeIndicatorAutoHidden);
    Method home = class_getInstanceMethod(UIViewController.class, idle);
    if (home && method_getNumberOfArguments(home) == 2 && method_getTypeEncoding(home)[0] == 'B') {
        IMP old = method_getImplementation(home);
        IMP hook = imp_implementationWithBlock(^BOOL(UIViewController *vc) {
            BOOL value = ((BOOL (*)(id, SEL))old)(vc, idle);
            return value || (vc.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
                             !UIAccessibilityIsVoiceOverRunning() && !UIAccessibilityIsReduceMotionEnabled());
        });
        class_replaceMethod(UIViewController.class, idle, hook, method_getTypeEncoding(home));
    }
    // An item of SwiftUI can get its content after the bar was laid out.
    G16HookLayout(@"_UITAMICAdaptorView", ^(UIView *item) {
        static char seenKey;
        UIView *plate = within(item, @"EncoreGlassPlate", 9);
        NSString *now = [NSString stringWithFormat:@"%@ %d", NSStringFromCGSize(item.bounds.size), plate != nil];
        if ([now isEqual:objc_getAssociatedObject(item, &seenKey)])
            return;
        objc_setAssociatedObject(item, &seenKey, now, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *bar = item.superview;
        while (bar && ![bar isKindOfClass:UINavigationBar.class] && ![bar isKindOfClass:UIToolbar.class])
            bar = bar.superview;
        for (NSNumber *wait in bar ? @[ @0, @.1, @.5 ] : @[])
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [bar setNeedsLayout];
            });
    });
    G16HookLayout(@"_UIBadgeView", ^(UIView *badge) {
        if (!G16Is(badge.superview, @"UITabBarButton") || !G16Current(badge.superview.superview) ||
            badge.traitCollection.userInterfaceIdiom != UIUserInterfaceIdiomPhone ||
            UIContentSizeCategoryIsAccessibilityCategory(badge.traitCollection.preferredContentSizeCategory))
            return;
        UILabel *count = (id)G16Find(badge, @"UILabel", 1);
        if (![count isKindOfClass:UILabel.class] || count.text.length != 1 || badge.bounds.size.height < 16 ||
            badge.bounds.size.height > 20)
            return;
        UIFont *font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
        if (![count.font isEqual:font])
            count.font = font;
        count.textAlignment = NSTextAlignmentCenter;
        CGRect labelFrame = CGRectInset(badge.bounds, 4, 2);
        if (!CGRectEqualToRect(labelFrame, count.frame))
            count.frame = labelFrame;
    });
    G16HookLayout(@"_UINavigationBarTitleControl", ^(UIView *title) {
        static char heightKey, alignmentKey;
        UIView *bar = title.superview;
        while (bar && ![bar isKindOfClass:UINavigationBar.class])
            bar = bar.superview;
        UILabel *label = (id)G16Find(title, @"UILabel", 2);
        NSLayoutConstraint *height = objc_getAssociatedObject(title, &heightKey);
        NSValue *alignment = objc_getAssociatedObject(title, &alignmentKey);
        BOOL custom = !CGAffineTransformIsIdentity(title.transform) &&
                      (!alignment ||
                       !CGAffineTransformEqualToTransform(alignment.CGAffineTransformValue, title.transform));
        BOOL stock = [bar isKindOfClass:UINavigationBar.class] &&
                     bar.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPhone &&
                     !((UINavigationBar *)bar).topItem.titleView && (bar.bounds.size.height == 54 || bar.bounds.size.height == 78) &&
                     [label isKindOfClass:UILabel.class] && label.font.pointSize == 17 &&
                     [label.text isEqual:((UINavigationBar *)bar).topItem.title] && !custom;
        CGFloat center = [title.superview convertPoint:title.center toView:bar].x;
        if (!stock || fabs(center - CGRectGetMidX(bar.bounds)) > 0.5) {
            height.active = NO;
            if (alignment && !custom)
                title.transform = CGAffineTransformIdentity;
            return;
        }
        CGFloat scale = MAX(1, bar.traitCollection.displayScale);
        CGFloat w = CGRectGetWidth(title.bounds);
        CGFloat x = floor((CGRectGetWidth(bar.bounds) - w) * scale / 2) / scale;
        CGFloat y = [title.superview convertPoint:title.center toView:bar].y;
        CGAffineTransform t = CGAffineTransformMakeTranslation(x + w / 2 - center, bar.bounds.size.height == 78 && sideways(bar) ? 46 - y : 0);
        if (!CGAffineTransformEqualToTransform(t, title.transform)) {
            title.transform = t;
            objc_setAssociatedObject(title, &alignmentKey, [NSValue valueWithCGAffineTransform:t],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        CGFloat line = 2 * ceil(label.font.lineHeight * scale / 2) / scale;
        if (height.firstItem != label) {
            height.active = NO;
            height = [label.heightAnchor constraintEqualToConstant:line];
            height.priority = UILayoutPriorityDefaultHigh + 1;
            objc_setAssociatedObject(title, &heightKey, height, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (height.constant != line)
            height.constant = line;
        if (!height.active)
            height.active = YES;
    });
    G16HookLayout(@"_UIModernBarButton", ^(UIView *v) {
        static char askedKey;
        if (!objc_getAssociatedObject(v, &visualStyleKey) && !objc_getAssociatedObject(v, &askedKey) && v.window) {
            // UIKit replaces its buttons while a sheet or page comes in, after the bar was laid out.
            objc_setAssociatedObject(v, &askedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            UIView *bar = v.superview;
            while (bar && ![bar isKindOfClass:UINavigationBar.class] && ![bar isKindOfClass:UIToolbar.class])
                bar = bar.superview;
            __weak UIView *weak = bar;
            for (NSNumber *wait in @[ @0, @.6 ])
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait.doubleValue * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    [weak setNeedsLayout];
                });
        }
        buttonInk(v);
    });
    groupHits(UINavigationBar.class);
    groupHits(UIToolbar.class);
    prepareBackButton();
    floatingHitTest();
    Class modern = NSClassFromString(@"_UIModernBarButton");
    SEL put = @selector(setImage:forState:);
    Method image = modern ? class_getInstanceMethod(modern, put) : NULL;
    if (image) {
        void (*old)(id, SEL, id, UIControlState) = (void *)method_getImplementation(image);
        class_replaceMethod(modern, put, imp_implementationWithBlock(^(UIButton *button, UIImage *one, UIControlState state) {
            old(button, put, NSThread.isMainThread && state == UIControlStateNormal ? heavier(button, one) : one, state);
        }), method_getTypeEncoding(image));
    }
    // Behind an alert or a sheet the selected tab and the titles of bars turn gray, too.
    for (Class c in @[ UITabBar.class, UINavigationBar.class, UIToolbar.class ]) {
        SEL sel = @selector(tintColorDidChange);
        Method faded = class_getInstanceMethod(c, sel);
        void (*fade)(id, SEL) = (void *)method_getImplementation(faded);
        class_replaceMethod(c, sel, imp_implementationWithBlock(^(UIView *bar) {
            fade(bar, sel);
            for (UIView *v in bar.subviews)
                [v setNeedsLayout];
            [bar setNeedsLayout];
        }), method_getTypeEncoding(faded));
    }
    // On a phone lying on its side the capsules begin above the old bars.
    for (Class c in @[ UITabBar.class, UIToolbar.class ]) {
        SEL sel = @selector(pointInside:withEvent:);
        Method inside = class_getInstanceMethod(c, sel);
        BOOL (*old)(id, SEL, CGPoint, id) = (void *)method_getImplementation(inside);
        class_replaceMethod(c, sel, imp_implementationWithBlock(^BOOL(UIView *bar, CGPoint point, UIEvent *event) {
            if (old(bar, sel, point, event))
                return YES;
            if (!sideways(bar))
                return NO;
            if (G16Current(bar) && !G16Current(bar).hidden && CGRectContainsPoint(G16Current(bar).frame, point))
                return YES;
            for (ELG16Glass *g in objc_getAssociatedObject(bar, &barGroupsKey))
                if (!g.hidden && CGRectContainsPoint(g.frame, point))
                    return YES;
            return NO;
        }), method_getTypeEncoding(inside));
    }
    G16HookLayout(@"UITabBarButton", ^(UIView *v) {
        tabButton((UIControl *)v);
    });
    G16HookLayout(@"UITabBar", ^(UIView *v) {
        tabs((UITabBar *)v);
    });
    G16HookLayout(@"UINavigationBar", ^(UIView *v) {
        UIView *content = G16Find(v, @"_UINavigationBarContentView", 1);
        CGFloat height = content.frame.size.height, y = 38 - height / 2;
        if (sideways(v) && fabs(v.bounds.size.height - 78) < 1 && (fabs(content.frame.origin.y - 24) > .1 || fabs(height - 44) > .1))
            content.frame = CGRectMake(content.frame.origin.x, 24, content.frame.size.width, 44);
        // In a sheet: 16 points above the buttons, 10 below.
        if (fabs(v.bounds.size.height - 70) < 1 && height >= 44 && height <= 70 && fabs(content.frame.origin.y - y) > .1)
            content.frame = CGRectMake(content.frame.origin.x, y, content.frame.size.width, height);
        groups(v, YES);
        G16PlaceSearch((UINavigationBar *)v);
    });
    // A touched symbol nearly vanishes and comes back.
    Class item = NSClassFromString(@"_UIButtonBarButton");
    SEL highlight = @selector(setHighlighted:);
    Method touched = class_getInstanceMethod(item, highlight);
    if (touched) {
        void (*was)(id, SEL, BOOL) = (void *)method_getImplementation(touched);
        class_replaceMethod(item, highlight, imp_implementationWithBlock(^(UIControl *button, BOOL on) {
                                BOOL changed = button.highlighted != on;
                                was(button, highlight, on);
                                UIView *face = G16Find(button, @"_UIModernBarButton", 3);
                                if (!changed || !face || !G16CanMove())
                                    return;
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    [UIView animateWithDuration:on ? .08 : .35 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                                                     animations:^{ face.alpha = on ? .1 : 1; } completion:nil];
                                });
                            }), method_getTypeEncoding(touched));
    }
    G16HookLayout(@"UIToolbar", ^(UIView *v) {
        groups(v, NO);
    });
    G16HookLayout(@"UISearchBar", ^(UIView *v) {
        clearBar(v);
        G16HideBackground(G16Find(v, @"UISearchBarBackground", 2));
    });
    SEL s = @selector(setSelectedItem:);
    Method m = class_getInstanceMethod(UITabBar.class, s);
    IMP original = method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(UITabBar *bar, UITabBarItem *item) {
                                 UITabBarItem *previous = bar.selectedItem;
                                 ((void (*)(id, SEL, id))original)(bar, s, item);
                                 if (previous == bar.selectedItem)
                                     return;
                                 ELG16TabTrack *t = objc_getAssociatedObject(bar, &tabKey);
                                 [t setCollapsed:NO];
                                 [t update];
                                 [bar setNeedsLayout];
                             }));
}
