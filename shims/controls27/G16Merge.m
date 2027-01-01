#import "G16.h"

// Glass that flows together. iOS 27 draws the glass of one bar as a single shape, a smooth union of its
// parts, so parts that come close to each other join before they touch. At rest they are too far apart for
// that to change anything. While they move, one joint piece of glass is drawn in place of the ones that meet.

@interface ELG16Merger : NSObject
- (void)follow:(NSArray<ELG16Glass *> *)members in:(UIView *)host smoothness:(CGFloat)smoothness for:(NSTimeInterval)time;
@end
@implementation ELG16Merger {
    NSHashTable<ELG16Glass *> *_members;
    __weak UIView *_host;
    ELG16Glass *_joint;
    CADisplayLink *_link;
    CFTimeInterval _end;
    CGFloat _smoothness;
}
- (void)follow:(NSArray<ELG16Glass *> *)members in:(UIView *)host smoothness:(CGFloat)smoothness for:(NSTimeInterval)time {
    for (ELG16Glass *old in _members)
        if (![members containsObject:old])
            old.joined = NO;
    _members = [NSHashTable weakObjectsHashTable];
    for (ELG16Glass *glass in members)
        [_members addObject:glass];
    _host = host;
    _smoothness = smoothness;
    _end = CACurrentMediaTime() + time;
    if (_link || members.count < 2 || UIAccessibilityIsReduceTransparencyEnabled())
        return;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(step:)];
    if (@available(iOS 15, *))
        _link.preferredFrameRateRange = CAFrameRateRangeMake(60, 120, 120);
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [self step:_link];
}
- (void)rest {
    [_link invalidate];
    _link = nil;
    for (ELG16Glass *glass in _members)
        glass.joined = NO;
    [_joint removeFromSuperview];
    _joint = nil;
}
- (void)step:(CADisplayLink *)link {
    UIView *host = _host;
    if (!host.window || CACurrentMediaTime() > _end) {
        [self rest];
        return;
    }
    CALayer *base = host.layer.presentationLayer ?: host.layer;
    CGRect rects[4], all = CGRectNull;
    CGFloat radii[4];
    ELG16Glass *parts[4];
    NSUInteger count = 0;
    BOOL near = NO;
    for (ELG16Glass *glass in _members) {
        CALayer *shown = glass.layer.presentationLayer;
        if (count == 4 || !shown || !glass.window || glass.hidden || shown.opacity < .02 || CGRectIsEmpty(shown.bounds))
            continue;
        CGRect r = [shown convertRect:shown.bounds toLayer:base];
        CGFloat scale = r.size.height / MAX(1, shown.bounds.size.height);
        for (NSUInteger i = 0; i < count; i++) {
            CGFloat dx = MAX(0, MAX(CGRectGetMinX(r) - CGRectGetMaxX(rects[i]), CGRectGetMinX(rects[i]) - CGRectGetMaxX(r))),
                    dy = MAX(0, MAX(CGRectGetMinY(r) - CGRectGetMaxY(rects[i]), CGRectGetMinY(rects[i]) - CGRectGetMaxY(r)));
            near |= hypot(dx, dy) < _smoothness - .05;
        }
        rects[count] = r;
        radii[count] = MIN(glass.radius * scale, MIN(r.size.width, r.size.height) / 2);
        parts[count++] = glass;
        all = CGRectUnion(all, r);
    }
    near &= count > 1;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    for (NSUInteger i = 0; i < count; i++)
        parts[i].joined = near;
    if (near) {
        if (!_joint) {
            _joint = [[ELG16Glass alloc] initWithStyle:parts[0].style];
            _joint.kind = parts[0].kind;
        }
        UIView *lowest = nil;
        for (UIView *child in host.subviews)
            for (NSUInteger i = 0; i < count && !lowest; i++)
                if ([parts[i] isDescendantOfView:child])
                    lowest = child;
        if (_joint.superview != host)
            lowest ? [host insertSubview:_joint belowSubview:lowest] : [host insertSubview:_joint atIndex:0];
        CGFloat shortest = CGFLOAT_MAX;
        for (NSUInteger i = 0; i < count; i++)
            shortest = MIN(shortest, MIN(rects[i].size.width, rects[i].size.height));
        _joint.half = round(shortest / 2);
        [UIView performWithoutAnimation:^{
            [self->_joint place:all radius:0 animate:NO];
            [self->_joint layoutIfNeeded];
        }];
        [_joint join:rects radii:radii count:count smoothness:_smoothness];
    }
    _joint.hidden = !near;
    [CATransaction commit];
}
@end

void G16Merge(UIView *host, NSArray<ELG16Glass *> *members, CGFloat smoothness, NSTimeInterval time) {
    static char key;
    if (!G16CanMove() || !host.window)
        return;
    ELG16Merger *merger = objc_getAssociatedObject(host, &key);
    if (!merger) {
        merger = [ELG16Merger new];
        objc_setAssociatedObject(host, &key, merger, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [merger follow:members in:host smoothness:smoothness for:time];
}

// The pieces of glass next to a button that stretches: the other groups of its bar, or the plates of the
// controls beside it. They stay together until the button has come to rest.
void G16MergeNeighbors(ELG16Glass *glass, BOOL moving) {
    UIView *host = glass.superview;
    BOOL plate = [host isKindOfClass:UIControl.class];
    if (plate)
        host = host.superview;
    if (!host || glass.style != G16Regular)
        return;
    NSMutableArray<ELG16Glass *> *near = [NSMutableArray array];
    for (UIView *child in host.subviews) {
        ELG16Glass *other = plate ? G16Current(child) : ([child isKindOfClass:ELG16Glass.class] ? (ELG16Glass *)child : nil);
        if (other && !other.hidden && other.style == G16Regular && other.bounds.size.height <= 64 && other.bounds.size.height > 20)
            [near addObject:other];
    }
    [near sortUsingComparator:^NSComparisonResult(ELG16Glass *a, ELG16Glass *b) {
        CGFloat x = [glass convertPoint:CGPointZero toView:host].x, da = fabs([a convertPoint:CGPointZero toView:host].x - x),
                db = fabs([b convertPoint:CGPointZero toView:host].x - x);
        return da < db ? NSOrderedAscending : (da > db ? NSOrderedDescending : NSOrderedSame);
    }];
    if (near.count > 4)
        [near removeObjectsInRange:NSMakeRange(4, near.count - 4)];
    if (near.count > 1 && [near containsObject:glass])
        G16Merge(host, near, 12, moving ? 30 : 1.2);
}
