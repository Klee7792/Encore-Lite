#import "G16.h"
#import "G16ControlPalette.h"
#import "G16Recipe.h"
#import <notify.h>

@interface NSObject (G16Filters)
+ (id)filterWithType:(NSString *)type;
@end

BOOL G16CanMove(void) {
    return (G16Flags & G16Motion) && !UIAccessibilityIsReduceMotionEnabled();
}

void G16Animate(CALayer *layer, NSString *key, id value, BOOL lift, BOOL large) {
    id previous = [(layer.presentationLayer ?: layer) valueForKeyPath:key];
    if ([previous isEqual:value] && [[layer valueForKeyPath:key] isEqual:value])
        return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [layer setValue:value forKeyPath:key];
    if (previous && G16CanMove()) {
        CGFloat response = large ? G16_LARGE_RESPONSE : (lift ? G16_LIFT_RESPONSE : G16_RELEASE_RESPONSE);
        CGFloat damping = large ? G16_LARGE_DAMPING : (lift ? G16_LIFT_DAMPING : G16_RELEASE_DAMPING);
        if ([key isEqualToString:@"position"]) {
            response = G16_TAB_RESPONSE;
            damping = G16_TAB_DAMPING;
        }
        CGFloat frequency = 2 * M_PI / response;
        CASpringAnimation *spring = [CASpringAnimation animationWithKeyPath:key];
        spring.fromValue = previous;
        spring.toValue = value;
        spring.mass = 1;
        spring.stiffness = frequency * frequency;
        spring.damping = 2 * damping * frequency;
        if ([layer animationForKey:key] && !large)
            spring.initialVelocity = frequency * (lift ? G16_LIFT_IMPULSE : G16_RELEASE_IMPULSE);
        spring.duration = spring.settlingDuration;
        [layer addAnimation:spring forKey:key];
    } else
        [layer removeAnimationForKey:key];
    [CATransaction commit];
}

// Glass16Server adds the filter to the render server and says so in this state. Without it a layer
// with the filter would stay empty, so the stock material takes over.
static BOOL available(void) {
    static int token = NOTIFY_TOKEN_INVALID;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        notify_register_dispatch("dev.px86.encore-lite.glass", &token, dispatch_get_main_queue(), ^(int t) {
            [NSNotificationCenter.defaultCenter postNotificationName:G16MaterialChanged object:nil];
        });
    });
    uint64_t state = 0;
    return notify_get_state(token, &state) == NOTIFY_STATUS_OK && state == 1 &&
           [NSClassFromString(@"CAFilter") respondsToSelector:@selector(filterWithType:)];
}

static CALayer *backdrop(void) {
    CALayer *layer = [NSClassFromString(@"CABackdropLayer") layer];
    [layer setValue:@1 forKey:@"scale"];
    return layer;
}

// White, gain and bias in Rec. 709 YCbCr, laid over whatever is behind the layer's own content.
static NSValue *colorMatrix(float saturation, float gain, float bias) {
    const float luma[] = {.2126f, .7152f, .0722f};
    float m[20] = {0};
    for (int row = 0; row < 3; row++) {
        for (int i = 0; i < 3; i++)
            m[5 * row + i] = saturation * ((row == i) - luma[i]) + gain * luma[i];
        m[5 * row + 4] = bias;
    }
    m[18] = 1;
    return [NSValue valueWithBytes:m objCType:"{CAColorMatrix=ffffffffffffffffffff}"];
}
id G16Vibrant(float saturation, float gain, float bias) {
    id filter = [NSClassFromString(@"CAFilter") filterWithType:@"vibrantColorMatrix"];
    [filter setValue:colorMatrix(saturation, gain, bias) forKey:@"inputColorMatrix"];
    return filter;
}

