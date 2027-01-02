#import "G16.h"
#import "G16Metrics.h"
#import <objc/message.h>

// A menu of iOS 27 is a drop of glass that falls out of its button: round at first, with the blurred menu
// inside, then wider than the menu for a moment before it settles. It goes back the same way, empty.
//
// UIKit keeps its transition, its timing and its end state. Its scaling is replaced by one display link that
// moves the drop, a mask of the same shape over the menu, and the focus of what is inside.

@interface NSObject (G16MenuFilter)
+ (id)filterWithType:(NSString *)type;
@end

static double at(const double *times, const double *values, int count, double t) {
    if (t <= times[0])
        return values[0];
    for (int i = 1; i < count; i++)
        if (t < times[i]) {
            double x = (t - times[i - 1]) / (times[i] - times[i - 1]);
            x = x * x * (3 - 2 * x) * .5 + x * .5; // softens the corners between the measured moments
            return values[i - 1] + (values[i] - values[i - 1]) * x;
        }
    return values[count - 1];
}

static void still(CALayer *layer, int depth) {
    [layer removeAllAnimations];
    if (depth)
        for (CALayer *child in layer.sublayers)
            still(child, depth - 1);
}
@interface ELG16MenuDrop : NSObject
@property (weak) UIView *menu, *button;
@property UIView *host; // where the drop lives
@property CGRect source, target; // in the host
@property BOOL closing;
@property CGFloat radius;
@end
@implementation ELG16MenuDrop {
    CADisplayLink *_link;
    CFTimeInterval _start;
    ELG16Glass *_drop;
    __weak ELG16Glass *_face;
    CAShapeLayer *_mask;
    id _keep;
    NSMutableArray<NSArray *> *_inks;
}
// Vibrant inks shift what lies behind them. Inside of the moving, blurred menu there is nothing.
- (void)lift:(CALayer *)layer {
    if ([layer.delegate isKindOfClass:ELG16Glass.class])
        return;
    if (layer != _menu.layer && layer.filters.count) {
        [_inks addObject:@[ layer, layer.filters ]];
        layer.filters = nil;
    }
    for (CALayer *child in layer.sublayers)
        [self lift:child];
}
- (void)begin {
    _drop = [[ELG16Glass alloc] initWithStyle:G16Panel];
    _drop.faceShape = G16MenuFace;
    CGRect area = CGRectInset(CGRectUnion(_source, _target), -50, -50);
    if (_menu && _menu.superview == _host)
        [_host insertSubview:_drop belowSubview:_menu];
    else
        [_host addSubview:_drop];
    [UIView performWithoutAnimation:^{
        [self->_drop place:area radius:0 animate:NO];
        self->_drop.half = MIN(self->_target.size.width, self->_target.size.height) / 2;
        [self->_drop layoutIfNeeded];
    }];
    _keep = self;
    _start = CACurrentMediaTime();
    if (!_closing) {
        _inks = [NSMutableArray array];
        [self lift:_menu.layer];
        _mask = [CAShapeLayer layer];
        _menu.layer.mask = _mask;
        id blur = [NSClassFromString(@"CAFilter") filterWithType:@"gaussianBlur"];
        [blur setValue:@12 forKey:@"inputRadius"];
        [blur setValue:@"focus" forKey:@"name"];
        if (blur)
            _menu.layer.filters = @[ blur ];
    }
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step)];
    if (@available(iOS 15, *))
        _link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [self step];
}
- (void)finish {
    [_link invalidate];
    _link = nil;
    [_drop removeFromSuperview];
    for (NSArray *ink in _inks)
        if (![(CALayer *)ink[0] filters].count)
            [(CALayer *)ink[0] setFilters:ink[1]];
    UIView *menu = _menu;
    menu.layer.mask = nil;
    menu.layer.filters = nil;
    if (!_closing) {
        menu.layer.opacity = 1;
        menu.layer.sublayerTransform = CATransform3DIdentity;
    }
    _face.joined = NO;
    // The button stays away for as long as its menu is open.
    _button.layer.transform = CATransform3DIdentity;
    _button.layer.opacity = _closing || !menu.window ? 1 : 0;
    _keep = nil;
}
static ELG16Glass *faceIn(UIView *view, int depth) {
    for (UIView *child in view.subviews) {
        if ([child isKindOfClass:ELG16Glass.class] && ((ELG16Glass *)child).faceShape == G16MenuFace)
            return (ELG16Glass *)child;
        ELG16Glass *found = depth ? faceIn(child, depth - 1) : nil;
        if (found)
            return found;
    }
    return nil;
}
- (void)step {
    double t = CACurrentMediaTime() - _start;
    if (t > (_closing ? .36 : .42) || !(_host.window || [_host isKindOfClass:UIWindow.class]) || (!_closing && !_menu.window)) {
        [self finish];
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _closing ? [self shrink:t] : [self grow:t];
    [CATransaction commit];
}
- (void)drop:(CGRect)shape radius:(CGFloat)radius {
    radius = MIN(radius, MIN(shape.size.width, shape.size.height) / 2);
    [_drop join:&shape radii:&radius count:1 smoothness:0];
}
- (void)grow:(double)t {
    // The menu's glass appears with its first layout. The drop stands in for it.
    if (!_face) {
        _face = faceIn(_menu, 5);
        _face.joined = YES;
    }
    static const double times[] = {0, .04, .075, .105, .13, .16, .215, .27, .33, .4};
    static const double x[] = {0, .35, .56, .62, .8, .94, 1, 1, 1, 1}, y[] = {0, .55, .91, .95, 1, 1, 1, 1, 1, 1},
                        fall[] = {0, 0, 0, 0, .05, .128, .05, .012, 0, 0}, w[] = {.3, .38, .56, .62, .8, .92, 1, 1.02, 1.004, 1},
                        h[] = {.2, .36, .6, .66, .82, .925, 1, 1.024, 1.004, 1};
#define AT(a) at(times, a, 10, t)
    CGFloat width = _target.size.width * AT(w), height = _target.size.height * AT(h);
    CGFloat shortest = MIN(_target.size.width, _target.size.height);
    // Long menus start as a drop too.
    if (t < .16) {
        width = MIN(width, shortest * 1.05);
        height = MIN(height, MAX(shortest, _target.size.height * (t - .1) / .06));
    }
    CGPoint from = CGPointMake(CGRectGetMidX(_source), CGRectGetMidY(_source)), to = CGPointMake(CGRectGetMidX(_target), CGRectGetMidY(_target));
    CGPoint middle = CGPointMake(from.x + (to.x - from.x) * AT(x), from.y + (to.y - from.y) * AT(y) + MIN(40, shortest * AT(fall)) * (to.y < from.y ? -1 : 1));
    CGRect shape = CGRectMake(middle.x - width / 2, middle.y - height / 2, width, height);
    double square = G16Clamp((t - .15) / .1, 0, 1);
    CGFloat round = MIN(width, height) / 2, radius = round + (_radius - round) * square;
    [self drop:shape radius:radius];
    _drop.layer.opacity = G16Clamp((t - .02) / .05, 0, 1);
    static const double frost[] = {0, .05, .12, .3, .6, .85, 1, 1, 1, 1};
    [_drop thin:AT(frost)];

    UIView *menu = _menu;
    if (t < .06) {
        // Rows that were outside of the small menu arrive with animations of their own.
        [UIView performWithoutAnimation:^{ [menu layoutIfNeeded]; }];
        still(menu.layer, 12);
    }
    menu.layer.opacity = 1;
    double scale = t < .16 ? 1 + .17 * G16Clamp((t - .06) / .1, 0, 1) : 1 + .17 * (1 - G16Clamp((t - .16) / .12, 0, 1));
    // Inside, the middle of the menu stays with the middle of the drop.
    CGPoint center = CGPointMake(CGRectGetMidX(_target), CGRectGetMidY(_target));
    CGPoint anchor = CGPointMake(menu.bounds.size.width * (.5 - menu.layer.anchorPoint.x), menu.bounds.size.height * (.5 - menu.layer.anchorPoint.y));
    CATransform3D inside = CATransform3DMakeTranslation(middle.x - center.x + anchor.x, middle.y - center.y + anchor.y, 0);
    inside = CATransform3DScale(inside, scale, scale, 1);
    menu.layer.sublayerTransform = CATransform3DTranslate(inside, -anchor.x, -anchor.y, 0);
    CGRect hole = [_host convertRect:shape toView:menu];
    _mask.frame = menu.bounds;
    _mask.path = [UIBezierPath bezierPathWithRoundedRect:hole cornerRadius:MIN(radius, MIN(hole.size.width, hole.size.height) / 2)].CGPath;
    _mask.opacity = G16Clamp((t - .04) / .08, 0, 1);
    static const double sharp[] = {12, 12, 9, 7, 5, 3, 1, 0, 0, 0};
    [menu.layer setValue:@(AT(sharp)) forKeyPath:@"filters.focus.inputRadius"];
    // The button is drawn into the drop.
    double gone = G16Clamp(t / .06, 0, 1);
    _button.layer.transform = CATransform3DMakeScale(1 - .2 * gone, 1 - .2 * gone, 1);
    _button.layer.opacity = 1 - gone;
}
- (void)shrink:(double)t {
    static const double times[] = {0, .05, .09, .14, .2, .25};
    static const double way[] = {0, .02, .06, .35, .9, 1}, w[] = {1, .85, .57, .45, 0, 0}, h[] = {1, .85, .62, .45, 0, 0};
#undef AT
#define AT(a) at(times, a, 6, t)
    double k = AT(way), end = 1 - G16Clamp((.2 - t) / .06, 0, 1);
    CGFloat width = _target.size.width * AT(w) + _source.size.width * .65 * end, height = _target.size.height * AT(h) + _source.size.height * end;
    CGPoint middle = CGPointMake(CGRectGetMidX(_target) + (CGRectGetMidX(_source) - CGRectGetMidX(_target)) * k,
                                 CGRectGetMidY(_target) + (CGRectGetMidY(_source) - CGRectGetMidY(_target)) * k);
    double round = G16Clamp(t / .09, 0, 1);
    [self drop:CGRectMake(middle.x - width / 2, middle.y - height / 2, width, height)
        radius:_radius + (MIN(width, height) / 2 - _radius) * round];
    _drop.layer.opacity = 1 - G16Clamp((t - .17) / .06, 0, 1);
    static const double frost[] = {1, .3, .1, .05, .05, .05};
    [_drop thin:AT(frost)];
    double back = G16Clamp((t - .14) / .1, 0, 1), scale = t < .24 ? .65 + .38 * back : 1.03 - .03 * G16Clamp((t - .24) / .1, 0, 1);
    _button.layer.opacity = back;
    _button.layer.transform = CATransform3DMakeScale(scale, scale, 1);
}
@end

static id get(id object, NSString *key) {
    @try {
        return [object valueForKey:key];
    } @catch (NSException *e) {
        return nil;
    }
}
// Bar buttons share their glass with others, so only the content of the touched one may move.
static UIView *buttonFor(UIView *view) {
    for (UIView *up = view; up; up = up.superview) {
        if (G16Is(up, @"_UIButtonBarButton"))
            return G16Find(up, @"_UIModernBarButton", 3) ?: view;
        if ([up isKindOfClass:UIControl.class])
            return up;
    }
    return nil;
}
void G16InstallMenuMotion(void) {
    Class cls = NSClassFromString(@"_UIContextMenuPresentationAnimation");
    SEL sel = NSSelectorFromString(@"performTransitionFromView:toView:containerView:");
    Method m = class_getInstanceMethod(cls, sel);
    static BOOL installed;
    if (installed || !m || method_getNumberOfArguments(m) != 5 || UIDevice.currentDevice.userInterfaceIdiom != UIUserInterfaceIdiomPhone)
        return;
    installed = YES;
    void (*old)(id, SEL, id, id, id) = (void *)method_getImplementation(m);
    class_replaceMethod(cls, sel, imp_implementationWithBlock(^(id self, UIView *from, UIView *to, UIView *container) {
        BOOL closing = [get(self, @"isDismissTransition") boolValue];
        UIView *menu = get(self, @"_menuView"), *lifted = get(self, @"_platterView");
        // The view given for the source can be a stand-in that belongs to no button.
        UITargetedPreview *preview = get(self, @"sourcePreview");
        UIView *button = nil;
        for (id view in @[ preview.view ?: NSNull.null, closing ? (to ?: NSNull.null) : (from ?: NSNull.null), preview.target.container ?: NSNull.null,
                           closing ? (from ?: NSNull.null) : (to ?: NSNull.null) ])
            if (!button.window && [view isKindOfClass:UIView.class])
                button = buttonFor(view);
        UIWindow *window = button.window;
        // Previews of icons, links and messages keep their own motion.
        if (lifted || !menu || !window || !G16CanMove() || UIAccessibilityIsReduceTransparencyEnabled()) {
            old(self, sel, from, to, container);
            button.layer.opacity = 1;
            return;
        }
        CGRect where = [menu convertRect:menu.bounds toView:nil];
        // UIKit goes straight to its end state. All the motion is below.
        [UIView performWithoutAnimation:^{ old(self, sel, from, to, container); }];
        if (!closing)
            where = CGRectApplyAffineTransform(menu.bounds, CGAffineTransformIdentity), where.origin = menu.frame.origin;
        ELG16MenuDrop *drop = [ELG16MenuDrop new];
        drop.closing = closing;
        drop.button = button;
        drop.radius = G16_MENU_RADIUS;
        if (closing) {
            drop.host = window;
            drop.target = where;
            drop.source = [button convertRect:button.bounds toView:window];
            // What the menu showed is gone at once; UIKit takes it away in its own time.
            CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
            fade.fromValue = @1;
            fade.toValue = @0;
            fade.duration = .06;
            CALayer *veil = [CALayer layer];
            veil.frame = CGRectInset(menu.bounds, -80, -80);
            veil.backgroundColor = UIColor.blackColor.CGColor;
            veil.opacity = 0;
            [veil addAnimation:fade forKey:@"G16Fade"];
            menu.layer.mask = veil;
        } else {
            for (UIView *v = G16Find(menu, @"UICollectionView", 6); v && v != menu; v = v.superview)
                [v setNeedsLayout];
            [UIView performWithoutAnimation:^{ [menu layoutIfNeeded]; }];
            still(menu.layer, 12);
            drop.host = menu.superview;
            drop.menu = menu;
            drop.target = menu.frame;
            drop.source = [button convertRect:button.bounds toView:menu.superview];
        }
        if (!CGRectIsEmpty(drop.target) && drop.host)
            [drop begin];
    }), method_getTypeEncoding(m));
}
