// A piece of Liquid Glass: see GlassView.m. Also what SwiftUI's half (tweak/ios17/compat/Glass17.swift) calls, by these names.
#pragma once
#import <UIKit/UIKit.h>

// Pieces that flow together when they are closer than `spacing`: GlassEffectContainer and UIGlassContainerEffect.
@interface EncoreGlassGroup : NSObject
@property (nonatomic) CGFloat spacing;
@end

@interface EncoreGlassPlate : UIView
@property (nonatomic) BOOL clear, interactive, prominent;       // prominent: in the tint color of the view it is in
@property (nonatomic, copy) UIColor *tint;
@property (nonatomic, copy) CGPathRef (^outline)(CGRect);       // +1. Without one it is a capsule, or has the corners of `cornerSource`
@property (nonatomic, weak) CALayer *cornerSource;
@property (nonatomic, strong) EncoreGlassGroup *group;
@property (nonatomic, copy) id unionID;                         // those of a group with the same one are a single shape around all of them
@property (nonatomic, weak) UIView *moved;                      // what stretches with it under a finger; without one `motion` is told
@property (nonatomic, copy) void (^motion)(CGFloat x, CGFloat y, CGFloat dx, CGFloat dy);
- (void)refresh;
@end
