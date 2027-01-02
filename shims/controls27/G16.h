#pragma once
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "G16Geometry.h"

typedef NS_ENUM(NSInteger, G16Style) {
    G16Regular,
    G16Clear,
    G16Panel,
    G16Lens,
    G16Icon,
    G16Selection,
    G16Accent
};
typedef NS_OPTIONS(unsigned, G16Options) {
    G16Enabled = 1,
    G16Apps = 2,
    G16Shell = 4,
    G16Controls = 8,
    G16Icons = 16,
    G16Refraction = 32,
    G16Motion = 64,
    G16Minimize = 128
};
enum {
    G16KindAutomatic = -1,
    // No glass, only iOS 27's vibrant fills: Control Center buttons, then alert buttons and fields.
    G16KindFill = 100,
    G16KindAction,
    G16KindValue, // the filled part of a Control Center slider
    G16KindRim, // only the light on the edge, over whatever is below
    G16KindFilm // the scroll edge under a bar
};
extern unsigned G16Flags;
extern CGFloat G16Tint;
extern NSString *const G16MaterialChanged;
void G16StartPreferences(BOOL springboard);
void G16InstallUIKit(void);
void G16TabArtwork(UIControl *button, UIView *image, NSString *title, CGPoint center, UIColor *ink);
void G16InstallShell(void);
void G16InstallCenterSizing(void);
void G16InstallConnectivity(void);
void G16InstallFocus(void);
void G16InstallPower(void);
void G16InstallNotices(void);
BOOL G16NoticePreviews(void);
CGFloat G16NoticeTop(void);
void G16InstallCover(void);
void G16InstallSystemIcons(BOOL shell);
BOOL G16HasSystemIcon(NSString *bundle);
BOOL G16ConnectivityTiles(UIView *container);
BOOL G16CenterUnlocked(void);
CGFloat G16ExpandedRadius(void);
CGFloat G16DisplayCorner(UIView *view);
BOOL G16HidesBackground(UIView *view); // whether glass has taken its place
// The linker takes these two from AppKit when the library for iOS 15 and 16 is built on a Mac.
#define NSFontAttributeName @"NSFont"
#define NSKernAttributeName @"NSKern"
// Not @available: the library for iOS 15 is compiled as if for iOS 16, where the compiler takes that for granted.
static inline BOOL G16Since(NSInteger major) {
    static NSInteger here;
    if (!here)
        here = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    return here >= major;
}
void G16HookLayout(NSString *name, void (^apply)(UIView *));
UIView *G16Ivar(id object, const char *key);
BOOL G16Is(UIView *view, NSString *name);
UIView *G16Find(UIView *parent, NSString *name, NSInteger depth);
void G16HideBackground(UIView *view);
void G16RestoreBackground(UIView *view);
void G16Round(UIView *view, CGFloat radius);
void G16ObserveControl(UIControl *control, UIView *surface);
void G16Animate(CALayer *layer, NSString *key, id value, BOOL lift, BOOL large);
BOOL G16CanMove(void);
CGFloat G16IconDistance(CGFloat x, CGFloat y, CGFloat *pole);
void G16IconShape(UIView *host, BOOL enabled);
UIView *G16IconAccessory(UIView *host);
void G16AppLight(UIView *view, BOOL contrast);

typedef NS_ENUM(NSInteger, G16FaceShape) {
    G16DefaultFace,
    G16AlertFace,
    G16TabFace,
    G16SheetFace,
    G16MenuFace,
    G16AppFace,
    G16FloatingSheetFace
};

