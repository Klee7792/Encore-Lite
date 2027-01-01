// UIGlassEffect and UIGlassContainerEffect of iOS 26, and the glass configurations of buttons. The glass is an EncoreGlassPlate (GlassView.m) at the bottom of an
// effect view's content; the view itself gets no effect of UIKit's.
#import "GlassView.h"
#import <objc/runtime.h>

#define EXPORT __attribute__((visibility("default")))

EXPORT __attribute__((objc_runtime_name("UIGlassEffect"))) @interface EncoreGlassEffect : UIVisualEffect
@property (nonatomic, getter=isInteractive) BOOL interactive;
@property (nonatomic, copy) UIColor *tintColor;
@property (nonatomic) NSInteger encoreStyle;            // 0 regular, 1 clear
@property (nonatomic) BOOL encoreProminent;             // of a button: in its tint color
@end
EXPORT __attribute__((objc_runtime_name("UIGlassContainerEffect"))) @interface EncoreGlassContainerEffect : UIVisualEffect
@property (nonatomic) CGFloat spacing;
@end

@implementation EncoreGlassEffect
+ (instancetype)effectWithStyle:(NSInteger)style { EncoreGlassEffect *it = [self new]; it.encoreStyle = style; return it; }
- (id)copyWithZone:(NSZone *)zone {
    EncoreGlassEffect *it = [self.class new];
    it.interactive = self.interactive; it.tintColor = self.tintColor; it.encoreStyle = self.encoreStyle; it.encoreProminent = self.encoreProminent;
    return it;
}
- (BOOL)isEqual:(EncoreGlassEffect *)other {
    return self == other || ([other isKindOfClass:EncoreGlassEffect.class] && self.interactive == other.interactive && self.encoreStyle == other.encoreStyle && self.encoreProminent == other.encoreProminent
                             && (self.tintColor == other.tintColor || [self.tintColor isEqual:other.tintColor]));
}
- (NSUInteger)hash { return self.encoreStyle ^ self.interactive << 2 ^ self.encoreProminent << 3 ^ self.tintColor.hash; }
@end
@implementation EncoreGlassContainerEffect
- (id)copyWithZone:(NSZone *)zone { EncoreGlassContainerEffect *it = [self.class new]; it.spacing = self.spacing; return it; }
- (BOOL)isEqual:(EncoreGlassContainerEffect *)other { return self == other || ([other isKindOfClass:EncoreGlassContainerEffect.class] && self.spacing == other.spacing); }
- (NSUInteger)hash { return (NSUInteger)self.spacing; }
@end

