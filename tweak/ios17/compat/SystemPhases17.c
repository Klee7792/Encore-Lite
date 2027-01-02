// SwiftUI's own PhaseAnimator.init(_:content:animation:), for encoreSteady in More17.swift. The library exports its replacement under Apple's name, so that name
// would lead back to it: build_compat.py renames the library's own use, and here the new name leads to SwiftUI (as in shims/mobile/SystemGesture.c).
#include <dlfcn.h>
#define PHASES "13PhaseAnimatorV_7content9animationACyxq_Gqd___q_xcAA9AnimationVSgxctc7ElementQyd__RszSTRd__lufC"
__attribute__((visibility("hidden"))) const void *encoreSystemPhases;
__asm__(".text\n.p2align 2\n.private_extern \"_$s7ENCOREU" PHASES "\"\n\"_$s7ENCOREU" PHASES "\":\n"
        "adrp x16, _encoreSystemPhases@PAGE\nldr x16, [x16, _encoreSystemPhases@PAGEOFF]\nbr x16\n");
__attribute__((constructor)) static void find(void) {
    void *swiftui = dlopen("/System/Library/Frameworks/SwiftUI.framework/SwiftUI", RTLD_LAZY);
    if (swiftui) encoreSystemPhases = dlsym(swiftui, "$s7SwiftUI" PHASES);
}