static id ink(const float m[15]);
id G16TintInk(UIColor *tint, BOOL dark) {
    CGFloat r, g, b, a;
    if (![tint getRed:&r green:&g blue:&b alpha:&a])
        return nil;
    const float c[] = {(float)G16Clamp(r, 0, 1), (float)G16Clamp(g, 0, 1), (float)G16Clamp(b, 0, 1)};
    float m[15];
    float missing = 3 - c[0] - c[1] - c[2];
    for (int i = 0; i < 3; i++) {
        // Light: the tint itself over white, less of it where the tint's opposite is missing below.
        float loss = .18f + .181f * c[i];
        for (int j = 0; j < 3; j++)
            m[5 * i + j] = dark ? .378f * c[j] : (missing > .01f ? loss * (1 - c[j]) / missing : 0);
        m[5 * i + 3] = 0;
        m[5 * i + 4] = dark || missing <= .01f ? c[i] : c[i] - loss;
    }
    return ink(m);
}
id G16PlainInk(BOOL dark) {
    float bias = dark ? .938f : -.25f;
    const float m[15] = {.313f, 0, 0, 0, bias, 0, .313f, 0, 0, bias, 0, 0, .313f, 0, bias};
    return ink(m);
}
static id ink(const float m[15]) {
    float all[20] = {0};
    memcpy(all, m, 15 * sizeof *m);
    all[18] = 1;
    id filter = [NSClassFromString(@"CAFilter") filterWithType:@"vibrantColorMatrix"];
    [filter setValue:[NSValue valueWithBytes:all objCType:"{CAColorMatrix=ffffffffffffffffffff}"] forKey:@"inputColorMatrix"];
    return filter;
}
void G16GlassInk(UIView *view, BOOL on) {
    static char inkKey, colorKey;
    BOOL rule = G16Is(view, @"_UITableViewCellSeparatorView"), had = objc_getAssociatedObject(view, &inkKey) != nil;
    UIColor *color = rule ? view.backgroundColor
                          : [view isKindOfClass:UILabel.class] ? ((UILabel *)view).textColor
                                                               : [view isKindOfClass:UIImageView.class] ? view.tintColor : nil;
    CGFloat r = 0, g = 0, b = 0, a = 0;
    id filter = nil;
    BOOL dark = view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    if (on && G16StandardContrast(view) && [[color resolvedColorWithTraitCollection:view.traitCollection] getRed:&r green:&g blue:&b alpha:&a]) {
        BOOL (^near)(CGFloat, CGFloat, CGFloat, CGFloat) = ^BOOL(CGFloat x, CGFloat y, CGFloat z, CGFloat w) {
            return fabs(r - x) < .02 && fabs(g - y) < .02 && fabs(b - z) < .02 && fabs(a - w) < .02;
        };
        static const float redDark[] = {.454f, .084f, .088f, 0, 1, .325f, .214f, .088f, 0, .259f, .325f, .084f, .217f, 0, .271f};
        static const float redLight[] = {.11f, .153f, .15f, 0, .587f, 0, .203f, .091f, 0, -.075f, 0, .095f, .202f, 0, -.062f};
        static const float blueDark[] = {0, .215f, .378f, 0, 0, 0, .215f, .378f, 0, .569f, 0, .215f, .378f, 0, 1};
        static const float blueLight[] = {.123f, .057f, 0, 0, -.181f, .189f, .088f, 0, 0, .256f, .246f, .115f, 0, 0, .639f};
        static const float ruleDark[] = {.5f, .022f, .023f, 0, .329f, .022f, .5f, .023f, 0, .329f, .022f, .022f, .501f, 0, .345f};
        static const float ruleLight[] = {.456f, .009f, .008f, 0, -.238f, .009f, .456f, .008f, 0, -.238f, .009f, .009f, .456f, 0, -.211f};
        BOOL symbol = [view isKindOfClass:UIImageView.class];
        if (rule)
            filter = ink(dark ? ruleDark : ruleLight);
        else if (dark ? near(.922, .922, .961, .6) : near(.235, .235, .263, .6)) // the text itself is drawn at 60%
            filter = G16Vibrant(1, 1, dark ? .3f / .6f : -.4f / .6f);
        else if (near(1, dark ? .259 : .22, dark ? .271 : .235, 1))
            filter = ink(dark ? redDark : redLight);
        else if (near(0, dark ? .569 : .533, 1, 1) && (!symbol || ((UIImageView *)view).image.renderingMode != UIImageRenderingModeAlwaysOriginal))
            filter = ink(dark ? blueDark : blueLight);
    }
    if (!filter && !had)
        return;
    if (rule) {
        if (filter && !had)
            objc_setAssociatedObject(view, &colorKey, (__bridge id)view.layer.backgroundColor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        id saved = objc_getAssociatedObject(view, &colorKey);
        view.layer.backgroundColor = filter ? [UIColor colorWithWhite:1 alpha:dark ? .5 : .12].CGColor : (__bridge CGColorRef)saved;
    }
    view.layer.filters = filter ? @[ filter ] : nil;
    objc_setAssociatedObject(view, &inkKey, filter ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void G16GlassInkInside(UIView *root, BOOL on, NSInteger depth) {
    for (UIView *view in depth ? root.subviews : @[]) {
        if ([view isKindOfClass:ELG16Glass.class] || [view isKindOfClass:UISwitch.class] || [view isKindOfClass:UISlider.class])
            continue;
        if ([view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class] || G16Is(view, @"_UITableViewCellSeparatorView"))
            G16GlassInk(view, on);
        G16GlassInkInside(view, on, depth - 1);
    }
}

id G16ToneFilter(float saturation, float gain, float bias) {
    id filter = [NSClassFromString(@"CAFilter") filterWithType:@"colorMatrix"];
    [filter setValue:colorMatrix(saturation, gain, bias) forKey:@"inputColorMatrix"];
    return filter;
}

// The resting tab selection: iOS 27 blurs two points and shifts the colors in Rec. 709 YCbCr.
static NSArray *selectionFilters(BOOL dark) {
    Class filters = NSClassFromString(@"CAFilter");
    id blur = [filters filterWithType:@"gaussianBlur"], colors = [filters filterWithType:@"colorMatrix"];
    if (!blur || !colors)
        return nil;
    [blur setValue:@2 forKey:@"inputRadius"];
    [blur setValue:@YES forKey:@"inputNormalizeEdges"];
    [colors setValue:colorMatrix(1.2f, dark ? .87f : 1.13f, dark ? -.07f : -.2f) forKey:@"inputColorMatrix"];
    return @[ blur, colors ];
}

@implementation ELG16Glass {
    CALayer *_glass;    // the live glass, larger than the shape by _margin
    CALayer *_selected; // the resting selection of a tab bar
    CALayer *_fill;     // solid faces
    UIVisualEffectView *_fallback;
    BOOL _pressed;
    CGFloat _margin;
    CGPoint _touch;
    UIUserInterfaceStyle _appliedStyle;
    NSUInteger _generation;
    CGSize _lastSize;
    CGFloat _lastRadius;
    NSDictionary<NSString *, NSNumber *> *_recipe;
}

- (instancetype)initWithStyle:(G16Style)style {
    if (!(self = [super initWithFrame:CGRectZero]))
        return nil;
    _style = style;
    _kind = G16KindAutomatic;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    for (NSString *event in @[
             G16MaterialChanged, UIAccessibilityReduceTransparencyStatusDidChangeNotification,
             UIAccessibilityDarkerSystemColorsStatusDidChangeNotification,
             UIAccessibilityReduceMotionStatusDidChangeNotification
         ])
        [nc addObserver:self selector:@selector(refresh:) name:event object:nil];
    return self;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) {
        G16StopFlex(self);
        if (_pressed)
            [self press:NO at:CGPointZero];
    }
}
- (void)didMoveToSuperview {
    [super didMoveToSuperview];
    if (self.superview && _appliedStyle != self.traitCollection.userInterfaceStyle)
        [self refresh:nil];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self refresh:nil];
}
- (void)setAccent:(UIColor *)accent {
    if (_accent == accent || [_accent isEqual:accent])
        return;
    _accent = accent;
    [self refresh:nil];
}
- (void)setFaceShape:(G16FaceShape)shape {
    if (_faceShape == shape)
        return;
    _faceShape = shape;
    [self refresh:nil];
}
- (void)setKind:(NSInteger)kind {
    if (_kind == kind)
        return;
    _kind = kind;
    [self refresh:nil];
}
- (void)setFlat:(BOOL)flat {
    if (_flat == flat)
        return;
    _flat = flat;
    [self refresh:nil];
}
- (void)setHalf:(CGFloat)half {
    if (_half == half)
        return;
    _half = half;
    [self refresh:nil];
}
- (void)setShape:(unsigned)shape {
    if (_shape == shape)
        return;
    _shape = shape;
    [self refresh:nil];
}
- (void)setOverrides:(NSDictionary<NSString *, NSNumber *> *)overrides {
    if (_overrides == overrides || [_overrides isEqual:overrides])
        return;
    _overrides = [overrides copy];
    [self refresh:nil];
}
- (void)setRestingFill:(UIColor *)color {
    if (_restingFill == color || [_restingFill isEqual:color])
        return;
    _restingFill = color;
    [self refresh:nil];
}
- (void)refresh:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf refresh:nil];
        });
        return;
    }
    if (!G16CanMove())
        G16StopFlex(self);
    _appliedStyle = self.traitCollection.userInterfaceStyle;
    _lastSize = CGSizeZero;
    [self setNeedsLayout];
}

