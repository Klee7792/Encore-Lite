#import "G16.h"

// The older built-in apps ship different artwork. Draw artwork for a
// recognized destination, retaining the real item, badge and accessibility
// element. Unknown titles, localized items and custom images stay native.
typedef NS_ENUM(NSUInteger, G16TabRole) {
    G16RoleNative,
    G16RoleToday,
    G16RoleGames,
    G16RoleApps,
    G16RoleArcade,
    G16RoleSearch,
    G16RoleHome,
    G16RoleRadio,
    G16RoleLibrary
};

static G16TabRole roleFor(NSString *bundle, NSString *title) {
    if ([bundle isEqual:@"com.apple.AppStore"]) {
        if ([title isEqual:@"Today"])
            return G16RoleToday;
        if ([title isEqual:@"Games"])
            return G16RoleGames;
        if ([title isEqual:@"Apps"])
            return G16RoleApps;
        if ([title isEqual:@"Arcade"])
            return G16RoleArcade;
        if ([title isEqual:@"Search"])
            return G16RoleSearch;
    }
    if ([bundle isEqual:@"com.apple.Music"]) {
        if ([title isEqual:@"Home"] || [title isEqual:@"Listen Now"])
            return G16RoleHome;
        if ([title isEqual:@"Radio"])
            return G16RoleRadio;
        if ([title isEqual:@"Library"])
            return G16RoleLibrary;
        if ([title isEqual:@"Search"])
            return G16RoleSearch;
    }
    return G16RoleNative;
}

static void rect(UIBezierPath *p, CGFloat x, CGFloat y, CGFloat w, CGFloat h, CGFloat r) {
    [p appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(x, y, w, h) cornerRadius:r]];
}
static void circle(UIBezierPath *p, CGFloat x, CGFloat y, CGFloat r) {
    [p appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(x - r, y - r, 2 * r, 2 * r)]];
}
static void polygon(UIBezierPath *p, const CGPoint *points, int count) {
    [p moveToPoint:points[0]];
    for (int i = 1; i < count; i++)
        [p addLineToPoint:points[i]];
    [p closePath];
}
static void tile(UIBezierPath *p, CGFloat y, CGFloat h) {
    [p moveToPoint:CGPointMake(3, y + h / 2)];
    [p addQuadCurveToPoint:CGPointMake(4.2, y + h / 2 - 1.6) controlPoint:CGPointMake(3, y + h / 2 - 1)];
    [p addLineToPoint:CGPointMake(13.1, y + 0.5)];
    [p addQuadCurveToPoint:CGPointMake(16.9, y + 0.5) controlPoint:CGPointMake(15, y - 0.35)];
    [p addLineToPoint:CGPointMake(25.8, y + h / 2 - 1.6)];
    [p addQuadCurveToPoint:CGPointMake(25.8, y + h / 2 + 1.6) controlPoint:CGPointMake(28.1, y + h / 2)];
    [p addLineToPoint:CGPointMake(16.9, y + h - 0.5)];
    [p addQuadCurveToPoint:CGPointMake(13.1, y + h - 0.5) controlPoint:CGPointMake(15, y + h + 0.35)];
    [p addLineToPoint:CGPointMake(4.2, y + h / 2 + 1.6)];
    [p addQuadCurveToPoint:CGPointMake(3, y + h / 2) controlPoint:CGPointMake(3, y + h / 2 + 1)];
    [p closePath];
}
static void shelf(UIBezierPath *p, CGFloat y, CGFloat half) {
    CGFloat x = 15 - half;
    [p moveToPoint:CGPointMake(x, y)];
    [p addQuadCurveToPoint:CGPointMake(x + 1.5, y - 1) controlPoint:CGPointMake(x, y - 1.4)];
    [p addLineToPoint:CGPointMake(13, y + 4)];
    [p addQuadCurveToPoint:CGPointMake(17, y + 4) controlPoint:CGPointMake(15, y + 5)];
    [p addLineToPoint:CGPointMake(30 - x - 1.5, y - 1)];
    [p addQuadCurveToPoint:CGPointMake(30 - x, y) controlPoint:CGPointMake(30 - x, y - 1.4)];
    [p addLineToPoint:CGPointMake(30 - x, y + 1.5)];
    [p addLineToPoint:CGPointMake(17, y + 7)];
    [p addQuadCurveToPoint:CGPointMake(13, y + 7) controlPoint:CGPointMake(15, y + 8)];
    [p addLineToPoint:CGPointMake(x, y + 1.5)];
    [p closePath];
}

