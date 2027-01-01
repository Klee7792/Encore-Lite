// SwiftUI keeps the values of an environment in a list. To iOS 15 and 16 the end of one element is the end of the next, inside of it: about 16,000 of them are
// more than the stack of the main thread holds, and the app ends (a long conversation in ChatGPT, pull request 308 by ifyz; a program that sets two values
// 8,000 times does it too, on 15.8.8 and 16.7). This puts a bound on the number of consecutive calls down such a list.
//
// Nothing here goes by a version or an address. A list of two elements is made, looked at, and asked for its destructor; if it is not as expected, all stays as it is.
#include "../common/ElleKit.h"
#include <ptrauth.h>
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>
#import <objc/runtime.h>

typedef struct Element {
    const void *metadata;
    uintptr_t referenceCounts;
    const void *key;
    const struct Element *before;
    const struct Element *after;
    intptr_t count;
} Element;
_Static_assert(offsetof(Element, before) == 24 && offsetof(Element, after) == 32 &&
               offsetof(Element, count) == 40, "Unexpected PropertyList layout");

typedef void (*Destroy)(Element * __attribute__((swift_context))) __attribute__((swiftcall));
static Destroy destroy;
static const Element *(*retainElement)(const Element *);
static void (*releaseElement)(const Element *);

// A shared tail stops the walk naturally when its owner releases it. Follow
// only the expected child. A side branch or a reentrant value destructor gets
// its own stack-local walk, and restores the outer one when it returns.
enum { SegmentLength = 64, ShortTail = 128 };
typedef struct {
    const Element *expected;
    const Element *held;
    unsigned remaining;
} Walk;
static _Thread_local Walk *active;

#if defined(CHAIN_LAB)
static _Thread_local struct {
    uintptr_t low, high;
    long destroyed, held, balanced, nested;
} stats;
void resetReleaseStats(void) {
    if (active) abort();
    memset(&stats, 0, sizeof stats);
    stats.low = UINTPTR_MAX;
}
long destroyedElements(void) { return stats.destroyed; }
long heldElements(void) { return stats.held; }
long balancedElements(void) { return stats.balanced; }
long nestedWalks(void) { return stats.nested; }
long stackSpan(void) { return stats.destroyed ? (long)(stats.high - stats.low) : 0; }
#endif

static inline void follow(Walk *walk, const Element *entry) {
    const Element *next = entry->after;
    if (entry->before && entry->before->count >= entry->count / 2)
        next = entry->before;
    if (--walk->remaining || !next) {
        walk->expected = next;
        return;
    }
    // The original destructor will consume its reference. Keep precisely one
    // extra reference until that segment has unwound. All links stay immutable.
    walk->expected = NULL;
    walk->held = retainElement(next);
#if defined(CHAIN_LAB)
    stats.held++;
#endif
}

__attribute__((noinline))
static void drain(Element *entry, Walk *outer) {
    Walk walk = { .remaining = SegmentLength };
#if defined(CHAIN_LAB)
    if (outer) stats.nested++;
#endif
    active = &walk;
    follow(&walk, entry);
    destroy(entry);
    while (walk.held) {
        const Element *next = walk.held;
        walk.held = NULL;
        walk.expected = next;
        walk.remaining = SegmentLength;
        releaseElement(next);
#if defined(CHAIN_LAB)
        stats.balanced++;
#endif
    }
    active = outer;
}

static void __attribute__((swiftcall))
boundedDestroy(Element *entry __attribute__((swift_context))) {
#if defined(CHAIN_LAB)
    uintptr_t frame = (uintptr_t)__builtin_frame_address(0);
    if (frame < stats.low) stats.low = frame;
    if (frame > stats.high) stats.high = frame;
    stats.destroyed++;
#endif
    if (entry->count <= ShortTail) { destroy(entry); return; }
    Walk *walk = active;
    if (!walk || walk->expected != entry) { drain(entry, walk); return; }
    follow(walk, entry);
    destroy(entry);
}

// What is called at the end of an element: the word two before the class itself (swift/ABI/Metadata.h, HeapMetadataHeader). TypedElement is generic, and
// all its kinds have the same function, which both elements of the list have to agree on.
static void *destructorOf(const Element *element) {
    const Class cls = object_getClass((__bridge id)(const void *)element), super = class_getSuperclass(cls);
    if (!super || strcmp(class_getName(super), "_TtCV7SwiftUI12PropertyList7Element") || class_getInstanceSize(super) < sizeof(Element)) return NULL;
    return ptrauth_strip(((void *const *)(__bridge const void *)cls)[-2], ptrauth_key_function_pointer);
}
typedef struct { const Element *list; const void *tracker; } Values;
static void *findDestructor(void) {
    void *framework = dlopen("/System/Library/Frameworks/SwiftUI.framework/SwiftUI", RTLD_LAZY);
    if (!framework) return NULL;
    struct { const void *type; size_t state; } (*typeOf)(size_t) __attribute__((swiftcall)) = dlsym(framework, "$s7SwiftUI17EnvironmentValuesVMa");
    void (*make)(void *__attribute__((swift_indirect_result))) __attribute__((swiftcall)) = dlsym(framework, "$s7SwiftUI17EnvironmentValuesVACycfC");
    typedef void (*Set)(double, void *__attribute__((swift_context))) __attribute__((swiftcall));
    const Set scale = (Set)dlsym(framework, "$s7SwiftUI17EnvironmentValuesV12displayScale12CoreGraphics7CGFloatVvs"),
              spacing = (Set)dlsym(framework, "$s7SwiftUI17EnvironmentValuesV11lineSpacing12CoreGraphics7CGFloatVvs");
    if (!typeOf || !make || !scale || !spacing) return NULL;
    const size_t *const *const type = typeOf(0).type;
    if (!type || ((const size_t *)ptrauth_strip(type[-1], ptrauth_key_process_independent_data))[8] != sizeof(Values)) return NULL;
    Values values = {0};
    make(&values);
    void *found = NULL;
    if (!values.list) {
        scale(2, &values);
        spacing(1, &values);
        const Element *second = values.list, *first = second ? second->after : NULL;
        if (first && !second->before && !first->before && !first->after && second->count == 2 && first->count == 1) {
            found = destructorOf(first);
            if (found != destructorOf(second) || !encoreIsCode(found)) found = NULL;
        }
    }
    releaseElement(values.list);
    releaseElement(values.tracker);
    return found;
}

#if defined(CHAIN_LAB)
long installReleaseGuard(void) {
#else
__attribute__((constructor)) static void installReleaseGuard(void) {
#endif
    retainElement = dlsym(RTLD_DEFAULT, "swift_retain");
    releaseElement = dlsym(RTLD_DEFAULT, "swift_release");
    const EncoreHookFunction hook = encoreHookFunction();
    void *target = hook && retainElement && releaseElement ? findDestructor() : NULL;
    if (target) hook(target, (void *)boundedDestroy, (void **)&destroy);
#if defined(CHAIN_LAB)
    return destroy != NULL;
#endif
}
