#pragma once
#include <stdbool.h>
#include <string.h>

static inline bool matchesChatGPT1571(const char *bundleID, const char *build) {
    return bundleID && build && !strcmp(bundleID, "com.openai.chat") && !strcmp(build, "19H117");
}

#ifdef __OBJC__
#import <Foundation/Foundation.h>
#include <sys/sysctl.h>

static inline bool isChatGPT1571(void) {
    char build[32] = {0};
    size_t size = sizeof(build);
    return sysctlbyname("kern.osversion", build, &size, NULL, 0) == 0 &&
        matchesChatGPT1571(NSBundle.mainBundle.bundleIdentifier.UTF8String, build);
}
#endif