static UIBezierPath *symbol(G16TabRole role) {
    UIBezierPath *p = [UIBezierPath bezierPath];
    switch (role) {
    case G16RoleToday:
        rect(p, 5, 1.5, 20, 25, 4);
        rect(p, 7, 3.5, 16, 21, 2.3);
        rect(p, 10, 6.6, 10, 1.4, .7);
        rect(p, 10, 9.6, 6.4, 1.4, .7);
        rect(p, 9, 12.5, 12, 10, 1.6);
        break;
    case G16RoleGames:
        [p moveToPoint:CGPointMake(3, 17.5)];
        [p addQuadCurveToPoint:CGPointMake(13, 8) controlPoint:CGPointMake(5, 8.3)];
        [p addQuadCurveToPoint:CGPointMake(26.5, 1.5) controlPoint:CGPointMake(20, 2.2)];
        [p addQuadCurveToPoint:CGPointMake(27, 2.2) controlPoint:CGPointMake(27.2, 1.4)];
        [p addQuadCurveToPoint:CGPointMake(21.2, 15) controlPoint:CGPointMake(26.5, 9)];
        [p addQuadCurveToPoint:CGPointMake(11.7, 25.5) controlPoint:CGPointMake(20.4, 24)];
        [p addLineToPoint:CGPointMake(12.7, 20)];
        [p addLineToPoint:CGPointMake(8.1, 15.5)];
        [p closePath];
        circle(p, 20, 8.6, 2.05);
        [p moveToPoint:CGPointMake(3, 26)];
        [p addCurveToPoint:CGPointMake(8.5, 19.3)
             controlPoint1:CGPointMake(4, 23)
             controlPoint2:CGPointMake(2, 19.7)];
        [p addCurveToPoint:CGPointMake(3, 26)
             controlPoint1:CGPointMake(13, 24.3)
             controlPoint2:CGPointMake(7.9, 26)];
        [p closePath];
        break;
    case G16RoleApps:
        tile(p, 2.4, 12);
        shelf(p, 13, 12);
        shelf(p, 18.4, 12);
        break;
    case G16RoleArcade:
        tile(p, 9.6, 12.5);
        shelf(p, 18.8, 13.5);
        circle(p, 15, 5.2, 3.6);
        rect(p, 13.7, 9.2, 2.6, 7.6, 1.1);
        circle(p, 7.4, 16, 1.35);
        break;
    case G16RoleHome:
        [p moveToPoint:CGPointMake(3.5, 12)];
        [p addLineToPoint:CGPointMake(14, 2.4)];
        [p addQuadCurveToPoint:CGPointMake(16, 2.4) controlPoint:CGPointMake(15, 1.6)];
        [p addLineToPoint:CGPointMake(26.5, 12)];
        [p addLineToPoint:CGPointMake(26.5, 25)];
        [p addQuadCurveToPoint:CGPointMake(25.5, 26) controlPoint:CGPointMake(26.5, 26)];
        [p addLineToPoint:CGPointMake(18.5, 26)];
        [p addLineToPoint:CGPointMake(18.5, 18.8)];
        [p addQuadCurveToPoint:CGPointMake(17.5, 17.8) controlPoint:CGPointMake(18.5, 17.8)];
        [p addLineToPoint:CGPointMake(12.5, 17.8)];
        [p addQuadCurveToPoint:CGPointMake(11.5, 18.8) controlPoint:CGPointMake(11.5, 17.8)];
        [p addLineToPoint:CGPointMake(11.5, 26)];
        [p addLineToPoint:CGPointMake(4.5, 26)];
        [p addQuadCurveToPoint:CGPointMake(3.5, 25) controlPoint:CGPointMake(3.5, 26)];
        [p closePath];
        break;
    case G16RoleRadio: {
        circle(p, 15, 14, 2.1);
        for (int i = 0; i < 3; ++i)
            for (int j = 0; j < 2; ++j) {
                CGFloat a = M_PI * j, span = 0.68 + i * 0.04;
                UIBezierPath *arc = [UIBezierPath bezierPathWithArcCenter:CGPointMake(15, 14)
                                                                   radius:5 + 4.25 * i
                                                               startAngle:a - span
                                                                 endAngle:a + span
                                                                clockwise:YES];
                CGPathRef expanded = CGPathCreateCopyByStrokingPath(arc.CGPath, NULL, 1.75, kCGLineCapRound,
                                                                    kCGLineJoinRound, 1);
                [p appendPath:[UIBezierPath bezierPathWithCGPath:expanded]];
                CGPathRelease(expanded);
            }
        break;
    }
    case G16RoleLibrary:
        rect(p, 10, 1, 10, 1.6, .8);
        rect(p, 8, 4, 14, 1.7, .85);
        rect(p, 5, 7.2, 20, 19.7, 2.7);
        polygon(p,
                (CGPoint[]){{12, 12.5},
                            {20, 10},
                            {20, 20},
                            {18.8, 20},
                            {18.8, 13.7},
                            {13.2, 15.3},
                            {13.2, 21.8},
                            {12, 21.8}},
                8);
        circle(p, 11.4, 21.8, 1.8);
        circle(p, 18.2, 20, 1.8);
        break;
    case G16RoleSearch:
        circle(p, 13, 12, 9);
        circle(p, 13, 12, 7);
        polygon(p, (CGPoint[]){{18, 19.6}, {20.7, 17.2}, {26, 23.4}, {26, 25}, {24, 25.5}}, 5);
        break;
    default:
        break;
    }
    return p;
}