// MARK: - Material

- (G16Kind)material {
    if (_kind >= G16KindRim)
        return G16KindPod;
    if (_kind != G16KindAutomatic && _kind < G16KindFill)
        return (G16Kind)_kind;
    switch (_style) {
    case G16Clear:
        return G16KindPlatter;
    case G16Lens:
        return G16KindThumb;
    case G16Selection:
        return G16KindLens;
    default:
        return _faceShape == G16SheetFace || _faceShape == G16FloatingSheetFace ? G16KindSheet : G16KindRegular;
    }
}
- (BOOL)lens { return _style == G16Lens || _style == G16Selection; }
- (UIColor *)solidFace {
    BOOL dark = _appliedStyle == UIUserInterfaceStyleDark;
    UIColor *face = _restingFill ?: _accent;
    if (_kind >= G16KindFill && _kind < G16KindRim)
        face = UIColor.whiteColor;
    if (!face && UIAccessibilityIsReduceTransparencyEnabled() && _style != G16Icon)
        face = [UIColor colorWithWhite:dark ? (self.lens ? .32 : .13) : (self.lens ? .89 : .97) alpha:1];
    return [face resolvedColorWithTraitCollection:self.traitCollection];
}
// Tint 0.35 is exactly iOS 27. More of it fills the face, less of it thins the material out.
static void adjust(NSMutableDictionary *v, BOOL dark) {
    double more = G16Clamp((G16Tint - .35) / .65, 0, 1), less = G16Clamp(G16Tint / .35, 0, 1);
    if (UIAccessibilityDarkerSystemColorsEnabled())
        more = MAX(more, .6);
    if (more > 0 && !dark)
        v[@"inputEncoreFaceFill"] = @([v[@"inputEncoreFaceFill"] doubleValue] * (1 - more) + .85 * more);
    if (more > 0 && dark)
        v[@"inputFaceColorMatrixWhite"] =
            @([v[@"inputFaceColorMatrixWhite"] doubleValue] * (1 - more) + (.16 * more));
    if (less < 1)
        for (NSString *key in @[ @"inputBlurRadius", @"inputEncoreFaceFill", @"inputBlurFillLightenOpacity",
                                 @"inputBlurFillDarkenOpacity", @"inputBlurFillNormalOpacity" ])
            v[key] = @([v[key] doubleValue] * (.3 + .7 * less));
    if (!(G16Flags & G16Refraction))
        for (NSString *key in @[ @"inputInnerRefractionAmount", @"inputOuterRefractionAmount", @"inputBleedAmount" ])
            v[key] = @0;
}
- (void)updateGlass {
    CGSize size = self.bounds.size;
    G16Kind kind = self.material;
    BOOL dark = _appliedStyle == UIUserInterfaceStyleDark;
    double half = _half > 0 ? _half : MIN(size.width, size.height) / 2;
    NSMutableDictionary<NSString *, NSNumber *> *v = [G16GlassInputs(kind, dark, half) mutableCopy];
    adjust(v, dark);
    if (_kind == G16KindFilm)
        [v addEntriesFromDictionary:@{
            @"inputInnerRefractionAmount" : @0,
            @"inputBlurRadius" : @2,
            @"inputBlurOpacity1" : @1,
            @"inputBlurOpacity2" : @1,
            @"inputBlurFillBlurRadius" : @16,
            @"inputBlurFillLightenOpacity" : dark ? @.4 : @.6,
            @"inputBlurFillDarkenOpacity" : dark ? @.6 : @.4,
            @"inputBlurFillNormalOpacity" : dark ? @0 : @.25,
            @"inputFaceColorMatrixWhite" : @1.03,
            @"inputFaceColorMatrixBlack" : @.03,
            @"inputFaceColorMatrixSaturation" : @1.25,
            @"inputKeyFillHighlightAmount" : @0,
            @"inputEncoreRimAmount" : @0
        }];
    if (_kind == G16KindRim)
        [v addEntriesFromDictionary:@{
            @"inputInnerRefractionAmount" : @0,
            @"inputBlurRadius" : @0,
            @"inputFaceOpacity" : @0,
            @"inputKeyFillHighlightAmount" : @0,
            @"inputEncoreCaptured" : @1
        }];
    [v addEntriesFromDictionary:_overrides ?: @{}];
    if (_shape)
        v[@"inputEncoreShape"] = @(_shape);
    _recipe = v;
    double (^at)(NSString *) = ^(NSString *key) { return v[key].doubleValue; };
    double shadow = at(@"inputShadowOpacity") > 0 ? 2 * at(@"inputShadowRadius") + 8 : 0;
    double ring = at(@"inputRingShadowOpacity") > 0 ? 2.83 * at(@"inputRingShadowBlurRadius") + 8 : 0;
    _margin = ceil(MAX(2, MAX(shadow, ring)));
    // Glass bends in what lies beyond its edge, and every blur reaches a little further.
    double reach = at(@"inputRefractionOpacity") > 0 ? at(@"inputOuterRefractionAmount") : 0;
    reach = MAX(reach, 3 * at(@"inputBlurRadius")) - _margin;
    id filter = [NSClassFromString(@"CAFilter") filterWithType:@"encoreGlass"];
    [filter setValue:@"glass" forKey:@"name"];
    for (NSString *key in v)
        [filter setValue:v[key] forKey:key];
    [filter setValue:@(_radius) forKey:@"inputEncoreRadius"];
    [filter setValue:@(_margin) forKey:@"inputEncoreInsetX"];
    [filter setValue:@(_margin) forKey:@"inputEncoreInsetY"];
    [filter setValue:@(MAX(1, reach / 2.8)) forKey:@"inputRadius"];
    // iOS 27's touch light is half again as wide as the surface, 160 points at most.
    [filter setValue:@(MIN(80, .75 * MIN(size.width, size.height))) forKey:@"inputEncoreGlowRadius"];
    [filter setValue:@(_touch.x) forKey:@"inputEncoreGlowX"];
    [filter setValue:@(_touch.y) forKey:@"inputEncoreGlowY"];
    double light[2];
    [self glow:light];
    [filter setValue:@(light[0]) forKey:@"inputEncoreGlowAmount"];
    [filter setValue:@(light[1]) forKey:@"inputEncoreGlowWhole"];
    _glass.filters = @[ filter ];
    // The pieces on the Lock Screen all look at what lies below the first of them, not at each other.
    NSString *group = _kind == G16KindQuick ? @"dev.px86.encore-lite.controls.lock" : nil;
    if (group || [_glass valueForKey:@"groupName"])
        [_glass setValue:group forKey:@"groupName"];
    _glass.frame = CGRectInset(self.bounds, -_margin, -_margin);
}
- (void)thin:(CGFloat)strength {
    for (NSString *key in @[ @"inputBlurRadius", @"inputFaceOpacity", @"inputBlurFillLightenOpacity", @"inputBlurFillDarkenOpacity",
                             @"inputBlurFillNormalOpacity", @"inputBleedOpacity", @"inputShadowOpacity", @"inputRingShadowOpacity" ])
        if (_recipe[key] && _glass.filters.count)
            [_glass setValue:@(_recipe[key].doubleValue * strength) forKeyPath:[@"filters.glass." stringByAppendingString:key]];
}
- (BOOL)pressed { return _pressed; }
- (void)setJoined:(BOOL)joined {
    if (_joined == joined)
        return;
    _joined = joined;
    _glass.opacity = joined ? 0 : 1;
}
- (void)join:(const CGRect *)rects radii:(const CGFloat *)radii count:(NSUInteger)count smoothness:(CGFloat)smoothness {
    if (!_glass.filters.count)
        return;
    CGPoint middle = CGPointMake(CGRectGetMidX(self.frame), CGRectGetMidY(self.frame));
    static const char names[] = "XYWHR";
    for (NSUInteger i = 0; i < count && i < 4; i++) {
        const double values[] = {CGRectGetMidX(rects[i]) - middle.x, CGRectGetMidY(rects[i]) - middle.y, rects[i].size.width / 2,
                                 rects[i].size.height / 2, radii[i]};
        for (int j = 0; j < 5; j++)
            [_glass setValue:@(values[j]) forKeyPath:[NSString stringWithFormat:@"filters.glass.inputEncoreM%d%c", (int)i, names[j]]];
    }
    [_glass setValue:@(smoothness) forKeyPath:@"filters.glass.inputEncoreSmoothness"];
    [_glass setValue:@(MIN(count, 4)) forKeyPath:@"filters.glass.inputEncoreMembers"];
}
- (void)wipe:(CGRect)columns leaving:(BOOL)leaving delay:(NSTimeInterval)delay {
    if (!_glass.filters.count)
        return;
    CGPoint middle = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    const double soft = leaving ? .5 : 1;
    NSDictionary *values = @{
        @"M0X" : @(CGRectGetMinX(columns) - middle.x), @"M0Y" : @(CGRectGetMaxX(columns) - middle.x),
        @"M0W" : @(1 + soft), @"M0H" : @(soft), @"M0R" : leaving ? @-1 : @1,
        @"M1X" : @(CGRectGetMinY(columns) - middle.y), @"M1Y" : @(CGRectGetMaxY(columns) - middle.y), @"Members" : @1
    };
    for (NSString *key in values)
        [_glass setValue:values[key] forKeyPath:[@"filters.glass.inputEncore" stringByAppendingString:key]];
    CABasicAnimation *rise = [CABasicAnimation animationWithKeyPath:@"filters.glass.inputEncoreM0W"];
    rise.fromValue = @0;
    rise.toValue = @(1 + soft);
    rise.duration = leaving ? .12 : .48;
    rise.beginTime = [_glass convertTime:CACurrentMediaTime() fromLayer:nil] + delay;
    rise.fillMode = kCAFillModeBackwards;
    [_glass addAnimation:rise forKey:@"wipe"];
}
- (void)setFaint:(BOOL)faint {
    if (_faint == faint)
        return;
    _faint = faint;
    _lastSize = CGSizeZero;
    [self setNeedsLayout];
}
- (void)glow:(double[2])light {
    double size = G16Clamp((MAX(self.bounds.size.width, self.bounds.size.height) - 96) / 64, 0, 1);
    BOOL on = _pressed && !self.lens;
    if (_tileLight > 0)
        size = G16Clamp(((self.bounds.size.width + self.bounds.size.height) / 2 - 93.4) / 58.7, 0, 1);
    if (_tileLight < 0)
        on = NO; // something else shows the press
    if (_field) { // long and low, but lit like something small
        light[0] = on ? 1.02 : 0;
        light[1] = on ? .82 : 0;
        return;
    }
    light[0] = on ? (1 - .793 * size) * MAX(1, _tileLight) : 0;
    light[1] = on ? 1 - .934 * size : 0;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect b = self.bounds;
    if (_appliedStyle != self.traitCollection.userInterfaceStyle)
        [self refresh:nil];
    if (CGRectIsEmpty(b) || (CGSizeEqualToSize(_lastSize, b.size) && _lastRadius == _radius))
        return;
    // The view's own size changes with UIKit's animation, if there is one. What lies in it has to keep up.
    CABasicAnimation *pace = _glass && !_glass.hidden && !CGSizeEqualToSize(_lastSize, CGSizeZero) && UIView.areAnimationsEnabled && UIView.inheritedAnimationDuration > 0
                                 ? (id)[self actionForLayer:self.layer forKey:@"opacity"] : nil;
    CALayer *shown = pace ? _glass.presentationLayer ?: _glass : nil;
    CGRect fromBounds = shown.bounds;
    CGPoint fromPosition = shown.position;
    id fromRadius = pace ? [shown valueForKeyPath:@"filters.glass.inputEncoreRadius"] : nil;
    _lastSize = b.size;
    _lastRadius = _radius;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_faceShape == G16AppFace && _style == G16Icon) {
        G16AppLight(self, UIAccessibilityIsReduceTransparencyEnabled() || UIAccessibilityDarkerSystemColorsEnabled() ||
                              self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh);
        [CATransaction commit];
        return;
    }
    UIColor *solid = self.solidFace;
    BOOL lifted = self.lens && _pressed && G16CanMove() && !UIAccessibilityIsReduceTransparencyEnabled();
    BOOL resting = _style == G16Selection && !solid, ready = available();
    BOOL glass = _style != G16Icon && (lifted || (!solid && !self.lens));
    if (glass && ready && !_glass) {
        _glass = backdrop();
        [self.layer insertSublayer:_glass atIndex:0];
    }
    if (glass && !ready && !_fallback) {
        _fallback = [[UIVisualEffectView alloc]
            initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        [self insertSubview:_fallback atIndex:0];
    }
    if (solid && !_fill) {
        _fill = [CALayer layer];
        _fill.cornerCurve = kCACornerCurveContinuous;
        [self.layer insertSublayer:_fill atIndex:_glass ? 1 : 0]; // below symbols and labels
    }
    if (resting && !_selected) {
        _selected = backdrop();
        _selected.masksToBounds = YES;
        _selected.cornerCurve = kCACornerCurveContinuous;
        [_selected setValue:@.25 forKey:@"scale"];
        [self.layer insertSublayer:_selected atIndex:_glass ? 1 : 0];
    }
    _fallback.hidden = !glass || ready;
    _fallback.frame = b;
    G16Round(_fallback, _radius);
    _glass.hidden = !glass || !ready;
    if (glass && ready)
        [self updateGlass];
    if ([pace isKindOfClass:CABasicAnimation.class] && glass && ready) {
        NSDictionary *from = @{
            @"bounds" : [NSValue valueWithCGRect:fromBounds], @"position" : [NSValue valueWithCGPoint:fromPosition],
            @"filters.glass.inputEncoreRadius" : fromRadius ?: @(_radius)
        };
        for (NSString *key in from) {
            CABasicAnimation *follow = [pace copy];
            follow.keyPath = key;
            follow.additive = NO;
            follow.fromValue = from[key];
            follow.toValue = [_glass valueForKeyPath:key];
            follow.byValue = nil;
            follow.delegate = nil;
            [_glass addAnimation:follow forKey:[@"g16." stringByAppendingString:key]];
        }
    }
    for (CALayer *layer in @[ _fill ?: NSNull.null, _selected ?: NSNull.null ]) {
        if ((id)layer == NSNull.null)
            continue;
        layer.frame = b;
        layer.cornerRadius = _radius;
        layer.opacity = !lifted && (layer == _fill ? solid != nil : resting);
    }
    _fill.backgroundColor = solid.CGColor;
    BOOL dark = _appliedStyle == UIUserInterfaceStyleDark;
    _fill.filters = _kind == G16KindFill     ? @[ G16Vibrant(1.5f, 1, .12f) ]
                    : _kind == G16KindValue  ? @[ G16Vibrant(.33f, .029f, .97f) ]
                    : _kind == G16KindAction ? @[ G16Vibrant(1, 1, (dark ? .11f : -.12f) * (_faint ? .45f : 1)) ]
                                             : nil;
    if (resting)
        _selected.filters = selectionFilters(_appliedStyle == UIUserInterfaceStyleDark);
    // A white knob or segment stands on its track with a soft shadow.
    BOOL raised = solid && !lifted && _style == G16Lens && !_flat;
    _fill.shadowColor = UIColor.blackColor.CGColor;
    _fill.shadowOpacity = raised ? .14 : 0;
    _fill.shadowRadius = 5;
    _fill.shadowOffset = CGSizeMake(0, 1);
    [CATransaction commit];
}
- (void)place:(CGRect)frame radius:(CGFloat)radius animate:(BOOL)animate {
    if (_appliedStyle != self.traitCollection.userInterfaceStyle)
        [self refresh:nil];
    BOOL moved = !CGPointEqualToPoint(self.center, CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame)));
    CGPoint center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    if (animate && moved && !CGRectIsEmpty(self.bounds)) {
        if (!G16RetargetTab(self, center))
            G16Animate(self.layer, @"position", [NSValue valueWithCGPoint:center], YES, NO);
    } else if (moved)
        self.center = center;
    if (!CGSizeEqualToSize(self.bounds.size, frame.size) || _radius != radius) {
        BOOL changed = _radius != radius;
        _radius = radius;
        self.bounds = (CGRect){CGPointZero, frame.size};
        if (changed)
            _lastSize = CGSizeZero;
        [self setNeedsLayout];
    }
}