@interface ELG16Glass : UIView
@property (nonatomic) BOOL field; // a search field
@property (nonatomic) BOOL faint; // a pressed action of an alert
@property (nonatomic) CGFloat tileLight; // a tile of Control Center: how often the touch light shows, 1 or about 3
@property (nonatomic, readonly) G16Style style;
@property (nonatomic) CGFloat radius;
@property (nonatomic) UIColor *accent;
@property (nonatomic) UIColor *restingFill;
@property (nonatomic) G16FaceShape faceShape;
// One of G16Kind. By default the style and face decide.
@property (nonatomic) NSInteger kind;
// The number of a distance field that replaces the rounded rectangle.
@property (nonatomic) unsigned shape;
// A resting knob without the shadow, as in switches.
@property (nonatomic) BOOL flat;
// The recipe's size when it does not follow the shape. Zero follows it.
@property (nonatomic) CGFloat half;
// Changes to the recipe of this surface alone.
@property (nonatomic) NSDictionary<NSString *, NSNumber *> *overrides;
- (instancetype)initWithStyle:(G16Style)style;
- (void)place:(CGRect)frame radius:(CGFloat)radius animate:(BOOL)animate;
- (void)press:(BOOL)pressed at:(CGPoint)point;
@property (nonatomic, readonly) BOOL pressed;
// Light under a finger that rests on something above this glass: 0 to 1, in points of its own bounds.
- (void)shine:(CGFloat)amount at:(CGPoint)point;
// Called when a finger lands on it.
@property (nonatomic, copy) void (^touched)(void);
// Clear glass becomes frosted glass: 0 to 1 of what the recipe says.
- (void)thin:(CGFloat)strength;
// Another piece of glass draws this one for now.
@property (nonatomic) BOOL joined;
// The outline becomes a smooth union of up to four rounded rectangles, in the coordinates of the superview.
// Drawn digits: the given columns appear, or leave, through a soft edge that rises over them.
- (void)wipe:(CGRect)columns leaving:(BOOL)leaving delay:(NSTimeInterval)delay;
- (void)join:(const CGRect *)rects radii:(const CGFloat *)radii count:(NSUInteger)count smoothness:(CGFloat)smoothness;
@end
// Lets the given pieces flow together inside of their host for a while.
void G16MergeNeighbors(ELG16Glass *glass, BOOL moving);
void G16Merge(UIView *host, NSArray<ELG16Glass *> *members, CGFloat smoothness, NSTimeInterval time);

BOOL G16Lift(ELG16Glass *glass, BOOL on);
BOOL G16StockSliderTrack(UISlider *s);
BOOL G16RetargetTab(ELG16Glass *glass, CGPoint center);
BOOL G16ObserveLens(UIView *view, ELG16Glass *glass);
void G16BeginButtonMotion(UIControl *control, ELG16Glass *glass, UITouch *touch);
void G16StopFlex(ELG16Glass *glass);
// A tile of Control Center grows and leans with the finger. No glass: stop watching.
void G16ObserveModule(UIView *view, UIView *plate, ELG16Glass *glass);
void G16DropModule(UIView *view);
void G16ForgetControl(UIView *control);
void G16ObservePlate(UIView *view, UIView *plate, ELG16Glass *glass, CGFloat growth, void (^moved)(UITouch *));
void G16ObserveField(UIView *field, ELG16Glass *plate);
void G16ObserveGroup(NSArray<UIView *> *buttons, ELG16Glass *glass);
BOOL G16ModuleGrows(UIView *content);
ELG16Glass *G16Place(UIView *host, G16Style style, CGRect rect, CGFloat radius);
ELG16Glass *G16PlaceKind(UIView *host, NSInteger kind, CGRect rect, CGFloat radius);
ELG16Glass *G16Current(UIView *host);
void G16Remove(UIView *host);
void G16InstallKeys(void);
void G16InstallMenuMotion(void);
void G16InstallSpotlight(void);
void G16InstallSafari(void);
ELG16Glass *G16KeyboardGlass(UIView *content, UIView *backdrop, BOOL dark);
extern CGFloat G16ShapeScale;
unsigned G16WriteShape(CGPathRef path, CGSize size);
void G16DeleteShape(unsigned number);
BOOL G16ShapeWaits(unsigned number); // still on its way to the compositor
void G16ServeShapes(void);
extern NSString *const G16ShapeArrived; // object: the number
id G16Vibrant(float saturation, float gain, float bias);
// How iOS 27 mixes symbols on glass with what lies below: in a tint color, or plain black and white.
id G16TintInk(UIColor *tint, BOOL dark);
id G16PlainInk(BOOL dark);
// Draws the tabs again inside of a lens that is lifted off the bar, for as long as it is.
void G16WatchLens(UIView *bar, ELG16Glass *lens, NSArray<UIControl *> *buttons, NSTimeInterval time);
// Text, symbols and rules on glass shift what lies behind them instead of covering it. Colors that iOS 27
// does not treat that way stay as they are.
void G16GlassInk(UIView *view, BOOL on);
void G16GlassInkInside(UIView *root, BOOL on, NSInteger depth);
BOOL G16InGlassSheet(UIView *view);
void G16SheetInk(UIView *row);
id G16ToneFilter(float saturation, float gain, float bias); // for backdrops
#ifdef G16_TEST_MACHINE
// Parts of the wallpaper editor that a test wants without: letters in /var/jb/noposter.
static inline BOOL G16TestOff(char part) {
    char parts[32] = {0};
    FILE *f = fopen("/var/jb/noposter", "r");
    if (!f)
        return NO;
    fread(parts, 1, sizeof parts - 1, f);
    fclose(f);
    return strchr(parts, part) != NULL;
}
#else
#define G16TestOff(part) NO
#endif