@interface ELG16TabSymbol : UIView
@property G16TabRole role;
@property (weak) UIView *original;
@end
@implementation ELG16TabSymbol
+ (Class)layerClass {
    return CAShapeLayer.class;
}
@end

static char artworkKey;
#ifdef G16_HOST_TEST
static char bundleKey;
void G16TestTabBundle(UITabBar *bar, NSString *bundle) {
    objc_setAssociatedObject(bar, &bundleKey, bundle, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
#endif

void G16TabArtwork(UIControl *button, UIView *image, NSString *title, CGPoint center, UIColor *ink) {
    ELG16TabSymbol *artwork = objc_getAssociatedObject(button, &artworkKey);
    NSString *bundle = NSBundle.mainBundle.bundleIdentifier;
#ifdef G16_HOST_TEST
    bundle = objc_getAssociatedObject(button.superview, &bundleKey) ?: bundle;
#endif
    G16TabRole role = title.length ? roleFor(bundle, title) : G16RoleNative;
    if (![image isKindOfClass:UIImageView.class] || !((UIImageView *)image).image ||
        ((UIImageView *)image).image.renderingMode == UIImageRenderingModeAlwaysOriginal)
        role = G16RoleNative;
    if (artwork && (role == G16RoleNative || artwork.original != image)) {
        G16RestoreBackground(artwork.original);
        [artwork removeFromSuperview];
        objc_setAssociatedObject(button, &artworkKey, nil, OBJC_ASSOCIATION_ASSIGN);
        artwork = nil;
    }
    if (role == G16RoleNative)
        return;
    if (!artwork) {
        artwork = [[ELG16TabSymbol alloc] initWithFrame:CGRectMake(0, 0, 30, 28)];
        artwork.userInteractionEnabled = NO;
        artwork.accessibilityElementsHidden = YES;
        artwork.original = image;
        UIView *badge = G16Ivar(button, "_badge");
        if (badge.superview == button)
            [button insertSubview:artwork belowSubview:badge];
        else
            [button addSubview:artwork];
        objc_setAssociatedObject(button, &artworkKey, artwork, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    G16HideBackground(image);
    if (button.superview.bounds.size.width == G16_PHONE_REFERENCE_WIDTH) {
        center.x += G16_PHONE_LENS_OFFSET;
        center.y -= G16_PHONE_LENS_OFFSET;
    }
    if (!CGPointEqualToPoint(artwork.center, center))
        artwork.center = center;
    CAShapeLayer *layer = (CAShapeLayer *)artwork.layer;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (artwork.role != role) {
        artwork.role = role;
        layer.path = symbol(role).CGPath;
        layer.fillRule = kCAFillRuleEvenOdd;
    }
    layer.fillColor = ink.CGColor;
    [CATransaction commit];
}

UIView *G16TabArtworkView(UIControl *button) { return objc_getAssociatedObject(button, &artworkKey); }