static char effectKey, plateKey, groupKey;
static UIView *buttonOf(UIView *view) {
    for (UIView *v = view.superview; v && ![v isKindOfClass:UIWindow.class]; v = v.superview) if ([v isKindOfClass:UIButton.class]) return v;
    return nil;
}
static BOOL isGlass(id effect) { return [effect isKindOfClass:EncoreGlassEffect.class] || [effect isKindOfClass:EncoreGlassContainerEffect.class]; }
static void place(UIVisualEffectView *view) {
    EncoreGlassEffect *effect = objc_getAssociatedObject(view, &effectKey);
    EncoreGlassPlate *plate = objc_getAssociatedObject(view, &plateKey);
    if ([effect isKindOfClass:EncoreGlassContainerEffect.class]) {
        EncoreGlassGroup *group = objc_getAssociatedObject(view, &groupKey) ?: [EncoreGlassGroup new];
        group.spacing = ((EncoreGlassContainerEffect *)effect).spacing;
        objc_setAssociatedObject(view, &groupKey, group, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else objc_setAssociatedObject(view, &groupKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (![effect isKindOfClass:EncoreGlassEffect.class]) {
        [plate removeFromSuperview];
        objc_setAssociatedObject(view, &plateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!plate) {
        plate = [[EncoreGlassPlate alloc] initWithFrame:view.contentView.bounds];
        plate.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        plate.layer.zPosition = -1000;
        plate.cornerSource = view.layer;
        view.contentView.clipsToBounds = NO;           // for its shadow, and for pieces that flow together
        objc_setAssociatedObject(view, &plateKey, plate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        // As with UIKit's effects: one that is set inside of an animation comes in with it.
        [UIView performWithoutAnimation:^{ plate.alpha = 0; [view.contentView insertSubview:plate atIndex:0]; }];
        plate.alpha = 1;
    }
    plate.clear = effect.encoreStyle == 1;
    plate.prominent = effect.encoreProminent;
    plate.tint = effect.tintColor;
    plate.moved = effect.encoreProminent || buttonOf(view) ? buttonOf(view) ?: view : view;
    plate.interactive = effect.interactive;
}
// The container around it, and the button, are known once it is in a window.
static void settle(UIVisualEffectView *view) {
    EncoreGlassPlate *plate = objc_getAssociatedObject(view, &plateKey);
    if (!plate) return;
    EncoreGlassGroup *group = nil;
    for (UIView *v = view.superview; v && !group; v = v.superview) group = objc_getAssociatedObject(v, &groupKey);
    plate.group = group;
    plate.moved = buttonOf(view) ?: view;
    [plate refresh];
}

typedef id (*Init)(id, SEL, id); typedef void (*Set)(id, SEL, id); typedef id (*Get)(id, SEL); typedef void (*Plain)(id, SEL);
static IMP replace(Class cls, SEL name, id block) {
    Method method = class_getInstanceMethod(cls, name);
    if (!method) return NULL;
    IMP before = method_getImplementation(method), ours = imp_implementationWithBlock(block);
    if (!class_addMethod(cls, name, ours, method_getTypeEncoding(method))) method_setImplementation(method, ours);
    return before;
}
static UIButtonConfiguration *configuration(BOOL clear, BOOL prominent) {
    UIButtonConfiguration *it = [UIButtonConfiguration grayButtonConfiguration];
    EncoreGlassEffect *glass = [EncoreGlassEffect effectWithStyle:clear];
    glass.interactive = YES; glass.encoreProminent = prominent;
    UIBackgroundConfiguration *background = it.background;
    background.backgroundColor = UIColor.clearColor;
    background.backgroundColorTransformer = nil;
    background.visualEffect = glass;
    it.background = background;
    it.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    it.baseForegroundColor = prominent ? UIColor.whiteColor : UIColor.labelColor;
    return it;
}
// For UIKitMore.swift. look: 1 clear, 2 prominent
__attribute__((visibility("hidden"))) UIVisualEffect *encoreGlassEffectMake(long look) {
    EncoreGlassEffect *glass = [EncoreGlassEffect effectWithStyle:look & 1];
    glass.interactive = YES; glass.encoreProminent = (look & 2) != 0;
    return glass;
}

__attribute__((constructor)) static void install(void) {
    Class view = UIVisualEffectView.class;
    static IMP init, set, get, moved, layout;
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26 || init) return;
    init = replace(view, @selector(initWithEffect:), ^id(id self, id effect) {
        id it = ((Init)init)(self, @selector(initWithEffect:), isGlass(effect) ? nil : effect);
        if (isGlass(effect)) { objc_setAssociatedObject(it, &effectKey, effect, OBJC_ASSOCIATION_COPY_NONATOMIC); place(it); }
        return it;
    });
    set = replace(view, @selector(setEffect:), ^(id self, id effect) {
        const BOOL was = objc_getAssociatedObject(self, &effectKey) != nil, is = isGlass(effect);
        if (was || is) { objc_setAssociatedObject(self, &effectKey, is ? effect : nil, OBJC_ASSOCIATION_COPY_NONATOMIC); place(self); settle(self); }
        ((Set)set)(self, @selector(setEffect:), is ? nil : effect);
    });
    get = replace(view, @selector(effect), ^id(id self) { return objc_getAssociatedObject(self, &effectKey) ?: ((Get)get)(self, @selector(effect)); });
    moved = replace(view, @selector(didMoveToWindow), ^(UIView *self) { ((Plain)moved)(self, @selector(didMoveToWindow)); if (self.window) settle((id)self); });
    // The corners of the view can change without its size.
    layout = replace(view, @selector(layoutSubviews), ^(UIView *self) { ((Plain)layout)(self, @selector(layoutSubviews)); [(UIView *)objc_getAssociatedObject(self, &plateKey) setNeedsLayout]; });
    const struct { const char *name; BOOL clear, prominent; } kinds[] = {{"glassButtonConfiguration", NO, NO}, {"prominentGlassButtonConfiguration", NO, YES}, {"clearGlassButtonConfiguration", YES, NO}, {"prominentClearGlassButtonConfiguration", YES, YES}};
    for (int i = 0; i < 4; i++) {
        const BOOL clear = kinds[i].clear, prominent = kinds[i].prominent;
        class_replaceMethod(object_getClass(UIButtonConfiguration.class), sel_registerName(kinds[i].name), imp_implementationWithBlock(^id(id self) { return configuration(clear, prominent); }), "@@:");
    }
}
