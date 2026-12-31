// Puts CodingKeys15.swift's functions in the place of Dictionary's, where the system does not know CodingKeyRepresentable.
#include "../../common/ElleKit.h"

__attribute__((visibility("hidden"))) void *encoreOriginalDictionary[2];
extern const char encoreDictionaryEncode[], encoreDictionaryDecode[];
__asm__(".text\n.p2align 2\n.globl _encoreOriginalDictionaryEncode, _encoreOriginalDictionaryDecode\n"
        ".private_extern _encoreOriginalDictionaryEncode\n.private_extern _encoreOriginalDictionaryDecode\n"
        "_encoreOriginalDictionaryEncode:\nadrp x16, _encoreOriginalDictionary@PAGE\nldr x16, [x16, _encoreOriginalDictionary@PAGEOFF]\nbr x16\n"
        "_encoreOriginalDictionaryDecode:\nadrp x16, _encoreOriginalDictionary@PAGE+8\nldr x16, [x16, _encoreOriginalDictionary@PAGEOFF+8]\nbr x16\n");

__attribute__((constructor)) static void install(void) {
    void *core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY | RTLD_NOLOAD);
#ifndef ENCORE_TEST_CODING_KEYS             // the test runs on a newer system, with a protocol of its own
    if (!core || dlsym(core, "$ss22CodingKeyRepresentableMp")) return;
#endif
    void *encode = dlsym(core, "$sSDsSERzSER_rlE6encode2toys7Encoder_p_tKF"), *decode = dlsym(core, "$sSDsSeRzSeR_rlE4fromSDyxq_Gs7Decoder_p_tKcfC");
    EncoreHookFunction hook = encoreHookFunction();
    if (!hook || !encode || !decode) return;
    hook(encode, (void *)encoreDictionaryEncode, &encoreOriginalDictionary[0]);
    hook(decode, (void *)encoreDictionaryDecode, &encoreOriginalDictionary[1]);
}
