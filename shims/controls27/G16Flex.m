#import "G16.h"
#import "G16Flex.h"
#import <UIKit/UIGestureRecognizerSubclass.h>

// One display link per moving lens. The link retains the driver, which
// does not own any view. Idle controls never schedule ticks.
@interface ELG16FlexDriver : NSObject
@property (weak) ELG16Glass *surface;
@property (weak) UIView *control;
@property G16MotionKind kind;
@property (weak) UIView *module; // a tile of Control Center, an alert or a menu moves as a whole
@property NSHashTable<UIView *> *group; // buttons that lie on the glass without being part of it
@property CGFloat growth; // in points; nothing for the usual rule, less for none
- (void)lift:(BOOL)raised;
- (void)input:(CGPoint)point time:(CFTimeInterval)stamp;
- (void)reset;
- (void)start:(CFTimeInterval)now;
- (BOOL)retargetTab:(CGPoint)center;
@end

// Which driver has moved a layer. Another one has to put it back first, and nothing may stay behind.
static char moverKey;
@implementation ELG16FlexDriver {
    CADisplayLink *_link;
    G16Spring _lift, _strain, _lag, _knob, _speed;
    CGFloat _initialX, _initialKnob;
    BOOL _hasPoint;
    CGFloat _travel, _velocity, _mean;
    CFTimeInterval _last, _lastInput, _stop, _touchTime, _change;
    BOOL _continuous;
    CGPoint _previous;
    BOOL _raised;
    __weak CALayer *_plate;
    CATransform3D _applied;
    __weak UIView *_unclipped, *_filled, *_empty;
    G16Spring _driftX, _driftY, _rebound, _knobY;
    CGPoint _origin;
}
- (void)reset {
    _filled.transform = _empty.transform = CGAffineTransformIdentity;
    _filled = _empty = nil;
    [_link invalidate];
    _link = nil;
    _raised = NO;
    _hasPoint = NO;
    _travel = _velocity = _mean = 0;
    _lastInput = _touchTime = 0;
    _lift = _strain = _lag = _speed = (G16Spring){0};
    _driftX = _driftY = _rebound = _knobY = (G16Spring){0};
    _unclipped.clipsToBounds = YES;
    _unclipped = nil;
    if (_plate && CATransform3DEqualToTransform(_plate.sublayerTransform, _applied))
        _plate.sublayerTransform = CATransform3DIdentity;
    _plate = nil;
    for (UIView *button in _group)
        button.layer.sublayerTransform = CATransform3DIdentity;
    _surface.transform = CGAffineTransformIdentity;
    if (_kind == G16SwitchMotion && _surface.superview && _control.window &&
        fabs(_control.bounds.size.width - G16_SWITCH_WIDTH) < .5) {
        UISwitch *toggle = (UISwitch *)_control;
        BOOL rtl = toggle.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        CGPoint center =
            CGPointMake((toggle.on != rtl) ? G16_SWITCH_TRAILING : G16_SWITCH_LEADING, G16_SWITCH_CENTER_Y);
        _surface.center = [toggle convertPoint:center toView:_surface.superview];
    }
}
- (void)dealloc {
    CALayer *plate = _plate;
    if (!plate)
        return;
    CATransform3D applied = _applied;
    dispatch_block_t undo = ^{
        if (CATransform3DEqualToTransform(plate.sublayerTransform, applied))
            plate.sublayerTransform = CATransform3DIdentity;
    };
    NSThread.isMainThread ? undo() : dispatch_async(dispatch_get_main_queue(), undo);
}
- (void)claim:(CALayer *)plate {
    if (!plate || plate == _plate)
        return;
    NSHashTable *box = objc_getAssociatedObject(plate, &moverKey);
    ELG16FlexDriver *before = box.anyObject;
    if (before != self)
        [before reset];
    CATransform3D t = plate.sublayerTransform;
    // Something small and even can only be the rest of an interrupted press.
    if (!CATransform3DIsIdentity(t) && _module && fabs(t.m11 - 1) < .35 && fabs(t.m22 - 1) < .35 && fabs(t.m12) + fabs(t.m21) < .001)
        plate.sublayerTransform = CATransform3DIdentity;
    box = [NSHashTable weakObjectsHashTable];
    [box addObject:self];
    objc_setAssociatedObject(plate, &moverKey, box, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (void)lift:(BOOL)raised {
    if (!G16CanMove() || !_surface.window) {
        [self reset];
        return;
    }
    if (_raised == raised)
        return;
    _raised = raised;
    if (_kind == G16ButtonMotion)
        G16MergeNeighbors(_surface, raised);
    if (raised) {
        _hasPoint = NO;
        if (_kind == G16SliderMotion) {
            UISlider *slider = (UISlider *)_control;
            double span = slider.bounds.size.width;
            _continuous = [slider isMemberOfClass:UISlider.class] && !slider.minimumValueImage &&
                          !slider.maximumValueImage && ![slider thumbImageForState:UIControlStateNormal] &&
                          G16StockSliderTrack(slider) && slider.maximumValue > slider.minimumValue &&
                          span > G16_THUMB_WIDTH && CGAffineTransformIsIdentity(slider.transform);
            if (_continuous) {
                double fraction = ((double)slider.value - slider.minimumValue) /
                                  ((double)slider.maximumValue - slider.minimumValue);
                if (slider.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft)
                    fraction = 1 - fraction;
                _initialKnob =
                    CGRectGetMinX(slider.bounds) + G16_THUMB_WIDTH * .5 + fraction * (span - G16_THUMB_WIDTH);
                if (!_link)
                    _knob = (G16Spring){_initialKnob, 0};
            }
        }
        if (_kind == G16SegmentMotion && _control.clipsToBounds) {
            _unclipped = _control;
            _unclipped.clipsToBounds = NO;
        }
        if (_kind == G16SegmentMotion) {
            UISegmentedControl *segment = (id)_control;
            _continuous = !segment.apportionsSegmentWidthsByContent && segment.numberOfSegments > 1;
            for (NSUInteger i = 0; _continuous && i < segment.numberOfSegments; i++)
                _continuous = [segment widthForSegmentAtIndex:i] == 0;
            _initialKnob = [_surface.superview convertPoint:_surface.center toView:segment].x;
            _knob = (G16Spring){_initialKnob, 0};
        }
        if (_kind == G16TabMotion && !_link) {
            _knob = (G16Spring){_surface.center.x, 0};
            _knobY = (G16Spring){_surface.center.y, 0};
        }
        if (_kind == G16SwitchMotion) {
            UISwitch *toggle = (UISwitch *)_control;
            BOOL rtl =
                toggle.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            _initialKnob = (toggle.on != rtl) ? G16_SWITCH_TRAILING : G16_SWITCH_LEADING;
            if (!_link)
                _knob = (G16Spring){_initialKnob, 0};
        }
    }
    if (_kind == G16SliderMotion || _kind == G16SwitchMotion)
        G16Retarget(&_lift, raised, raised ? G16_LIFT_RESPONSE : G16_RELEASE_RESPONSE,
                    raised ? G16_LIFT_IMPULSE : G16_RELEASE_IMPULSE);
    _touchTime = 0;
    _velocity = 0;
    CFTimeInterval now = CACurrentMediaTime();
    _change = now;
    _stop = now + (raised ? 1.3 : (_kind == G16TabMotion || _kind == G16ButtonMotion ? .94 : .78));
    [self start:now];
}
- (BOOL)retargetTab:(CGPoint)center {
    // On finger-up the bar commits its model position immediately. Keep
    // the old visible center in the transform until the next spring step.
    // A second CA position animation would introduce a one-frame jump.
    if (_kind != G16TabMotion || !_link || !G16CanMove())
        return NO;
    ELG16Glass *glass = _surface;
    CGAffineTransform t = glass.transform;
    t.tx = _knob.x - center.x;
    t.ty = _knobY.x - center.y;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [glass.layer removeAnimationForKey:@"position"];
    glass.center = center;
    glass.transform = t;
    [CATransaction commit];
    return YES;
}
- (void)start:(CFTimeInterval)now {
    if (_link)
        return;
    _last = now;
    _link = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)input:(CGPoint)point time:(CFTimeInterval)stamp {
    if (!_raised || !isfinite(point.x + point.y + stamp) || stamp <= _touchTime)
        return;
    if (!_hasPoint) {
        _initialX = point.x;
        _origin = point;
        _hasPoint = YES;
    }
    if (_touchTime) {
        double dx = point.x - _previous.x, dy = point.y - _previous.y;
        double dt = G16Clamp(stamp - _touchTime, 1. / 240, .05);
        _velocity = G16Clamp(dx / dt, -1800, 1800);
        _travel = G16Clamp((fabs(dx) - fabs(dy)) / dt, -1500, 1500);
        _lastInput = CACurrentMediaTime();
        _stop = _lastInput + 1.28;
        [self start:_lastInput];
    }
    _touchTime = stamp;
    _previous = point;
}
- (void)buttonFrame:(ELG16Glass *)glass dt:(double)dt time:(double)now {
    CGFloat w = glass.bounds.size.width, h = glass.bounds.size.height;
    // A tile's growth goes by the mean of its sides: 16 points for a button, 14 for a pill, 6 for a large square.
    UIView *module = _module;
    BOOL free = module || _group; // answers to the finger wherever it goes
    double f = free ? G16Clamp(((w + h) / 2 - 93.4) / 58.7, 0, 1) : G16ControlFraction(MAX(w, h));
    double period = _raised ? G16Blend(G16_SMALL_TRACK_PERIOD, G16_BIG_TRACK_PERIOD, f)
                            : G16Blend(G16_SMALL_RETURN_PERIOD, G16_BIG_RETURN_PERIOD, f);
    double damping = _raised ? G16Blend(G16_SMALL_TRACK_DAMPING, G16_BIG_TRACK_DAMPING, f)
                             : G16Blend(G16_SMALL_RETURN_DAMPING, G16_BIG_RETURN_DAMPING, f);
    G16Step(&_lift, _raised, dt, period, damping);
    double dx = 0, dy = 0;
    if (_raised && _hasPoint) {
        double far = free ? 3 : 1;
        dx = G16Clamp(_previous.x - _origin.x, -w * far, w * far);
        dy = G16Clamp(_previous.y - _origin.y, -h * far, h * far);
    }
    G16Step(&_driftX, dx, dt, period, damping);
    G16Step(&_driftY, dy, dt, period, damping);
    if (now >= _stop) {
        if (!_raised) {
            [self reset];
            return;
        }
        [_link invalidate];
        _link = nil;
        _lift = (G16Spring){1, 0};
        _driftX = (G16Spring){dx, 0};
        _driftY = (G16Spring){dy, 0};
    }
    G16Extent dest = G16LiftSize(G16ButtonMotion, w, h);
    if (free)
        dest.width = w * (1 + (_growth > 0 ? _growth : _growth < 0 ? 0 : G16Blend(G16_SMALL_GROWTH, G16_BIG_GROWTH, f)) / fmax(w, h));
    // Large surfaces lean less.
    double lean = free ? G16Blend(.000345, .00006, f) : .00009, follow = free ? G16Blend(.0325, .016, f) : .0125;
    double scale = 1 + _lift.x * (dest.width / w - 1);
    double strain = G16Clamp((fabs(_driftX.x) - fabs(_driftY.x)) * lean, -.1, .1);
    CGAffineTransform transform = CGAffineTransformMake(scale * (1 + strain), 0, 0, scale * (1 - strain),
                                                        _driftX.x * follow, _driftY.x * follow);
    // Scale the title, symbol and plate together on stock configured buttons.
    // Don't touch app transforms or enlarge the button's event bounds.
    CALayer *parent = module ? module.layer : _control.layer;
    [self claim:parent];
    BOOL whole = module ? CATransform3DEqualToTransform(parent.sublayerTransform, _plate == parent ? _applied : CATransform3DIdentity)
                        : glass.superview == _control && [_control isMemberOfClass:UIButton.class] &&
                 CGRectEqualToRect(_control.bounds, glass.bounds) && !parent.mask &&
                 CATransform3DEqualToTransform(parent.sublayerTransform,
                                               _plate == parent ? _applied : CATransform3DIdentity);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (_plate && (!whole || parent != _plate)) {
        if (CATransform3DEqualToTransform(_plate.sublayerTransform, _applied))
            _plate.sublayerTransform = CATransform3DIdentity;
        _plate = nil;
    }
    if (whole) {
        _plate = parent;
        _applied = CATransform3DMakeAffineTransform(transform);
        parent.sublayerTransform = _applied;
        glass.transform = CGAffineTransformIdentity;
    } else
        glass.transform = transform;
    // Every button moves about the middle of the glass, not its own.
    CGPoint middle = glass.center;
    for (UIView *button in _group) {
        CGPoint at = [button convertPoint:CGPointMake(CGRectGetMidX(button.bounds), CGRectGetMidY(button.bounds)) toView:glass.superview];
        CGAffineTransform t = transform;
        t.tx += (1 - t.a) * (middle.x - at.x);
        t.ty += (1 - t.d) * (middle.y - at.y);
        button.layer.sublayerTransform = CATransform3DMakeAffineTransform(t);
    }
    [CATransaction commit];
}
- (void)frame:(CADisplayLink *)link {
    ELG16Glass *glass = _surface;
    if (!glass.window || !G16CanMove() || glass.hidden || CGRectIsEmpty(glass.bounds)) {
        [self reset];
        return;
    }
    double now = CACurrentMediaTime(), dt = G16Clamp(now - _last, 0, .1);
    _last = now;
    if (_kind == G16ButtonMotion) {
        [self buttonFrame:glass dt:dt time:now];
        return;
    }
    BOOL large = _kind == G16SegmentMotion || _kind == G16TabMotion;
    BOOL moving = _raised && now - _lastInput < .044;
    CGFloat velocity = moving ? _velocity : 0;
    CGFloat travel = moving ? _travel : 0;
    double age = now - _change;
    double delay = _kind == G16TabMotion       ? (_raised ? .012 : .042)
                   : _kind == G16SegmentMotion ? (_raised ? .064 : .015)
                                               : 0;
    double liftTime = G16Clamp(age - delay, 0, dt);
    G16Step(&_lift, _raised, liftTime,
            large ? G16_LARGE_RESPONSE : (_raised ? G16_LIFT_RESPONSE : G16_RELEASE_RESPONSE),
            large ? G16_LARGE_DAMPING : (_raised ? G16_LIFT_DAMPING : G16_RELEASE_DAMPING));
    // Feed changes of speed into the flex spring. The decaying mean makes
    // the perpendicular axis recover when the finger suddenly stops.
    if (large || _kind == G16SwitchMotion || (_kind == G16SliderMotion && _continuous)) {
        double period = _kind == G16SliderMotion ? .13 : (_kind == G16SwitchMotion ? .39 : .25);
        G16Step(&_speed, travel, dt, period, .9);
        travel = _speed.x;
    }
    _mean += (travel - _mean) * (-expm1(-dt / (large ? .26 : .215)));
    double amount = large ? .15 : .10;
    double target = G16Clamp((travel - _mean) * (large ? .00031 : .00036), -amount, amount);
    G16Step(&_strain, target, dt, large ? .50 : G16_LOUPE_PERIOD, large ? .46 : G16_LOUPE_DAMPING);
    // Longer segments and tab pills travel farther than the local touch.
    // Follow it with a small delay. The underlying control owns hit testing.
    double offset = G16Clamp(-velocity * .019, -22, 22);
    if (_kind == G16TabMotion && _raised)
        offset = 0; // the bar already places the lens under the finger
    if (_kind == G16SliderMotion && !_continuous && _raised && _hasPoint) {
        // Reserve room for the leading edge of the enlarged thumb. This
        // is a presentation offset only. Never change the app's value.
        double drag = _previous.x - _initialX;
        CGFloat span = MAX(_control.bounds.size.width, 1);
        offset -= G16Clamp(drag * (1.55 * G16_THUMB_WIDTH - 2 * G16_THUMB_OVERSHOOT) / span, -20, 20);
        offset = G16Clamp(offset, -23, 23);
    }
    G16Step(&_lag, offset, dt, _kind == G16SliderMotion && !_raised ? .32 : G16_FOLLOW_PERIOD,
            G16_FOLLOW_DAMPING);
    CGFloat w = glass.bounds.size.width, h = glass.bounds.size.height;
    G16Extent dest = G16LiftSize(_kind, w, h);
    if (fabs(_lift.x - (_raised ? 1 : 0)) < .006 && fabs(_lift.v) < .28)
        _lift = (G16Spring){_raised ? 1 : 0, 0};
    double lift = _lift.x, strain = G16Clamp(_strain.x, -amount, amount);
    BOOL idle = now >= _stop;
    if (idle) {
        if (!_raised) {
            [self reset];
            return;
        }
        [_link invalidate];
        _link = nil;
        _strain = _speed = (G16Spring){0};
        _lag = (G16Spring){offset, 0};
        _mean = 0;
        _lift = (G16Spring){1, 0};
        lift = 1;
        strain = 0;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    double shift = _lag.x, vertical = 0;
    if (_kind == G16TabMotion) {
        if (_raised) {
            // Keep the lens still until the pan actually begins. A velocity
            // offset here pulls it backwards before the tab starts moving.
            G16Step(&_knob, glass.center.x + offset, dt, .23, .89);
            G16Step(&_knobY, glass.center.y, dt, .23, .89);
            if (idle) {
                _knob = (G16Spring){glass.center.x + offset, 0};
                _knobY = (G16Spring){glass.center.y, 0};
            }
        } else {
            G16Step(&_knob, glass.center.x, liftTime, .37, .89);
            G16Step(&_knobY, glass.center.y, liftTime, .37, .89);
        }
        shift = _knob.x - glass.center.x;
        vertical = _knobY.x - glass.center.y;
        // The restoring motion also distorts the lens. Drive a separate
        // spring with its return speed so a stationary tap never wobbles.
        double pulse = _raised ? 0 : MIN(.064, fabs(_knob.v) / 5700.);
        G16Step(&_rebound, pulse, dt, .55, .24);
        strain = G16Clamp(strain + _rebound.x, -amount, amount);
    }
    double sx = (1 + lift * (dest.width / w - 1)) * (1 + strain);
    double sy = (1 + lift * (dest.height / h - 1)) *
                (1 - strain * (_kind == G16TabMotion ? 1.5 : (_kind == G16SegmentMotion ? 1.28 : 1)));
    if (_kind == G16SliderMotion && _continuous && _hasPoint) {
        // The underlying slider can use a different value mapping. Keep
        // the presentation under the finger and settle on UIKit's actual
        // value. Never synthesize value changes or touch events.
        CGRect bounds = _control.bounds;
        CGFloat center = [glass.superview convertPoint:glass.center toView:_control].x;
        CGFloat dx = _previous.x - _initialX;
        if (isfinite(center) && bounds.size.width > w) {
            double target = center;
            if (_raised) {
                target = _initialKnob + G16SliderTravel(dx, bounds.size.width, w);
                target = G16ElasticPosition(target, CGRectGetMinX(bounds) + w / 2,
                                            CGRectGetMaxX(bounds) - w / 2, G16_THUMB_OVERSHOOT);
            }
            G16Step(&_knob, target, dt, _raised ? .085 : .48, _raised ? .86 : .96);
            if (idle)
                _knob = (G16Spring){target, 0};
            // As the thumb stretches, the leading edge stays aligned.
            double side = G16Clamp(dx / G16_SLIDER_SLOP, -1, 1);
            shift = _knob.x - center - side * (w + lift * (dest.width - w)) * strain / 2;
            // The filled part ends in the middle of the lens.
            UIView *visual = glass.superview;
            while (visual && !G16Is(visual, @"_UISlideriOSVisualElement"))
                visual = visual.superview;
            UIView *filled = G16Ivar(visual, "_minTrackClipView"), *empty = G16Ivar(visual, "_maxTrackClipView");
            BOOL rtl = _control.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
            if (filled.superview && empty.superview == filled.superview && filled.bounds.size.width > 12 && empty.bounds.size.width > 12 && !rtl) {
                CGFloat end = [_control convertPoint:CGPointMake(_knob.x, 0) toView:filled.superview].x;
                CGFloat from = filled.center.x - filled.bounds.size.width / 2, to = empty.center.x + empty.bounds.size.width / 2;
                CGFloat a = G16Clamp((end - from) / filled.bounds.size.width, .01, 9), b = G16Clamp((to - end + 4) / empty.bounds.size.width, .01, 9); // the empty part reaches under the filled one
                filled.transform = CGAffineTransformMake(a, 0, 0, 1, (a - 1) * filled.bounds.size.width / 2, 0);
                empty.transform = CGAffineTransformMake(b, 0, 0, 1, (1 - b) * empty.bounds.size.width / 2, 0);
                _filled = filled;
                _empty = empty;
            }
        }
    }
    if (_kind == G16SegmentMotion) {
        // Legacy selection artwork shrinks to 95% while tracking.
        // Counteract only that scale, preserving UIKit's animated origin.
        CALayer *parent = glass.superview.layer;
        CATransform3D t = (parent.presentationLayer ?: parent).transform;
        if (t.m11 > .85 && t.m11 < 1.05 && t.m22 > .85 && t.m22 < 1.05 && t.m12 == 0 && t.m21 == 0) {
            sx /= t.m11;
            sy /= t.m22;
            UISegmentedControl *s = (id)_control;
            if (_continuous && _hasPoint && s.numberOfSegments > 1) {
                CGFloat slot = s.bounds.size.width / s.numberOfSegments;
                BOOL rtl =
                    s.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
                NSInteger index = s.selectedSegmentIndex;
                CGFloat origin = _initialKnob;
                if (_raised)
                    origin = G16ElasticPosition(origin + _previous.x - _initialX, slot * .5,
                                                s.bounds.size.width - slot * .5, G16_THUMB_OVERSHOOT);
                else if (index != UISegmentedControlNoSegment)
                    origin = (.5 + (rtl ? s.numberOfSegments - 1 - index : index)) * slot;
                G16Step(&_knob, origin, dt, .27, .87);
                CALayer *from = parent.presentationLayer, *to = s.layer.presentationLayer;
                CGFloat current = (from && to) ? [from convertPoint:glass.center toLayer:to].x
                                               : [glass.superview convertPoint:glass.center toView:s].x;
                double direction = G16Clamp((_previous.x - _initialX) / slot, -1, 1);
                double drift = direction * (w + lift * (dest.width - w)) * strain / 2;
                if (isfinite(current))
                    shift = (_knob.x - drift - current) / t.m11;
            }
        }
        if (_unclipped.clipsToBounds)
            _unclipped.clipsToBounds = NO;
    }
    if (_kind == G16SwitchMotion && _control && fabs(_control.bounds.size.width - G16_SWITCH_WIDTH) < .5) {
        UISwitch *toggle = (UISwitch *)_control;
        BOOL rtl = toggle.effectiveUserInterfaceLayoutDirection == UIUserInterfaceLayoutDirectionRightToLeft;
        double target = (toggle.on != rtl) ? G16_SWITCH_TRAILING : G16_SWITCH_LEADING;
        if (_raised && _hasPoint)
            target = G16ElasticPosition(_initialKnob + _previous.x - _initialX, G16_SWITCH_LEADING,
                                        G16_SWITCH_TRAILING, 3);
        G16Step(&_knob, target, dt, _raised ? .38 : .33, .90);
        double direction = G16Clamp((_previous.x - _initialX) / G16_SLIDER_SLOP, -1, 1);
        CGPoint center = CGPointMake(_knob.x - direction * dest.width * strain / 2, G16_SWITCH_CENTER_Y);
        CALayer *source = toggle.layer.presentationLayer, *host = glass.superview.layer.presentationLayer;
        if (source && host)
            glass.center = [source convertPoint:center toLayer:host];
        else
            glass.center = [toggle convertPoint:center toView:glass.superview];
        shift = 0;
    }
    glass.transform = CGAffineTransformMake(sx, 0, 0, sy, shift, vertical);
    [CATransaction commit];
}
@end

static char driverKey, observerKey;
static ELG16FlexDriver *driver(ELG16Glass *glass) { return objc_getAssociatedObject(glass, &driverKey); }
BOOL G16Lift(ELG16Glass *glass, BOOL on) {
    ELG16FlexDriver *d = driver(glass);
    if (!d)
        return NO;
    [d lift:on];
    return YES;
}
void G16StopFlex(ELG16Glass *glass) { [driver(glass) reset]; }
BOOL G16RetargetTab(ELG16Glass *glass, CGPoint center) { return [driver(glass) retargetTab:center]; }
void G16BeginButtonMotion(UIControl *control, ELG16Glass *glass, UITouch *touch) {
    if (!glass.window || driver(glass).module || driver(glass).group || !G16CanMove() || UIAccessibilityIsVoiceOverRunning() || glass.style == G16Lens ||
        glass.style == G16Selection || glass.faceShape == G16AppFace)
        return;
    ELG16FlexDriver *d = driver(glass);
    if (!d) {
        d = [ELG16FlexDriver new];
        d.surface = glass;
        d.kind = G16ButtonMotion;
        objc_setAssociatedObject(glass, &driverKey, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (d.kind != G16ButtonMotion)
        return;
    d.control = control;
    [d lift:YES];
    if (touch)
        [d input:[touch locationInView:nil] time:touch.timestamp];
}

// Observe the same UITouches even when the legacy control does not send
// drag actions. Never recognize, prevent the native gesture, or delay taps.
@interface ELG16FingerObserver : UIGestureRecognizer
@property (weak) ELG16Glass *glass;
@property (copy) void (^moved)(UITouch *touch); // nothing once it is over
@end
@implementation ELG16FingerObserver {
    __weak UITouch *_tracked;
}
- (BOOL)canPreventGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
}
- (BOOL)canBePreventedByGestureRecognizer:(UIGestureRecognizer *)other {
    return NO;
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_tracked || !_glass || !_glass.window || _glass.hidden || !G16CanMove() ||
        UIAccessibilityIsVoiceOverRunning())
        return;
    UITouch *touch = touches.anyObject;
    CGPoint point = [touch locationInView:_glass];
    if (![self.view isKindOfClass:UISwitch.class] &&
        !CGRectContainsPoint(CGRectInset(_glass.bounds, -8, -8), point))
        return;
    _tracked = touch;
    if (_moved)
        _moved(touch);
    [_glass press:YES at:point];
    [driver(_glass) input:[touch locationInView:nil] time:touch.timestamp];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = _tracked;
    if (!touch || ![touches containsObject:touch])
        return;
    if (_moved)
        _moved(touch);
    [_glass press:YES at:[touch locationInView:_glass]];
    [driver(_glass) input:[touch locationInView:nil] time:touch.timestamp];
}
- (void)finish {
    if (_tracked && _moved)
        _moved(nil);
    if (_tracked)
        [_glass press:NO at:CGPointZero];
    _tracked = nil;
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_tracked || [touches containsObject:_tracked]) {
        [self finish];
        self.state = UIGestureRecognizerStateFailed;
    }
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self finish];
    self.state = UIGestureRecognizerStateFailed;
}
- (void)reset {
    [self finish];
    [super reset];
}
@end

BOOL G16ObserveLens(UIView *view, ELG16Glass *glass) {
    BOOL tab = [view isKindOfClass:UITabBar.class];
    BOOL segment = [view isKindOfClass:UISegmentedControl.class];
    if (!tab && !segment && ![view isKindOfClass:UISwitch.class] && ![view isKindOfClass:UISlider.class])
        return NO;
    ELG16FlexDriver *d = driver(glass);
    if (!d) {
        d = [ELG16FlexDriver new];
        d.surface = glass;
        objc_setAssociatedObject(glass, &driverKey, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    d.control = view;
    d.kind = tab                                   ? G16TabMotion
             : segment                             ? G16SegmentMotion
             : [view isKindOfClass:UISwitch.class] ? G16SwitchMotion
                                                   : G16SliderMotion;
    ELG16FingerObserver *recognizer = objc_getAssociatedObject(view, &observerKey);
    if (!recognizer) {
        recognizer = [[ELG16FingerObserver alloc] initWithTarget:nil action:NULL];
        recognizer.delaysTouchesBegan = NO;
        recognizer.delaysTouchesEnded = NO;
        recognizer.cancelsTouchesInView = NO;
        [view addGestureRecognizer:recognizer];
        objc_setAssociatedObject(view, &observerKey, recognizer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (recognizer.glass != glass) {
        [recognizer finish];
        recognizer.glass = glass;
    }
    return YES;
}

// Tiles of Control Center. What lies in them takes the touches; this only watches.
static ELG16FlexDriver *freeDriver(UIView *view, ELG16Glass *glass) {
    ELG16FlexDriver *d = driver(glass);
    if (!d) {
        d = [ELG16FlexDriver new];
        d.surface = glass;
        objc_setAssociatedObject(glass, &driverKey, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    d.kind = G16ButtonMotion;
    d.control = view;
    return d;
}
static ELG16FingerObserver *watch(UIView *view, ELG16Glass *glass) {
    ELG16FingerObserver *recognizer = objc_getAssociatedObject(view, &observerKey);
    if (!recognizer) {
        recognizer = [[ELG16FingerObserver alloc] initWithTarget:nil action:NULL];
        recognizer.delaysTouchesBegan = NO;
        recognizer.delaysTouchesEnded = NO;
        recognizer.cancelsTouchesInView = NO;
        [view addGestureRecognizer:recognizer];
        objc_setAssociatedObject(view, &observerKey, recognizer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (recognizer.glass != glass) {
        [recognizer finish];
        recognizer.glass = glass;
    }
    return recognizer;
}
void G16ObserveModule(UIView *view, UIView *plate, ELG16Glass *glass) {
    if (!glass || !plate) {
        ELG16FingerObserver *recognizer = objc_getAssociatedObject(view, &observerKey);
        [recognizer finish];
        [driver(recognizer.glass) reset];
        recognizer.glass = nil;
        return;
    }
    freeDriver(view, glass).module = plate;
    UIControl *button = (UIControl *)G16Find(view, @"CCUIButtonModuleView", 5);
    glass.tileLight = [button isKindOfClass:UIControl.class] && !button.selected ? 2.6 : 1; // the button in it shines as well
    watch(view, glass);
}
// Alerts, menus and single buttons whose content lies in the plate.
void G16ObservePlate(UIView *view, UIView *plate, ELG16Glass *glass, CGFloat growth, void (^moved)(UITouch *)) {
    ELG16FlexDriver *d = freeDriver(view, glass);
    d.module = plate;
    d.growth = growth;
    glass.tileLight = glass.tileLight < 0 ? glass.tileLight : 1;
    watch(view, glass).moved = moved;
}
// The buttons of one capsule in a bar.
void G16ObserveGroup(NSArray<UIView *> *buttons, ELG16Glass *glass) {
    ELG16FlexDriver *d = freeDriver(buttons.firstObject, glass);
    for (UIView *button in d.group.allObjects)
        if (![buttons containsObject:button])
            button.layer.sublayerTransform = CATransform3DIdentity;
    d.group = [NSHashTable weakObjectsHashTable];
    for (UIView *button in buttons) {
        [d.group addObject:button];
        G16ForgetControl(button);
        watch(button, glass);
    }
    glass.tileLight = 1;
}
void G16DropModule(UIView *view) {
    ELG16FingerObserver *recognizer = objc_getAssociatedObject(view, &observerKey);
    [recognizer finish];
}
