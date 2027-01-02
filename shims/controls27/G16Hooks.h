// Only methods with the arguments they are known to have are replaced.
#pragma once
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
static BOOL G16PosterMethod(Class cls, SEL sel, const char *types) {
    Method method = class_getInstanceMethod(cls, sel);
    if (!method || method_getNumberOfArguments(method) != strlen(types) + 1 ||
        *method_getTypeEncoding(method) != types[0])
        return NO;
    for (unsigned i = 1; types[i]; i++) {
        char arg[64];
        method_getArgumentType(method, i + 1, arg, sizeof arg);
        const char *base = arg + strspn(arg, "rnNoORV");
        if (*base != types[i] || (types[i] == '^' && base[1] != '@'))
            return NO;
    }
    return YES;
}

static void G16PosterReplace(Class cls, SEL sel, id block) {
    Method m = class_getInstanceMethod(cls, sel);
    if (m)
        class_replaceMethod(cls, sel, imp_implementationWithBlock(block), method_getTypeEncoding(m));
}
