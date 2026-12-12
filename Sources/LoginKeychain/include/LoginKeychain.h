#pragma once
#include <Security/Security.h>

OSStatus CopyLoginItemWithoutUI(CFDictionaryRef _Nonnull query,
                                CFTypeRef _Nullable * _Nonnull CF_RETURNS_RETAINED result);
OSStatus SaveLoginItemWithoutUI(CFDictionaryRef _Nonnull item, CFDictionaryRef _Nonnull query,
                                CFDictionaryRef _Nullable changes);
OSStatus GeminiVaultItem(CFStringRef _Nonnull service, CFStringRef _Nonnull host, CFDataRef _Nullable value,
                         Boolean replace, CFTypeRef _Nullable * _Nullable CF_RETURNS_RETAINED result);
