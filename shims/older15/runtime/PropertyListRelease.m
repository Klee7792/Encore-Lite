// The iOS 15 SwiftUI TypedElement destructor recursively releases both children.
// Put a bound on the number of consecutive calls down a long PropertyList.
#include "../../common/ElleKit.h"
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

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

typedef Element *(*Destroy)(Element * __attribute__((swift_context))) __attribute__((swiftcall));
static Destroy destroy;
static const void *typedCaller;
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
static Element *drain(Element *entry, Walk *outer) {
    Walk walk = { .remaining = SegmentLength };
#if defined(CHAIN_LAB)
    if (outer) stats.nested++;
#endif
    active = &walk;
    follow(&walk, entry);
    Element *result = destroy(entry);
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
    return result;
}

static Element * __attribute__((swiftcall))
boundedDestroy(Element *entry __attribute__((swift_context))) {
    // Guard the call site too: another class could share this small destructor.
    if (__builtin_return_address(0) != typedCaller) return destroy(entry);
#if defined(CHAIN_LAB)
    uintptr_t frame = (uintptr_t)__builtin_frame_address(0);
    if (frame < stats.low) stats.low = frame;
    if (frame > stats.high) stats.high = frame;
    stats.destroyed++;
#endif
    if (entry->count <= ShortTail) return destroy(entry);
    Walk *walk = active;
    if (!walk || walk->expected != entry) return drain(entry, walk);
    follow(walk, entry);
    return destroy(entry);
}

// The return address points immediately after the verified call instruction.
// The UUID and both instruction sequences must match before installing a hook.
static const void *matchedDestructor(void) {
    const char *path = "/System/Library/Frameworks/SwiftUI.framework/SwiftUI";
    void *framework = dlopen(path, RTLD_LAZY | RTLD_NOLOAD);
    if (!framework) return NULL;
    const void *anchor = dlsym(framework, "$s7SwiftUI17EnvironmentValuesVMa");
    Dl_info info;
    // SwiftUI is linked by the compatibility library. Balance the NOLOAD lookup.
    int found = anchor && dladdr(anchor, &info);
    dlclose(framework);
    if (!found || !info.dli_fname || strcmp(info.dli_fname, path)) return NULL;
    const struct mach_header_64 *mh = info.dli_fbase;
    if (mh->magic != MH_MAGIC_64) return NULL;
    // iOS 15.7.1 (19H117), arm64e SwiftUI. Verify the TypedElement call and
    // entire Element destructor, including both calls to swift_release.
    const uint8_t uuid[] = {0x6b,0x45,0xa9,0x0f,0xcf,0x7a,0x3e,0x69,0x92,0x9f,0x61,0x7b,0xe1,0xe4,0xdb,0xd6};
    const uint32_t caller[] = {0xd503237f,0xa9bd57f6,0xa9014ff4,0xa9027bfd,
                               0x910083fd,0xf9400293,0x94006fe9,0xaa0003f5};
    const uint32_t body[] = {0xd503237f,0xa9bf7bfd,0x910003fd,0xf9400e80,0x97478fd3,
                             0xf9401280,0x97478fd1,0xaa1403e0,0xa8c17bfd,0xd65f0fff};
    enum { CallerOffset = 0x32de4, ReturnOffset = CallerOffset + 7 * sizeof(uint32_t), DestructorOffset = 0x4eda0 };
    const uint8_t *position = (const uint8_t *)(mh + 1);
    const uint8_t *end = position + mh->sizeofcmds;
    for (uint32_t i = 0; i < mh->ncmds; i++) {
        if ((size_t)(end - position) < sizeof(struct load_command)) return NULL;
        const struct load_command *cmd = (const void *)position;
        if (cmd->cmdsize < sizeof *cmd || cmd->cmdsize > (size_t)(end - position)) return NULL;
        if (cmd->cmd == LC_UUID && cmd->cmdsize == sizeof(struct uuid_command)) {
            const struct uuid_command *identity = (const void *)cmd;
            if (memcmp(identity->uuid, uuid, sizeof uuid)) return NULL;
            const uint8_t *base = (const uint8_t *)mh;
            if (memcmp(base + CallerOffset, caller, sizeof caller) ||
                memcmp(base + DestructorOffset, body, sizeof body)) return NULL;
            typedCaller = base + ReturnOffset;
            return base + DestructorOffset;
        }
        position += cmd->cmdsize;
    }
    return NULL;
}

#if defined(CHAIN_LAB)
long installReleaseGuard(void) {
#else
#include "../../mobile/ChatGPT1571.h"
static long installReleaseGuard(void) {
#endif
    const void *target = matchedDestructor();
    if (!target) return 0;
    retainElement = dlsym(RTLD_DEFAULT, "swift_retain");
    releaseElement = dlsym(RTLD_DEFAULT, "swift_release");
    EncoreHookFunction hook = encoreHookFunction();
    if (!hook || !retainElement || !releaseElement) return 0;
    hook((void *)target, (void *)boundedDestroy, (void **)&destroy);
    return destroy != NULL;
}

#if !defined(CHAIN_LAB)
__attribute__((constructor)) static void scheduleReleaseGuard(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (isChatGPT1571()) installReleaseGuard();
    });
}
#endif
