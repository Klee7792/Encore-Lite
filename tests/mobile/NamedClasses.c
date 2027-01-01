// Which Objective-C classes the name of a type mentions (shims/mobile/NamedClasses.h). The expected ones are what `swift demangle` says.
//   clang -I shims/common tests/mobile/NamedClasses.c -o /tmp/named && /tmp/named
#include "../../shims/mobile/NamedClasses.h"
#include <stdio.h>
#include <string.h>

static void add(const char *name, void *list) { strcat(strcat(list, name), " "); }

int main(void) {
    static const struct { const char *name; size_t length; const char *classes; } tests[] = {
#define NAME(text) text, sizeof text - 1
        {NAME("SaySo8NSStringCG"), "NSString "},                                    // [NSString]
        {NAME("So42MXCrashDiagnosticObjectiveCExceptionReasonCSg"), "MXCrashDiagnosticObjectiveCExceptionReason "},
        {NAME("SaySo16MXSignpostRecordCGSg"), "MXSignpostRecord "}, {NAME("SaySo21MXAppLaunchDiagnosticCGSg"), "MXAppLaunchDiagnostic "},
        {NAME("So6UIViewC_So0A10ControllerCt"), "UIView UIViewController "},        // words from before: "UIView" has one, which is not "View"
        {NAME("SDySo7NSCacheCySo8NSStringCSo7UIImageCGSo6UIFontCG"), "NSCache NSString UIImage UIFont "},
        {NAME("yyYaYbcSg"), ""}, {NAME("So6CGRectV"), ""}, {NAME("So10CFErrorRefa"), ""}, {NAME("So8NSObject_p"), ""},       // a structure, an alias, a protocol
        {NAME("5So3ab8So3UIAbcV"), ""},                                             // letters of other names
        {NAME("xq_q0_q12_qd__qd_1_So6UIViewC"), "UIView "},                         // parameters of generic types
        {NAME("S2S_So6UIViewCt"), "UIView "}, {NAME("A2B_AC_So6UIViewCt"), "UIView "},
        {NAME("Say\1So3C_\2So1C_So6UIViewC"), "UIView "},                           // references, whose bytes may look like anything
        {NAME("So"), ""}, {NAME("So9"), ""}, {NAME("So9UI"), ""}, {NAME("So0"), ""}, {NAME("So0Z3abcC"), ""}, {NAME("\1So"), ""},
    };
    int bad = 0;
    for (size_t i = 0; i < sizeof tests / sizeof *tests; i++) {
        char classes[400] = "";
        if (encoreNamesObjC(tests[i].name, tests[i].length)) encoreNamedClasses(tests[i].name, tests[i].length, add, classes);
        if (strcmp(classes, tests[i].classes)) { printf("%s: %s, not %s\n", tests[i].name, classes, tests[i].classes); bad++; }
    }
    printf(bad ? "FAILED\n" : "Classes in names passed\n");
    return bad != 0;
}
