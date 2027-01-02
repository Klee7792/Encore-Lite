#pragma once
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
// Finds private symbols of a shared-cache image in the cache's own .symbols file, so no offset is
// tied to an iOS build. Fills `found` with callable (signed) pointers and returns how many matched.
size_t encoreFindSymbols(const void *header, const char *const *names, void **found, size_t count);
#ifdef __cplusplus
}
#endif
