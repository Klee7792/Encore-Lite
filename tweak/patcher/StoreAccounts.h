#pragma once
// Who is signed in to the App Store on this phone: for hermes, which fetches what belongs to an app of iOS 26 and 27. Included by main.mm.
#include <dlfcn.h>
#include <objc/message.h>
static id encoreFindKey(id obj, NSString *key) {
    if ([obj isKindOfClass:NSDictionary.class]) {
        if (id v = ((NSDictionary *)obj)[key]) return v;
        for (id k in (NSDictionary *)obj) if (id r = encoreFindKey(((NSDictionary *)obj)[k], key)) return r;
    } else if ([obj isKindOfClass:NSArray.class]) {
        for (id e in (NSArray *)obj) if (id r = encoreFindKey(e, key)) return r;
    }
    return nil;
}

// The App Store accounts of this phone. A saved token names its account, and the accounts database knows the number of that. There can be several:
// one that signed out, or another for Media & Purchases. The number was taken from the record of the Apple Music subscription before, which can be
// another account: "downloaded with another Apple ID" for one's own app (issues 197 and 252).
static id answer(id object, NSString *name) { const SEL sel = NSSelectorFromString(name); return [object respondsToSelector:sel] ? ((id (*)(id, SEL))objc_msgSend)(object, sel) : nil; }
static NSArray *accountsOfTheSystem(void) {
    if (!dlopen("/System/Library/Frameworks/Accounts.framework/Accounts", RTLD_LAZY)) return @[];
    @try {
        id store = [NSClassFromString(@"ACAccountStore") new];
        id (*with)(id, SEL, id) = (id (*)(id, SEL, id))objc_msgSend;
        id type = store ? with(store, NSSelectorFromString(@"accountTypeWithAccountTypeIdentifier:"), @"com.apple.account.iTunesStore") : nil;
        NSArray *all = type ? with(store, NSSelectorFromString(@"accountsWithAccountType:"), type) : nil;
        // An account does not answer once its store is gone.
        static id keep; keep = store; (void)keep;
        return [all isKindOfClass:NSArray.class] ? all : @[];
    } @catch (NSException *e) { return @[]; }
}
static OSStatus tokenStatus; static NSUInteger tokenCount;
static NSString *tokenNote(void) { return [NSString stringWithFormat:@"%lu saved (%d)", (unsigned long)tokenCount, (int)tokenStatus]; }
struct StoreAccount { NSString *identifier, *token, *number, *storefront; bool active; };
static std::vector<StoreAccount> storeAccounts(void) {
    NSMutableDictionary<NSString *, NSString *> *tokens = [NSMutableDictionary dictionary];
    NSDictionary *query = @{(id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"com.apple.itunesstored.token",
                            (id)kSecReturnData: @YES, (id)kSecReturnAttributes: @YES, (id)kSecMatchLimit: (id)kSecMatchLimitAll};
    CFTypeRef result = NULL;
    if ((tokenStatus = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result)) == errSecSuccess && result) {
        id found = (__bridge_transfer id)result;
        if ([found isKindOfClass:NSArray.class]) for (NSDictionary *item in found) {
            NSString *account = text(item[(id)kSecAttrAccount]); NSData *data = item[(id)kSecValueData];
            NSString *token = [data isKindOfClass:NSData.class] && data.length ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            if (account.length && token.length) tokens[account] = token;
        }
    }
    tokenCount = tokens.count;
    std::vector<StoreAccount> out;
    auto place = [&](NSString *identifier, bool active) -> StoreAccount & {
        auto it = std::find_if(out.begin(), out.end(), [&](const StoreAccount &one) { return [one.identifier isEqual:identifier]; });
        if (it == out.end()) it = out.insert(out.end(), {identifier, tokens[identifier], nil, nil, active});
        return *it;
    };
#ifndef ENCORE_TEST_NO_DATABASE
    sqlite3 *db = NULL; sqlite3_stmt *row = NULL;
    const char *ask = "SELECT a.ZIDENTIFIER, a.ZACTIVE, p.ZKEY, p.ZVALUE FROM ZACCOUNT a JOIN ZACCOUNTTYPE t ON a.ZACCOUNTTYPE = t.Z_PK JOIN ZACCOUNTPROPERTY p ON p.ZOWNER = a.Z_PK "
                      "WHERE t.ZIDENTIFIER = 'com.apple.account.iTunesStore' AND p.ZKEY IN ('dsid', 'storefrontID')";
    if (sqlite3_open_v2("/var/mobile/Library/Accounts/Accounts3.sqlite", &db, SQLITE_OPEN_READONLY, NULL) == SQLITE_OK) {
        sqlite3_busy_timeout(db, 2000);
        if (sqlite3_prepare_v2(db, ask, -1, &row, NULL) == SQLITE_OK) while (sqlite3_step(row) == SQLITE_ROW) {
            const char *identifier = (const char *)sqlite3_column_text(row, 0), *key = (const char *)sqlite3_column_text(row, 2); const void *bytes = sqlite3_column_blob(row, 3);
            if (!identifier || !key || !bytes || !tokens[@(identifier)]) continue;
            id value = [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:NSNumber.class, NSString.class, nil]
                                                           fromData:[NSData dataWithBytes:bytes length:(NSUInteger)sqlite3_column_bytes(row, 3)] error:NULL];
            StoreAccount &one = place(@(identifier), sqlite3_column_int(row, 1) != 0);
            if (!strcmp(key, "dsid")) one.number = [value description]; else one.storefront = [value description];
        }
        sqlite3_finalize(row);
    }
    sqlite3_close(db);
#endif
    // What the database did not say, iOS's own service for accounts may.
    const auto complete = [](const StoreAccount &one) { return one.number.length && one.storefront.length; };
    if (tokens.count && !(out.size() && std::all_of(out.begin(), out.end(), complete))) for (id account in accountsOfTheSystem()) {
        NSString *identifier = text(answer(account, @"identifier"));
        if (!identifier.length || !tokens[identifier]) continue;
        StoreAccount &one = place(identifier, [[account valueForKey:@"active"] boolValue]);
        id (*property)(id, SEL, NSString *) = (id (*)(id, SEL, NSString *))objc_msgSend;
        const SEL name = NSSelectorFromString(@"accountPropertyForKey:");
        if (!one.number.length) one.number = [property(account, name, @"dsid") description];
        if (!one.storefront.length) one.storefront = [property(account, name, @"storefrontID") description];
    }
    // Without an answer from the database: what the store's settings say, with the only token there is.
    if (!std::any_of(out.begin(), out.end(), [](const StoreAccount &one) { return one.number.length > 0; }) && tokens.count) {
        id number = encoreFindKey([NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.apple.itunesstored.plist"], @"aid");
        if (number) out = {{tokens.allKeys.firstObject, tokens.allValues.firstObject, [number description], nil, true}};
    }
    return out;
}
static NSString *activeStorefront(void) {
#ifndef ENCORE_TEST_NO_DATABASE
    NSDictionary *p = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.apple.itunesstored.plist"];
    if (NSString *saved = text(p[@"AccountsNotificationPlugin.ActiveStorefrontIdentifier"] ?: encoreFindKey(p, @"ActiveStorefrontIdentifier")); saved.length) return saved;
#endif
    if (!dlopen("/System/Library/PrivateFrameworks/StoreServices.framework/StoreServices", RTLD_LAZY)) return nil;
    @try { return text(answer(answer(NSClassFromString(@"SSDevice"), @"currentDevice"), @"storeFrontIdentifier")); } @catch (NSException *e) { return nil; }
}
