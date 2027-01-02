// The Objective-C classes that the mangled name of a type mentions: "So", an identifier, "C" (`[NSString]` is "SaySo8NSStringCG").
//
// An identifier is a length and that many letters, or it starts with 0 and takes words from identifiers before it: after "So6UIViewC" a
// UIViewController may be "So0A10ControllerC". So all identifiers are read, as Demangler::demangleIdentifier does, and the operators between
// them only as far as that is needed to find the next one. Nothing here ends an app: what is not understood is passed over.
#ifndef ENCORE_NAMED_CLASSES_H
#define ENCORE_NAMED_CLASSES_H
#include <stddef.h>

struct encoreWords { const char *at[26]; size_t length[26]; int count; };

static inline int encoreDigit(char c) { return c >= '0' && c <= '9'; }
static inline int encoreLower(char c) { return c >= 'a' && c <= 'z'; }
static inline int encoreUpper(char c) { return c >= 'A' && c <= 'Z'; }

static size_t encoreNatural(const char *name, size_t length, size_t *i) {
    size_t value = 0;
    while (*i < length && encoreDigit(name[*i]) && value < 100000) value = value * 10 + (size_t)(name[(*i)++] - '0');
    return value;
}

// The words of an identifier: each begins with a letter that is large, or that comes first.
static void encoreAddWords(const char *text, size_t length, struct encoreWords *words) {
    size_t start = length;                  // none
    for (size_t i = 0; i <= length; i++) {
        const char c = i < length ? text[i] : 0;
        if (start < length && (!c || c == '_' || (encoreUpper(c) && !encoreUpper(text[i - 1])))) {
            if (i - start >= 2 && words->count < 26) { words->at[words->count] = text + start; words->length[words->count++] = i - start; }
            start = length;
        }
        if (start == length && c && c != '_' && !encoreDigit(c)) start = i;
    }
}

// Past the identifier at name[*i], with its text in `out` ("" if it does not fit or is not plain). 0 if there is none.
static int encoreIdentifier(const char *name, size_t length, size_t *i, struct encoreWords *words, char *out, size_t room) {
    size_t at = *i, used = 0;
    int shortened = 0, puny = 0, fits = 1;
    if (at >= length || !encoreDigit(name[at])) return 0;
    if (name[at] == '0') { at++; if (at < length && name[at] == '0') { at++; puny = 1; } else shortened = 1; }
    do {
        while (shortened && at < length && (encoreLower(name[at]) || encoreUpper(name[at]))) {
            const int last = encoreUpper(name[at]), word = name[at] - (last ? 'A' : 'a');
            at++;
            if (word >= words->count) return 0;
            for (size_t k = 0; k < words->length[word]; k++) { if (used + 1 < room) out[used++] = words->at[word][k]; else fits = 0; }
            if (last) shortened = 0;
        }
        if (at < length && name[at] == '0') { at++; break; }
        const size_t count = encoreNatural(name, length, &at);
        if (puny && at < length && name[at] == '_') at++;
        if (!count || count > length - at) return 0;
        for (size_t k = 0; k < count; k++) { if (used + 1 < room) out[used++] = name[at + k]; else fits = 0; }
        if (!puny) encoreAddWords(name + at, count, words);
        at += count;
    } while (shortened);
    out[fits && !puny ? used : 0] = 0;
    *i = at;
    return 1;
}

// A number that ends with "_", as behind the letters for parameters of generic types: "_", "0_", "12_".
static void encorePastIndex(const char *name, size_t length, size_t *i) {
    size_t at = *i;
    while (at < length && encoreDigit(name[at])) at++;
    if (at < length && name[at] == '_') *i = at + 1;
}

// Cheap, for the many names without one.
static int encoreNamesObjC(const char *name, size_t length) {
    for (size_t i = 0; i + 2 < length; i++) if (name[i] == 'S' && name[i + 1] == 'o' && encoreDigit(name[i + 2])) return 1;
    return 0;
}

static void encoreNamedClasses(const char *name, size_t length, void (*found)(const char *className, void *context), void *context) {
    struct encoreWords words;
    char text[256];
    words.count = 0;
    for (size_t i = 0; i < length;) {
        const unsigned char c = (unsigned char)name[i];
        if (c <= 0x1f) { i += c < 0x18 ? 5 : 9; continue; }             // a reference to something in memory
        if (encoreDigit(name[i])) { if (!encoreIdentifier(name, length, &i, &words, text, sizeof text)) i++; continue; }
        i++;
        if (c == 'S') {
            if (i < length && name[i] == 'o') {                         // what comes from C and Objective-C
                i++;
                if (encoreIdentifier(name, length, &i, &words, text, sizeof text) && i < length && name[i] == 'C') { i++; if (text[0]) found(text, context); }
                continue;
            }
            encoreNatural(name, length, &i);                            // a type of the standard library, perhaps more than once
            if (i < length && name[i] == 'c') i++;
            if (i < length) i++;
        } else if (c == 'A') {                                          // what was there before; the last of several has a capital
            while (i < length) {
                const char one = name[i++];
                if (encoreUpper(one) || one == '_') break;
                if (!encoreLower(one) && !encoreDigit(one)) { i--; break; }
            }
        } else if (c == 'q' || (c == 'Q' && i < length && (name[i] == 'y' || name[i] == 'Y'))) {       // a parameter
            if (c == 'Q') i++;
            if (i < length && name[i] == 'd') { i++; encorePastIndex(name, length, &i); }
            encorePastIndex(name, length, &i);
        } else if (c == '$') {                                          // a number
            if (i < length && name[i] == 'n') i++;
            encorePastIndex(name, length, &i);
        }
    }
}
#endif
