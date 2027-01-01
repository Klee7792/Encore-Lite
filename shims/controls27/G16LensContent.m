#import "G16.h"

// What a tab bar shows inside of the lens that slides over it. iOS 27 draws the symbols and titles a second
// time for the lens: in the tint color, a sixth larger, and bent by its rim. The first ones are cut out
// where the lens is. Badges stay as they are.

UIView *G16TabArtworkView(UIControl *button);

@interface ELG16LensContent : NSObject
@property (weak) UIView *bar;
@property (weak) ELG16Glass *lens;
@property (copy) NSArray<UIControl *> *buttons;
- (void)watch:(NSTimeInterval)time;
@end
@implementation ELG16LensContent {
    CADisplayLink *_link;
    CFTimeInterval _end;
    UIView *_inside;                         // tinted copies, visible through the lens only
    CAShapeLayer *_window;                   // the lens' outline as a mask of them
    NSMutableArray<UIView *> *_copies;       // one container for each button
    NSMapTable<UIView *, CAShapeLayer *> *_holes; // masks on the original symbols and titles
    NSMutableArray<UIView *> *_badges;       // stand-ins above the lens
    NSMutableArray<UIView *> *_hiddenBadges;
    CGFloat _swell;
}
- (void)watch:(NSTimeInterval)time {
    _end = MAX(_end, CACurrentMediaTime() + time);
    if (_link || !_bar.window || !G16CanMove() || UIAccessibilityIsReduceTransparencyEnabled())
        return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step)];
    if (@available(iOS 15, *))
        _link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [self step];
}
- (void)rest {
    [_link invalidate];
    _link = nil;
    [_inside removeFromSuperview];
    _inside = nil;
    _copies = nil;
    for (UIView *view in _holes)
        if (view.layer.mask == [_holes objectForKey:view])
            view.layer.mask = nil;
    _holes = nil;
    for (UIView *badge in _badges)
        [badge removeFromSuperview];
    for (UIView *badge in _hiddenBadges)
        badge.layer.opacity = 1;
    _badges = _hiddenBadges = nil;
    for (UIControl *button in _buttons)
        [button setNeedsLayout];
    [G16Current(_bar) shine:0 at:CGPointZero];
    [self swell:0];
    ELG16Glass *lens = _lens;
    UIView *below = _buttons.firstObject;
    if (lens.superview == _bar && below.superview == _bar && [_bar.subviews indexOfObject:lens] > [_bar.subviews indexOfObject:below])
        [_bar insertSubview:lens belowSubview:below];
}
// The symbol and the title of a button, without its badge.
static NSArray<UIView *> *parts(UIControl *button) {
    NSMutableArray *found = [NSMutableArray array];
    UIView *artwork = G16TabArtworkView(button), *image = G16Ivar(button, "_imageView"), *title = G16Ivar(button, "_label");
    if (artwork)
        [found addObject:artwork];
    else if ([image isKindOfClass:UIImageView.class] && !image.hidden)
        [found addObject:image];
    if ([title isKindOfClass:UILabel.class] && !title.hidden)
        [found addObject:title];
    return found;
}
- (void)build {
    UIView *bar = _bar;
    _inside = [[UIView alloc] initWithFrame:bar.bounds];
    _inside.userInteractionEnabled = NO;
    _inside.accessibilityElementsHidden = YES;
    _window = [CAShapeLayer layer];
    // The mask makes one picture of the symbols; only that picture can blend with the bar below.
    UIView *cut = [[UIView alloc] initWithFrame:bar.bounds];
    cut.layer.mask = _window;
    [_inside addSubview:cut];
    _copies = [NSMutableArray array];
    _holes = [NSMapTable strongToStrongObjectsMapTable];
    UIColor *tint = [bar.tintColor resolvedColorWithTraitCollection:bar.traitCollection];
    id ink = G16TintInk(tint, bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    id plain = G16PlainInk(bar.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
    if (ink)
        _inside.layer.filters = @[ ink ];
    _badges = [NSMutableArray array];
    _hiddenBadges = [NSMutableArray array];
    for (UIControl *button in _buttons) {
        // Badges stay sharp and above the lens.
        UIView *badge = G16Ivar(button, "_badge"), *stand = badge.window && !badge.hidden ? [badge snapshotViewAfterScreenUpdates:NO] : nil;
        if (stand) {
            stand.center = [badge.superview convertPoint:badge.center toView:bar];
            badge.layer.opacity = 0;
            [_badges addObject:stand];
            [_hiddenBadges addObject:badge];
        }
        UIView *holder = [[UIView alloc] initWithFrame:button.bounds];
        for (UIView *part in parts(button)) {
            UIView *copy = nil;
            if ([part isKindOfClass:UILabel.class]) {
                UILabel *from = (UILabel *)part, *label = [[UILabel alloc] initWithFrame:part.bounds];
                label.text = from.text;
                label.font = from.font;
                label.textAlignment = from.textAlignment;
                label.textColor = tint;
                copy = label;
            } else if ([part isKindOfClass:UIImageView.class]) {
                UIImageView *from = (UIImageView *)part, *image = [[UIImageView alloc] initWithFrame:part.bounds];
                image.image = from.image;
                image.contentMode = from.contentMode;
                image.preferredSymbolConfiguration = from.preferredSymbolConfiguration;
                image.tintColor = tint;
                copy = image;
            } else if ([part.layer isKindOfClass:CAShapeLayer.class]) {
                CAShapeLayer *from = (CAShapeLayer *)part.layer, *shape = [CAShapeLayer layer];
                shape.path = from.path;
                shape.fillRule = from.fillRule;
                shape.fillColor = tint.CGColor;
                copy = [[UIView alloc] initWithFrame:part.bounds];
                shape.frame = copy.bounds;
                [copy.layer addSublayer:shape];
            }
            if (!copy)
                continue;
            copy.center = [part.superview convertPoint:part.center toView:button];
            [holder addSubview:copy];
            CAShapeLayer *hole = [CAShapeLayer layer];
            hole.fillRule = kCAFillRuleEvenOdd;
            part.layer.mask = hole;
            // Outside of the lens no tab is the chosen one.
            part.layer.filters = @[ plain ];
            [_holes setObject:hole forKey:part];
        }
        [_copies addObject:holder];
        [cut addSubview:holder];
    }
}
// The whole bar grows by seven points at each end while it is held.
- (void)swell:(CGFloat)amount {
    if (fabs(_swell - amount) < .002)
        return;
    _swell = amount;
    CALayer *layer = _bar.layer;
    CGFloat width = MAX(100, layer.bounds.size.width - 42), scale = 1 + 14 / width * amount;
    CGPoint anchor = layer.anchorPoint;
    CGFloat x = layer.bounds.size.width * (.5 - anchor.x), y = 27 - layer.bounds.size.height * anchor.y;
    CATransform3D t = CATransform3DMakeTranslation(x, y, 0);
    t = CATransform3DScale(t, scale, scale, 1);
    layer.sublayerTransform = amount ? CATransform3DTranslate(t, -x, -y, 0) : CATransform3DIdentity;
}
- (void)step {
    UIView *bar = _bar;
    ELG16Glass *lens = _lens;
    CALayer *shown = lens.layer.presentationLayer;
    if (!bar.window || !shown || lens.hidden) {
        [self rest];
        return;
    }
    CGAffineTransform t = shown.affineTransform;
    CGSize size = CGSizeMake(shown.bounds.size.width * hypot(t.a, t.b), shown.bounds.size.height * hypot(t.c, t.d));
    CGFloat lifted = G16Clamp((size.height - 54) / 16, 0, 1.25);
    if (lifted < .02 && CACurrentMediaTime() > _end) {
        [self rest];
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!_inside)
        [self build];
    if (_inside) {
        // Lifted, the lens bends the symbols below it. When it comes down its gray face lies under them.
        BOOL over = lifted > .4;
        NSInteger last = (NSInteger)bar.subviews.count - 1 - (NSInteger)_badges.count;
        UIView *front = last >= 0 ? bar.subviews[last] : nil;
        if (_inside.superview != bar || front != (over ? lens : _inside)) {
            [bar addSubview:_inside];
            if (over)
                [bar addSubview:lens];
            else
                [bar insertSubview:lens belowSubview:_buttons.firstObject];
            for (UIView *badge in _badges)
                [bar addSubview:badge];
        }
        _inside.frame = bar.bounds;
        CGRect frame = CGRectMake(shown.position.x + t.tx - size.width / 2, shown.position.y + t.ty - size.height / 2, size.width, size.height);
        // A little smaller than the lens, whose edge must not show it.
        CGRect inner = CGRectInset(frame, .8, .8);
        UIBezierPath *outline = [UIBezierPath bezierPathWithRoundedRect:inner cornerRadius:inner.size.height / 2];
        _inside.subviews.firstObject.frame = _inside.bounds;
        _window.frame = _inside.bounds;
        _window.path = outline.CGPath;
        for (NSUInteger i = 0; i < _copies.count && i < _buttons.count; i++) {
            UIControl *button = _buttons[i];
            UIView *holder = _copies[i];
            holder.center = CGPointMake(CGRectGetMidX(button.frame), CGRectGetMidY(button.frame));
            CGFloat scale = 1 + .17 * lifted;
            holder.transform = CGAffineTransformMakeScale(scale, scale);
        }
        for (UIView *part in _holes) {
            CAShapeLayer *hole = [_holes objectForKey:part];
            UIBezierPath *rest = [UIBezierPath bezierPathWithRect:CGRectInset(part.bounds, -20, -20)];
            CGRect here = [bar convertRect:frame toView:part];
            [rest appendPath:[UIBezierPath bezierPathWithRoundedRect:here cornerRadius:here.size.height / 2]];
            hole.frame = part.bounds;
            hole.path = rest.CGPath;
        }
    }
    [self swell:MIN(1, lifted)];
    ELG16Glass *face = G16Current(bar);
    [face shine:MIN(1, lifted) at:CGPointMake(shown.position.x - face.frame.origin.x, shown.position.y - face.frame.origin.y)];
    [CATransaction commit];
}
@end

void G16WatchLens(UIView *bar, ELG16Glass *lens, NSArray<UIControl *> *buttons, NSTimeInterval time) {
    static char key;
    ELG16LensContent *content = objc_getAssociatedObject(lens, &key);
    if (!content) {
        content = [ELG16LensContent new];
        objc_setAssociatedObject(lens, &key, content, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    content.bar = bar;
    content.lens = lens;
    content.buttons = buttons;
    [content watch:time];
}
