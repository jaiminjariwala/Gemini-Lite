#include "LoginKeychain.h"

// The file-based login keychain uses process-wide UI control. The Swift
// caller serializes all credential operations, including interactive ones.
// Keep the compatibility calls here until the app has a provisioned
// data-protection keychain and existing login items have been migrated.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
OSStatus CopyLoginItemWithoutUI(CFDictionaryRef query, CFTypeRef *result) {
    Boolean previous = false;
    OSStatus status = SecKeychainGetUserInteractionAllowed(&previous);
    if (status != errSecSuccess) return status;

    status = SecKeychainSetUserInteractionAllowed(false);
    if (status != errSecSuccess) return status;

    status = SecItemCopyMatching(query, result);
    SecKeychainSetUserInteractionAllowed(previous);
    return status;
}
OSStatus SaveLoginItemWithoutUI(CFDictionaryRef item, CFDictionaryRef query, CFDictionaryRef changes) {
    Boolean previous = false;
    OSStatus status = SecKeychainGetUserInteractionAllowed(&previous);
    if (status != errSecSuccess) return status;
    status = SecKeychainSetUserInteractionAllowed(false);
    if (status != errSecSuccess) return status;

    status = SecItemAdd(item, NULL);
    if (status == errSecDuplicateItem && changes != NULL) {
        status = SecItemUpdate(query, changes);
    }
    SecKeychainSetUserInteractionAllowed(previous);
    return status;
}
#pragma clang diagnostic pop
