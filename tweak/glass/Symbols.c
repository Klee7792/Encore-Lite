#include "Symbols.h"
#include <fcntl.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <ptrauth.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

extern const void *_dyld_get_shared_cache_range(size_t *length);

typedef struct {
    uint32_t nlistOffset, nlistCount, stringsOffset, stringsSize, entriesOffset, entriesCount;
} LocalSymbols;
typedef struct {
    uint64_t dylibOffset;
    uint32_t start, count;
} Entry;

static const char *const folders[] = {
    "/System/Library/Caches/com.apple.dyld/",
    "/System/Cryptexes/OS/System/Library/Caches/com.apple.dyld/",
    "/private/preboot/Cryptexes/OS/System/Library/Caches/com.apple.dyld/",
};

static const uint8_t *openSymbols(size_t *size) {
    for (size_t i = 0; i < sizeof(folders) / sizeof(*folders); i++)
        for (int arch = 0; arch < 2; arch++) {
            char path[256];
            snprintf(path, sizeof(path), "%sdyld_shared_cache_%s.symbols", folders[i], arch ? "arm64" : "arm64e");
            int file = open(path, O_RDONLY | O_CLOEXEC);
            if (file < 0)
                continue;
            struct stat info;
            void *map = fstat(file, &info) == 0 && info.st_size > 0x60
                            ? mmap(NULL, (size_t)info.st_size, PROT_READ, MAP_PRIVATE, file, 0)
                            : MAP_FAILED;
            close(file);
            if (map == MAP_FAILED)
                continue;
            *size = (size_t)info.st_size;
            return map;
        }
    return NULL;
}

size_t encoreFindSymbols(const void *image, const char *const *names, void **found, size_t count) {
    size_t cacheSize = 0, size = 0, matched = 0;
    const uint8_t *cache = _dyld_get_shared_cache_range(&cacheSize);
    const struct mach_header_64 *header = image;
    if (!cache || (const uint8_t *)image < cache || (const uint8_t *)image >= cache + cacheSize)
        return 0;

    uint64_t linked = 0;
    const uint8_t *cursor = (const uint8_t *)(header + 1);
    for (uint32_t i = 0; i < header->ncmds; i++) {
        const struct load_command *command = (const void *)cursor;
        const struct segment_command_64 *segment = (const void *)cursor;
        if (command->cmd == LC_SEGMENT_64 && !strcmp(segment->segname, "__TEXT"))
            linked = segment->vmaddr;
        cursor += command->cmdsize;
    }
    const uint8_t *file = openSymbols(&size);
    if (!file || !linked)
        return 0;
    uint64_t slide = (uint64_t)(uintptr_t)image - linked, base, bytes;
    memcpy(&base, file + 0x48, 8);
    memcpy(&bytes, file + 0x50, 8);
    if (base < size && bytes <= size - base && bytes > sizeof(LocalSymbols)) {
        const LocalSymbols *info = (const void *)(file + base);
        const Entry *entries = (const void *)(file + base + info->entriesOffset);
        uint64_t offset = (uint64_t)((const uint8_t *)image - cache);
        const char *strings = (const char *)file + base + info->stringsOffset;
        const struct nlist_64 *symbols = (const void *)(file + base + info->nlistOffset);
        for (uint32_t i = 0; i < info->entriesCount; i++) {
            if (entries[i].dylibOffset != offset)
                continue;
            for (uint32_t j = 0; j < entries[i].count && matched < count; j++) {
                const struct nlist_64 *symbol = symbols + entries[i].start + j;
                if (symbol->n_un.n_strx >= info->stringsSize || !symbol->n_value)
                    continue;
                const char *name = strings + symbol->n_un.n_strx;
                for (size_t k = 0; k < count; k++)
                    if (!found[k] && !strcmp(name, names[k])) {
                        void *address = (void *)(uintptr_t)(symbol->n_value + slide);
                        found[k] = ptrauth_sign_unauthenticated(address, ptrauth_key_function_pointer, 0);
                        matched++;
                    }
            }
            break;
        }
    }
    munmap((void *)file, size);
    return matched;
}
