// Liquid Glass of iOS 26 for SwiftUI (Glass17.swift) and UIKit (GlassEffects.m).
//
// The glass itself is drawn by the compositor: tweak/glass adds a filter to backboardd, which bends, blurs and lights what is behind a CABackdropLayer with the
// numbers Apple uses (GlassRecipe.h). It tells in a notification's state that it is there. Without it, as in an exported app on a phone without Encore Lite, a
// blurred material with the same tint and outline takes its place: an unknown filter would draw nothing at all.
#import "GlassView.h"
#import "GlassRecipe.h"
#import <UIKit/UIGestureRecognizerSubclass.h>
#import <objc/runtime.h>
#include <notify.h>

@interface NSObject (EncoreFilter)
+ (id)filterWithType:(NSString *)type;
@end

static NSString *const kGlassChanged = @"EncoreGlassChanged";
static BOOL compositorHasGlass(void) {
    static int token = NOTIFY_TOKEN_INVALID;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        notify_register_dispatch("dev.px86.encore-lite.glass", &token, dispatch_get_main_queue(), ^(int t) { [NSNotificationCenter.defaultCenter postNotificationName:kGlassChanged object:nil]; });
    });
    uint64_t state = 0;
    return notify_get_state(token, &state) == NOTIFY_STATUS_OK && state == 1 && NSClassFromString(@"CABackdropLayer") && [NSClassFromString(@"CAFilter") respondsToSelector:@selector(filterWithType:)];
}

// MARK: - Springs

typedef struct { double x, v; } Spring;
// A damped spring, exact for any time step.
static void step(Spring *s, double to, double seconds, double period, double damping) {
    if (!(seconds > 0)) return;
    const double w = 2 * M_PI / period, k = damping * w, f = sqrt(fmax(0, w * w - k * k)), fade = exp(-k * seconds);
    const double a = fade * cos(f * seconds), b = fade * (f > 1e-6 ? sin(f * seconds) / f : seconds), y = s->x - to, v = s->v;
    s->x = to + (a + b * k) * y + b * v;
    s->v = (a - b * k) * v - w * w * b * y;
}
static double mixed(double a, double b, double t) { return a + (b - a) * t; }

// MARK: - Touches

// Sees the touches of a window and takes none: it never recognizes anything, holds nothing up and is not in anybody's way.
@interface EncoreGlassGroup ()
- (void)add:(EncoreGlassPlate *)plate;
- (void)drop:(EncoreGlassPlate *)plate;
- (void)changed;
@end
@interface EncoreGlassTouches : UIGestureRecognizer <UIGestureRecognizerDelegate>
@end
@interface EncoreGlassPlate ()
- (void)touch:(CGPoint)point began:(BOOL)began;
- (void)letGo;
- (void)drawJoined:(const CGRect *)rects radii:(const CGFloat *)radii count:(NSUInteger)count smoothness:(CGFloat)smoothness;
@property (nonatomic) BOOL joined;              // another one draws it
@property (nonatomic, readonly) CGFloat radius;
@property (nonatomic, readonly) BOOL capsule;
@property (nonatomic, readonly) CGAffineTransform stretch;     // under a finger, about its middle
@end
static NSHashTable<EncoreGlassPlate *> *plates;
@implementation EncoreGlassTouches {
    __weak EncoreGlassPlate *_pressed;
}
static UIView *hostOf(UIView *view) {
    for (UIView *v = view; v; v = v.superview) if ([NSStringFromClass(v.class) containsString:@"HostingView"]) return v;
    return view.window;
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other { return NO; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)own shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other { return YES; }
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject; UIView *hit = touch.view; EncoreGlassPlate *best = nil;
    for (EncoreGlassPlate *plate in plates) {
        if (!plate.interactive || plate.window != self.view || plate.hidden || !CGRectContainsPoint(plate.bounds, [touch locationInView:plate])) continue;
        UIView *around = plate.moved ?: hostOf(plate);
        // Not through something that lies over it, such as a sheet.
        if (hit && !([hit isDescendantOfView:around] || [around isDescendantOfView:hit])) continue;
        if (!best || plate.bounds.size.width * plate.bounds.size.height < best.bounds.size.width * best.bounds.size.height) best = plate;
    }
    [_pressed letGo];
    _pressed = best;
    [best touch:[touch locationInView:best] began:YES];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [_pressed touch:[touches.anyObject locationInView:_pressed] began:NO]; }
