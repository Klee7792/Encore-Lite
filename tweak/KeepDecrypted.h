// One global switch: whether the decrypted App Store files are kept as an IPA while an app is patched. It is on by default:
// while this file is there, encore-patch does not pack or keep them. The control app writes it; encore-patch reads it before
// it keeps anything in Documents/Encore-Lite/Decrypted. It lives in /private/var/tmp so every process can read it.
#pragma once
#include <stdlib.h>
#include <unistd.h>

#define EL_KEEP_DECRYPTED_OFF_FILE "/private/var/tmp/encore-keep-decrypted.off"

static inline int ELKeepDecryptedOn(void) { return access(EL_KEEP_DECRYPTED_OFF_FILE, F_OK) != 0; }