// MARK: - Touch

// Both the model and a spring from the current value, straight on the filter in the render server.
- (void)animateGlow:(BOOL)on {
    double light[2];
    [self glow:light];
    NSArray *keys = @[ @"filters.glass.inputEncoreGlowAmount", @"filters.glass.inputEncoreGlowWhole" ];
    for (int i = 0; i < 2 && _glass.filters.count; i++) {
        id from = [(_glass.presentationLayer ?: _glass) valueForKeyPath:keys[i]] ?: @0;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [_glass setValue:@(light[i]) forKeyPath:keys[i]];
        if (G16CanMove()) {
            CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:keys[i]];
            fade.fromValue = from;
            fade.toValue = @(light[i]);
            fade.duration = on ? .18 : .45;
            fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
            [_glass addAnimation:fade forKey:keys[i]];
        }
        [CATransaction commit];
    }
}
- (void)shine:(CGFloat)amount at:(CGPoint)point {
    if (!_glass.filters.count)
        return;
    [self moveLight:point];
    [_glass setValue:@160 forKeyPath:@"filters.glass.inputEncoreGlowRadius"];
    [_glass setValue:@(.6 * amount) forKeyPath:@"filters.glass.inputEncoreGlowAmount"];
}
- (void)moveLight:(CGPoint)point {
    _touch = CGPointMake(point.x - CGRectGetMidX(self.bounds), point.y - CGRectGetMidY(self.bounds));
    if (_glass.hidden || !_glass.filters.count)
        return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_glass setValue:@(_touch.x) forKeyPath:@"filters.glass.inputEncoreGlowX"];
    [_glass setValue:@(_touch.y) forKeyPath:@"filters.glass.inputEncoreGlowY"];
    [CATransaction commit];
}
- (void)press:(BOOL)pressed at:(CGPoint)point {
    if (pressed)
        [self moveLight:point];
    // A release always counts, or the glass would never answer again.
    if (_pressed == pressed || (pressed && CGRectIsEmpty(self.bounds)))
        return;
    _pressed = pressed;
    if (pressed && _touched)
        _touched();
    NSUInteger generation = ++_generation;
    BOOL flex = G16Lift(self, pressed);
    if (!pressed && !flex && G16CanMove() && _style == G16Lens) {
        __weak typeof(self) weak = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, G16_HANG_TIME * NSEC_PER_SEC),
                       dispatch_get_main_queue(), ^{
                           ELG16Glass *glass = weak;
                           if (glass && glass->_generation == generation)
                               [glass applyPress:NO];
                       });
    } else
        [self applyPress:pressed];
}
- (void)applyPress:(BOOL)pressed {
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    if (w <= 0 || h <= 0) {
        G16StopFlex(self);
        return;
    }
    if (self.lens) {
        CALayer *face = _fill.opacity > 0 || !_selected ? _fill : _selected;
        float before = (face.presentationLayer ?: face).opacity;
        _lastSize = CGSizeZero;
        [self setNeedsLayout];
        [self layoutIfNeeded];
        if (face && G16CanMove()) {
            // The solid face dissolves into the lens and forms again on release.
            CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
            fade.fromValue = @(before);
            fade.toValue = @(face.opacity);
            fade.duration = pressed ? .16 : .28;
            [face addAnimation:fade forKey:@"g16.face"];
        }
    } else
        [self animateGlow:pressed];
    if (G16Lift(self, pressed))
        return;
    BOOL large = w > 160 || h > 96, move = pressed && G16CanMove();
    CGFloat scale = move ? (_style == G16Lens ? G16_THUMB_LIFT_HEIGHT / G16_THUMB_HEIGHT : (large ? 1.028 : 1.075)) : 1;
    if (_style == G16Lens) {
        CGFloat sx = move ? G16_THUMB_LIFT_WIDTH / G16_THUMB_WIDTH : 1;
        G16Animate(self.layer, @"transform", [NSValue valueWithCATransform3D:CATransform3DMakeScale(sx, scale, 1)],
                   pressed, large);
    } else
        G16Animate(self.layer, @"transform.scale", @(scale), pressed, large);
}
@end