- (void)over { [_pressed letGo]; _pressed = nil; self.state = UIGestureRecognizerStateFailed; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self over]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self over]; }
- (void)reset { [super reset]; [_pressed letGo]; _pressed = nil; }
@end
static void watch(UIWindow *window) {
    static char key;
    if (!window || objc_getAssociatedObject(window, &key)) return;
    EncoreGlassTouches *touches = [[EncoreGlassTouches alloc] initWithTarget:nil action:NULL];
    touches.cancelsTouchesInView = touches.delaysTouchesBegan = touches.delaysTouchesEnded = NO;
    touches.delegate = touches;
    objc_setAssociatedObject(window, &key, touches, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [window addGestureRecognizer:touches];
}

// MARK: - Groups

@interface EncoreGlassTick : NSObject { @public void (^_block)(void); } @end
@implementation EncoreGlassTick
- (void)fire { _block(); }
@end

typedef struct { CGRect rect; CGFloat radius; } Piece;
static CGFloat apart(CGRect a, CGRect b) {
    return hypot(MAX(0, MAX(CGRectGetMinX(a) - CGRectGetMaxX(b), CGRectGetMinX(b) - CGRectGetMaxX(a))), MAX(0, MAX(CGRectGetMinY(a) - CGRectGetMaxY(b), CGRectGetMinY(b) - CGRectGetMaxY(a))));
}

@implementation EncoreGlassGroup {
    NSHashTable<EncoreGlassPlate *> *_members;
    CADisplayLink *_link;
    CFTimeInterval _busy;
    NSUInteger _seen;
}
- (instancetype)init { if ((self = [super init])) _members = [NSHashTable weakObjectsHashTable]; return self; }
- (void)dealloc { [_link invalidate]; }
- (void)add:(EncoreGlassPlate *)plate { [_members addObject:plate]; [self changed]; }
- (void)drop:(EncoreGlassPlate *)plate { [_members removeObject:plate]; [plate drawJoined:NULL radii:NULL count:0 smoothness:0]; plate.joined = NO; [self changed]; }
- (void)setSpacing:(CGFloat)spacing { if (_spacing != spacing) { _spacing = spacing; [self changed]; } }
- (void)changed {
    _busy = CACurrentMediaTime() + .6;
    if (_members.allObjects.count < 2) { [_link invalidate]; _link = nil; return; }
    if (!_link) {
        __weak EncoreGlassGroup *weak = self;
        EncoreGlassTick *tick = [EncoreGlassTick new];
        tick->_block = ^{ [weak look]; };
        _link = [CADisplayLink displayLinkWithTarget:tick selector:@selector(fire)];
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
    _link.preferredFramesPerSecond = 0;
}
// SwiftUI moves the views that hold the pieces, of which a piece is not told. So their places are looked at: with every frame while something changes, and now and
// then at rest.
- (void)look {
    NSMutableArray<EncoreGlassPlate *> *shown = [NSMutableArray array];
    for (EncoreGlassPlate *plate in _members) if (plate.window && !plate.hidden && plate.alpha > .02 && !CGRectIsEmpty(plate.bounds) && shown.count < 24) [shown addObject:plate];
    const NSUInteger count = shown.count;
    UIWindow *window = shown.firstObject.window;
    CALayer *ground = window.layer.presentationLayer ?: window.layer;
    CGRect (^placeOf)(EncoreGlassPlate *) = ^(EncoreGlassPlate *plate) { CALayer *layer = plate.layer.presentationLayer ?: plate.layer; 
        CGRect r = [layer convertRect:layer.bounds toLayer:ground];
        if (plate.moved) return r;              // which its layer has in it
        const CGAffineTransform t = plate.stretch; const CGFloat w = r.size.width * t.a, h = r.size.height * t.d;
        return CGRectMake(CGRectGetMidX(r) - w / 2 + t.tx, CGRectGetMidY(r) - h / 2 + t.ty, w, h);
    };
    NSUInteger hash = count;
    for (EncoreGlassPlate *plate in shown) {
        const CGRect r = placeOf(plate);
        hash += (NSUInteger)(__bridge void *)plate ^ (((NSUInteger)(long)(r.origin.x * 8) * 7 + (NSUInteger)(long)(r.origin.y * 8) * 13 + (NSUInteger)(long)(r.size.width * 8) * 17 + (NSUInteger)(long)(r.size.height * 8)) * 31);
    }
    const CFTimeInterval now = CACurrentMediaTime();
    if (hash == _seen && now > _busy) { _link.preferredFramesPerSecond = 10; return; }
    if (hash != _seen) { _seen = hash; _busy = now + .6; _link.preferredFramesPerSecond = 0; }
    // The lowest of those that flow together draws them all, or it would cover what lies on the others.
    NSMapTable<EncoreGlassPlate *, NSIndexPath *> *depths = [NSMapTable strongToStrongObjectsMapTable];
    for (EncoreGlassPlate *plate in shown) {
        NSUInteger way[64], n = 64;
        for (UIView *v = plate; v.superview && n > 0; v = v.superview) way[--n] = [v.superview.subviews indexOfObjectIdenticalTo:v];
        [depths setObject:[NSIndexPath indexPathWithIndexes:way + n length:64 - n] forKey:plate];
    }
    [shown sortUsingComparator:^NSComparisonResult(EncoreGlassPlate *a, EncoreGlassPlate *b) { return [[depths objectForKey:a] compare:[depths objectForKey:b]]; }];
    Piece pieces[24]; NSUInteger owner[24], set[24];
    for (NSUInteger i = 0; i < count; i++) { pieces[i] = (Piece){placeOf(shown[i]), shown[i].radius}; owner[i] = set[i] = i; }
    // One shape around all with the same ID.
    for (NSUInteger i = 0; i < count; i++) for (NSUInteger j = 0; j < i && owner[i] == i; j++) {
        if (owner[j] != j || !shown[i].unionID || ![shown[i].unionID isEqual:shown[j].unionID]) continue;
        owner[i] = j;
        pieces[j].rect = CGRectUnion(pieces[j].rect, pieces[i].rect);
        if (shown[j].capsule) pieces[j].radius = MIN(pieces[j].rect.size.width, pieces[j].rect.size.height) / 2;
    }
    // Those of one look that are near each other, at most four: what the filter takes.
    NSUInteger size[24]; for (NSUInteger i = 0; i < count; i++) size[i] = owner[i] == i;
    for (NSUInteger i = 0; i < count; i++) for (NSUInteger j = 0; j < i; j++) {
        if (owner[i] != i || owner[j] != j || set[i] == set[j] || size[set[i]] + size[set[j]] > 4 || apart(pieces[i].rect, pieces[j].rect) >= _spacing) continue;
        EncoreGlassPlate *a = shown[i], *b = shown[j];
        if (a.clear != b.clear || a.prominent != b.prominent || !(a.tint == b.tint || [a.tint isEqual:b.tint])) continue;
        const NSUInteger to = MIN(set[i], set[j]), from = MAX(set[i], set[j]);
        size[to] += size[from];
        for (NSUInteger k = 0; k < count; k++) if (set[k] == from) set[k] = to;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < count; i++) {
        CGRect rects[4]; CGFloat radii[4]; NSUInteger n = 0; BOOL wider = NO;
        if (owner[i] == i && set[i] == i) for (NSUInteger k = 0; k < count; k++) {
            if (set[k] == i && owner[k] == k && n < 4) { rects[n] = [shown[i].layer convertRect:pieces[k].rect fromLayer:window.layer]; radii[n++] = pieces[k].radius; }
            wider |= owner[k] == i && k != i;
        }
        const BOOL leads = n > 1 || wider;
        shown[i].joined = !(owner[i] == i && set[i] == i);
        [shown[i] drawJoined:leads ? rects : NULL radii:leads ? radii : NULL count:leads ? n : 0 smoothness:_spacing];
    }
    [CATransaction commit];
}
@end

// MARK: - The plate

@implementation EncoreGlassPlate {
    CALayer *_glass;                    // the backdrop with the filter, larger than the shape by _margin
    UIView *_plain;                     // without the compositor's half
    CAShapeLayer *_cut;                 // of an outline that is no rounded rectangle
    CGSize _size; CGFloat _top, _low, _margin; BOOL _odd, _drawn, _isCapsule;
    CGRect _all; CGRect _rects[4]; CGFloat _radii[4]; NSUInteger _count; CGFloat _smoothness;
    Spring _lift, _x, _y;
    CGPoint _start, _at; BOOL _down; CFTimeInterval _last, _until;
    CADisplayLink *_link;
    CATransform3D _applied;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.userInteractionEnabled = NO;
    self.accessibilityElementsHidden = YES;
    self.opaque = NO;
    _applied = CATransform3DIdentity;
    if (!plates) plates = [NSHashTable weakObjectsHashTable];
    [plates addObject:self];
    for (NSString *event in @[kGlassChanged, UIAccessibilityReduceTransparencyStatusDidChangeNotification, UIAccessibilityDarkerSystemColorsStatusDidChangeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:event object:nil];
    return self;
}
- (void)dealloc { [NSNotificationCenter.defaultCenter removeObserver:self]; [_link invalidate]; }
- (void)refresh { _drawn = NO; [self setNeedsLayout]; }
- (void)setClear:(BOOL)on { if (_clear != on) { _clear = on; [self refresh]; } }
- (void)setProminent:(BOOL)on { if (_prominent != on) { _prominent = on; [self refresh]; } }
- (void)setTint:(UIColor *)tint { if (_tint != tint && ![_tint isEqual:tint]) { _tint = [tint copy]; [self refresh]; } }
- (void)setOutline:(CGPathRef (^)(CGRect))outline { _outline = [outline copy]; _size = CGSizeZero; [self refresh]; }
- (void)setInteractive:(BOOL)on { _interactive = on; if (on) watch(self.window); }
- (void)setGroup:(EncoreGlassGroup *)group {
    if (_group == group) return;
    [_group drop:self];
    _group = group;
    if (self.window) [group add:self];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (self.window) {
        if (_interactive) watch(self.window);
        [_group add:self];
        [self refresh];
    } else { [_group drop:self]; [self rest]; }
}
- (void)traitCollectionDidChange:(UITraitCollection *)before { [super traitCollectionDidChange:before]; [self refresh]; }
- (void)tintColorDidChange { [super tintColorDidChange]; if (_prominent) [self refresh]; }
- (void)setJoined:(BOOL)joined { if (_joined != joined) { _joined = joined; _glass.opacity = joined ? 0 : 1; _plain.alpha = joined ? 0 : 1; } }
- (CGFloat)radius { return MAX(_top, _low); }
- (BOOL)capsule { return _isCapsule; }
- (CGAffineTransform)stretch { return CATransform3DGetAffineTransform(_applied); }

// How round the corners of an outline are, or that it is something else.
static CGFloat cornerAt(CGPathRef path, CGPoint corner, CGFloat dx, CGFloat dy, CGFloat most) {
    CGFloat out = 0, in = most;
    if (CGPathContainsPoint(path, NULL, CGPointMake(corner.x + dx * .02, corner.y + dy * .02), false)) return 0;
    for (int i = 0; i < 18; i++) {
        const CGFloat middle = (out + in) / 2;
        if (CGPathContainsPoint(path, NULL, CGPointMake(corner.x + dx * middle, corner.y + dy * middle), false)) in = middle; else out = middle;
    }
    return in / (1 - M_SQRT1_2);
}
- (CGRect)measure {
    CGRect box = self.bounds;
    const CGFloat most = MIN(box.size.width, box.size.height) / 2;
    _odd = NO;
    CGPathRef path = _outline ? _outline(box) : NULL;
    if (!path) {
        CGFloat given = _cornerSource.cornerRadius;
        const CACornerMask corners = given > 0 ? _cornerSource.maskedCorners : 15;
        _isCapsule = given <= 0 || given >= most - .5;
        given = given > 0 ? MIN(given, most) : most;
        _top = corners & (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner) ? given : 0;
        _low = corners & (kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner) ? given : 0;
        return box;
    }
    const CGRect bounds = CGPathGetPathBoundingBox(path);
    if (!CGRectIsEmpty(bounds) && !CGRectIsInfinite(bounds)) box = bounds;
    const CGFloat half = MIN(box.size.width, box.size.height) / 2, x0 = CGRectGetMinX(box), x1 = CGRectGetMaxX(box), y0 = CGRectGetMinY(box), y1 = CGRectGetMaxY(box);
    const CGFloat tl = cornerAt(path, CGPointMake(x0, y0), 1, 1, half), tr = cornerAt(path, CGPointMake(x1, y0), -1, 1, half),
                  bl = cornerAt(path, CGPointMake(x0, y1), 1, -1, half), br = cornerAt(path, CGPointMake(x1, y1), -1, -1, half);
    // Its edges have to be straight between the corners, too.
    BOOL plain = fabs(tl - tr) < 1.5 && fabs(bl - br) < 1.5 && MAX(tl, bl) < half + 2;
    for (int i = -1; i <= 1 && plain; i++) {
        const CGFloat w = MAX(0, box.size.width / 2 - MAX(tl, bl)) * .9 * i, h = MAX(0, box.size.height / 2 - MAX(tl, bl)) * .9 * i, cx = CGRectGetMidX(box), cy = CGRectGetMidY(box);
        for (NSValue *v in @[[NSValue valueWithCGPoint:CGPointMake(cx + w, y0 + .4)], [NSValue valueWithCGPoint:CGPointMake(cx + w, y1 - .4)], [NSValue valueWithCGPoint:CGPointMake(x0 + .4, cy + h)], [NSValue valueWithCGPoint:CGPointMake(x1 - .4, cy + h)]])
            plain = plain && CGPathContainsPoint(path, NULL, v.CGPointValue, false);
    }
    _odd = !plain;
    _top = plain ? MIN(tl, half) : 0;
    _low = plain ? MIN(bl, half) : 0;
    _isCapsule = plain && MIN(tl, bl) > half - 1;
    if (_odd) {
        if (!_cut) _cut = [CAShapeLayer layer];
        _cut.path = path;
        self.layer.mask = _cut;
    } else if (_cut) { self.layer.mask = nil; _cut = nil; }
    CGPathRelease(path);
    return box;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    const CGFloat given = _cornerSource.cornerRadius;
    static char key; NSNumber *before = objc_getAssociatedObject(self, &key);
    if (_drawn && CGSizeEqualToSize(_size, self.bounds.size) && (!_cornerSource || before.doubleValue == given)) return;
    objc_setAssociatedObject(self, &key, @(given), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _size = self.bounds.size;
    if (_size.width < 1 || _size.height < 1) return;
    _drawn = YES;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self draw:[self measure]];
    [CATransaction commit];
    [_group changed];
}
- (UIColor *)shownTint {
    UIColor *tint = _tint ?: _prominent ? (_moved ?: self).tintColor : nil;
    return [tint resolvedColorWithTraitCollection:self.traitCollection];
}
- (void)draw:(CGRect)box {
    const BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark, solid = UIAccessibilityIsReduceTransparencyEnabled();
    UIColor *tint = [self shownTint];
    if (solid || !compositorHasGlass()) { [self drawPlain:box dark:dark solid:solid tint:tint]; return; }
    [_plain removeFromSuperview]; _plain = nil;
    if (!_glass) {
        _glass = [NSClassFromString(@"CABackdropLayer") layer];
        [_glass setValue:@1 forKey:@"scale"];
        _glass.opacity = _joined ? 0 : 1;
        [self.layer insertSublayer:_glass atIndex:0];
    }
    CGRect all = box; double half = MIN(box.size.width, box.size.height) / 2;
    for (NSUInteger i = 0; i < _count; i++) {
        all = i ? CGRectUnion(all, _rects[i]) : _rects[i];
        half = i ? MIN(half, MIN(_rects[i].size.width, _rects[i].size.height) / 2) : MIN(_rects[i].size.width, _rects[i].size.height) / 2;
    }
    NSMutableDictionary<NSString *, NSNumber *> *v = encoreGlassInputs(_clear, dark, half);
    if (UIAccessibilityDarkerSystemColorsEnabled()) {
        if (dark) v[@"inputFaceColorMatrixWhite"] = @(.55); else v[@"inputEncoreFaceFill"] = @.6;
    }
    CGFloat c[4];
    if ([tint getRed:&c[0] green:&c[1] blue:&c[2] alpha:&c[3]] && c[3] > 0) {
        const double rgb[3] = {c[0], c[1], c[2]}; float rows[12];
        encoreTintMatrix(rgb, dark, _clear, rows);
        for (int i = 0; i < 12; i++) v[[NSString stringWithFormat:@"inputEncoreTint%d", i]] = @(rows[i]);
        v[@"inputEncoreTintOpacity"] = @(c[3]);
    }
    double (^at)(NSString *) = ^(NSString *name) { return v[name].doubleValue; };
    const double shadow = at(@"inputShadowOpacity") > 0 ? 2 * at(@"inputShadowRadius") + 8 : 0, ring = at(@"inputRingShadowOpacity") > 0 ? 2.83 * at(@"inputRingShadowBlurRadius") + 8 : 0;
    _margin = ceil(MAX(2, MAX(shadow, ring)));
    // Glass bends in what lies past its edge, and a blur reaches a little further. The blur's own rule for that is asked through its radius.
    const double reach = MAX(at(@"inputRefractionOpacity") > 0 ? at(@"inputOuterRefractionAmount") : 0, 3 * at(@"inputBlurRadius")) - _margin;
    id filter = [NSClassFromString(@"CAFilter") filterWithType:@"encoreGlass"];
    [filter setValue:@"glass" forKey:@"name"];
    for (NSString *name in v) [filter setValue:v[name] forKey:name];
    [filter setValue:@(_top) forKey:@"inputEncoreRadius"];
    [filter setValue:@(_low > 0 ? _low : .01) forKey:@"inputEncoreRadiusLow"];
    [filter setValue:@(_margin) forKey:@"inputEncoreInsetX"];
    [filter setValue:@(_margin) forKey:@"inputEncoreInsetY"];
    [filter setValue:@(MAX(1, reach / 2.8)) forKey:@"inputRadius"];
    [filter setValue:@(MIN(80, .75 * MIN(all.size.width, all.size.height))) forKey:@"inputEncoreGlowRadius"];
    if (_count) {
        static const char names[] = "XYWHR";
        for (NSUInteger i = 0; i < _count; i++) {
            const double values[] = {CGRectGetMidX(_rects[i]) - CGRectGetMidX(all), CGRectGetMidY(_rects[i]) - CGRectGetMidY(all), _rects[i].size.width / 2, _rects[i].size.height / 2, _radii[i]};
            for (int j = 0; j < 5; j++) [filter setValue:@(values[j]) forKey:[NSString stringWithFormat:@"inputEncoreM%d%c", (int)i, names[j]]];
        }
        [filter setValue:@(_count) forKey:@"inputEncoreMembers"];
        [filter setValue:@(MAX(.01, _smoothness)) forKey:@"inputEncoreSmoothness"];
    }
    _all = all;
    _glass.filters = @[filter];
    _glass.frame = CGRectInset(all, -_margin, -_margin);
    [self light];
}
- (void)drawPlain:(CGRect)box dark:(BOOL)dark solid:(BOOL)solid tint:(UIColor *)tint {
    [_glass removeFromSuperlayer]; _glass = nil;
    [_plain removeFromSuperview];
    UIView *color = [UIView new];
    if (solid) { _plain = [UIView new]; _plain.backgroundColor = [UIColor colorWithWhite:dark ? .13 : .97 alpha:1]; [_plain addSubview:color]; }
    else {
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:_clear ? UIBlurEffectStyleSystemUltraThinMaterial : UIBlurEffectStyleSystemMaterial]];
        [blur.contentView addSubview:color]; _plain = blur;
    }
    _plain.userInteractionEnabled = NO;
    _plain.frame = box; color.frame = _plain.bounds;
    color.backgroundColor = solid ? tint : [tint colorWithAlphaComponent:CGColorGetAlpha(tint.CGColor) * .8];
    _plain.layer.cornerRadius = MAX(_top, _low);
    _plain.layer.cornerCurve = kCACornerCurveContinuous;
    _plain.layer.maskedCorners = (_top > 0 ? kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner : 0) | (_low > 0 ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : 0);
    _plain.clipsToBounds = YES;
    _plain.layer.borderWidth = 1 / MAX(1, self.traitCollection.displayScale);
    _plain.layer.borderColor = [UIColor colorWithWhite:1 alpha:dark ? .22 : .5].CGColor;
    _plain.alpha = _joined ? 0 : 1;
    [self insertSubview:_plain atIndex:0];
}
- (void)drawJoined:(const CGRect *)rects radii:(const CGFloat *)radii count:(NSUInteger)count smoothness:(CGFloat)smoothness {
    BOOL same = count == _count && (!count || _smoothness == smoothness);
    for (NSUInteger i = 0; i < count; i++) { same = same && CGRectEqualToRect(rects[i], _rects[i]) && radii[i] == _radii[i]; }
    if (same) return;
    for (NSUInteger i = 0; i < count; i++) { _rects[i] = rects[i]; _radii[i] = radii[i]; }
    _count = count; _smoothness = smoothness;
    if (!_moved) self.layer.sublayerTransform = count || _joined ? CATransform3DIdentity : _applied;
    if (_glass && _size.width >= 1) [self draw:[self measure]];
}

// MARK: Under a finger

- (void)touch:(CGPoint)point began:(BOOL)began {
    _at = point;
    if (began) { _start = point; _down = YES; }
    _until = CACurrentMediaTime() + 1.5;
    if (!_link) {
        __weak EncoreGlassPlate *weak = self;
        EncoreGlassTick *tick = [EncoreGlassTick new];
        tick->_block = ^{ [weak move]; };
        _link = [CADisplayLink displayLinkWithTarget:tick selector:@selector(fire)];
        if (@available(iOS 15, *)) _link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
        [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        _last = CACurrentMediaTime();
    }
    [self light];
}
- (void)letGo { if (_down) { _down = NO; _until = CACurrentMediaTime() + 1.5; [self light]; } }
// A disc of light under the finger, and a faint one on all of it. Large glass is lit less.
- (void)light {
    if (!_glass.filters.count) return;
    const double size = encoreUnit((MAX(_all.size.width, _all.size.height) - 96) / 64);
    const double values[] = {_down ? 1 - .793 * size : 0, _down ? 1 - .934 * size : 0};
    NSString *const names[] = {@"filters.glass.inputEncoreGlowAmount", @"filters.glass.inputEncoreGlowWhole"};
    for (int i = 0; i < 2; i++) {
        CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:names[i]];
        fade.fromValue = [_glass.presentationLayer ?: _glass valueForKeyPath:names[i]];
        fade.toValue = @(values[i]);
        fade.duration = _down ? .12 : .35;
        [_glass setValue:@(values[i]) forKeyPath:names[i]];
        if (![fade.fromValue isEqual:fade.toValue]) [_glass addAnimation:fade forKey:names[i]];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [_glass setValue:@(_at.x - CGRectGetMidX(_all)) forKeyPath:@"filters.glass.inputEncoreGlowX"];
    [_glass setValue:@(_at.y - CGRectGetMidY(_all)) forKeyPath:@"filters.glass.inputEncoreGlowY"];
    [CATransaction commit];
}
// Glass grows by 16 points (by 4 if it is large) and leans towards the finger: settings of iOS 27.3's own controls, measured for Glass16.
- (void)move {
    const CFTimeInterval now = CACurrentMediaTime(), dt = MIN(.1, MAX(0, now - _last));
    _last = now;
    const double w = self.bounds.size.width, h = self.bounds.size.height, most = MAX(w, h);
    if (!self.window || most < 1 || UIAccessibilityIsReduceMotionEnabled()) { [self rest]; return; }
    const double f = encoreUnit((most - 96) / 64);
    const double period = _down ? mixed(.262, .314, f) : mixed(.4, .36, f), damping = _down ? .625 : mixed(.375, .6, f);
    step(&_lift, _down, dt, period, damping);
    step(&_x, _down ? _at.x - _start.x : 0, dt, period, damping);
    step(&_y, _down ? _at.y - _start.y : 0, dt, period, damping);
    if (!_down && now > _until && fabs(_lift.x) < .002 && fabs(_x.x) < .3 && fabs(_y.x) < .3) { [self rest]; return; }
    const double scale = 1 + _lift.x * mixed(16, 4, f) / most, follow = mixed(.0325, .016, f);
    const double strain = MAX(-.1, MIN(.1, (fabs(_x.x) - fabs(_y.x)) * mixed(.000345, .00006, f)));
    [self applyX:scale * (1 + strain) y:scale * (1 - strain) dx:_x.x * follow dy:_y.x * follow];
}
- (void)rest {
    [_link invalidate]; _link = nil;
    _lift = _x = _y = (Spring){0};
    if (_down) { _down = NO; [self light]; }
    [self applyX:1 y:1 dx:0 dy:0];
}
- (void)applyX:(CGFloat)x y:(CGFloat)y dx:(CGFloat)dx dy:(CGFloat)dy {
    const CATransform3D t = CATransform3DMakeAffineTransform(CGAffineTransformMake(x, 0, 0, y, dx, dy));
    if (CATransform3DEqualToTransform(t, _applied)) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    CALayer *layer = _moved.layer;
    // SwiftUI sets the frame of this view again and again, which would take a transform of the view itself back. What is drawn for a group has it in its places.
    if (!layer) self.layer.sublayerTransform = _count || _joined ? CATransform3DIdentity : t;
    else if (CATransform3DEqualToTransform(layer.sublayerTransform, _applied)) layer.sublayerTransform = t;     // or else it is the app's own
    _applied = t;
    [CATransaction commit];
    if (_motion) _motion(x, y, dx, dy);
    [_group changed];
}
@end

// MARK: - For Swift, which passes whole words

#define HIDDEN __attribute__((visibility("hidden")))
HIDDEN UIView *encoreGlassMake(void) { return [[EncoreGlassPlate alloc] initWithFrame:CGRectZero]; }
HIDDEN id encoreGlassGroupMake(void) { return [EncoreGlassGroup new]; }
HIDDEN void encoreGlassGroupSet(id group, double spacing) { ((EncoreGlassGroup *)group).spacing = spacing; }
// look: 1 clear, 2 prominent, 4 interactive
HIDDEN void encoreGlassSet(UIView *view, long look, UIColor *tint, id group, id unionID, CGPathRef (^outline)(CGRect), void (^motion)(CGFloat, CGFloat, CGFloat, CGFloat)) {
    EncoreGlassPlate *plate = (EncoreGlassPlate *)view;
    plate.clear = look & 1; plate.prominent = (look & 2) != 0; plate.interactive = (look & 4) != 0; plate.tint = tint; plate.motion = motion; plate.outline = outline;
    plate.group = group;
    if (plate.unionID != unionID && ![plate.unionID isEqual:unionID]) { plate.unionID = unionID; [plate.group changed]; }
}
