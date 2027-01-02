// Small things of iOS 26 outside Swift.
#import <UIKit/UIKit.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>

#define EXPORT __attribute__((visibility("default")))

// None of the protections of iOS 26 is on.
extern uint64_t encoreSecurityConfig(void) __asm__("_os_security_config_get");
EXPORT uint64_t encoreSecurityConfig(void) { return 0; }

extern NSString *const encoreScreenTime __asm__("_WKWebsiteDataTypeScreenTime");
EXPORT NSString *const encoreScreenTime = @"WKWebsiteDataTypeScreenTime";

// CALayer.preferredDynamicRange. An older layer does not know the property, but the app reads the name first.
extern NSString *const encoreRangeAutomatic __asm__("_CADynamicRangeAutomatic"), *const encoreRangeStandard __asm__("_CADynamicRangeStandard"),
                *const encoreRangeConstrained __asm__("_CADynamicRangeConstrainedHigh"), *const encoreRangeHigh __asm__("_CADynamicRangeHigh");
EXPORT NSString *const encoreRangeAutomatic = @"automatic", *const encoreRangeStandard = @"standard", *const encoreRangeConstrained = @"constrainedHigh", *const encoreRangeHigh = @"high";

// Task.immediate starts the task on this very thread. A job that runs clears the thread's current task, which has to be there again afterwards.
// Its place is one the system keeps for Swift; if it is not what is expected there, the task starts like any other.
typedef struct { void *identity; uintptr_t implementation; } ExecutorRef;
extern void *swift_retain(void *);
extern void *swift_task_getCurrent(void) __attribute__((swiftcall));
extern void swift_job_run(void *job, ExecutorRef executor) __attribute__((swiftcall));
extern void swift_task_enqueue(void *job, ExecutorRef executor) __attribute__((swiftcall));
enum { CURRENT_TASK = 103 };
static void **threadValues(void) {
    uintptr_t base;
    __asm__("mrs %0, TPIDRRO_EL0" : "=r"(base));
    return (void **)(base & ~(uintptr_t)7);
}
EXPORT __attribute__((swiftcall)) void encoreTaskImmediate(void *task, ExecutorRef executor) __asm__("_swift_task_immediate");
EXPORT __attribute__((swiftcall)) void encoreTaskImmediate(void *task, ExecutorRef executor) {
    void **current = &threadValues()[CURRENT_TASK], *before = swift_task_getCurrent();
    swift_retain(task);
    if (*current != before) { swift_task_enqueue(task, executor); return; }
    *current = NULL;
    swift_job_run(task, executor);
    threadValues()[CURRENT_TASK] = before;
}
