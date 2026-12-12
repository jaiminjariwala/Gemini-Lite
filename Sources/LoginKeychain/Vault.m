#import <Foundation/Foundation.h>
#import <os/log.h>
#import <CommonCrypto/CommonDigest.h>
#import "LoginKeychain.h"

static NSString *const vaultID = @"dev.geminilite.Keychain";
@protocol GeminiVault
- (void)item:(NSString *)service account:(NSString *)account save:(NSData *)value
     replace:(BOOL)replace reply:(void (^)(int, NSData *))reply;
@end

// A bundle ID alone is not an identity. Require both peers to be signed by
// the same certificate, including when using a local development identity.
static NSString *peerRequirement(NSString *identifier) {
    SecCodeRef code = NULL;
    CFDictionaryRef info = NULL;
    if (SecCodeCopySelf(kSecCSDefaultFlags, &code)) return nil;
    OSStatus status = SecCodeCopySigningInformation(code, kSecCSSigningInformation, &info);
    CFRelease(code);
    if (status) return nil;
    NSDictionary *details = CFBridgingRelease(info);
    id leaf = [details[(__bridge NSString *)kSecCodeInfoCertificates] firstObject];
    if (!leaf) return nil;
    NSData *der = CFBridgingRelease(SecCertificateCopyData((__bridge SecCertificateRef)leaf));
    unsigned char digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(der.bytes, (CC_LONG)der.length, digest);
    NSMutableString *hash = [NSMutableString string];
    for (int i=0; i<CC_SHA1_DIGEST_LENGTH; i++) [hash appendFormat:@"%02x",digest[i]];
    return [NSString stringWithFormat:@"identifier \"%@\" and certificate leaf = H\"%@\"",identifier,hash];
}

#ifdef VAULT_SERVICE
@interface Vault : NSObject <NSXPCListenerDelegate, GeminiVault>
@end
@implementation Vault
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
    NSString *requirement = peerRequirement(@"dev.codexlite.native");
    if (!requirement) return NO;
    [connection setCodeSigningRequirement:requirement];
    connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(GeminiVault)];
    connection.exportedObject = self;
    [connection resume];
    return YES;
}
- (void)item:(NSString *)service account:(NSString *)account save:(NSData *)value
     replace:(BOOL)replace reply:(void (^)(int, NSData *))reply {
    BOOL profile = [service isEqualToString:@"dev.geminilite.account.vault"];
    if ((!profile && ![service isEqualToString:@"dev.geminilite.cloud.vault"]) || !account.length) {
        reply(errSecParam,nil); return;
    }
    NSDictionary *query = @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService:service, (__bridge id)kSecAttrAccount:account};
    NSMutableDictionary *item = query.mutableCopy;
    OSStatus status;
    CFTypeRef result = NULL;
    @synchronized(self) {
        if (value) {
            item[(__bridge id)kSecValueData] = value;
            item[(__bridge id)kSecAttrLabel] = profile ? @"Gemini Lite account" : @"Gemini Lite API key";
            item[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly;
            NSDictionary *changes = @{(__bridge id)kSecValueData:value};
            status = SaveLoginItemWithoutUI((__bridge CFDictionaryRef)item,(__bridge CFDictionaryRef)query,
                                            replace ? (__bridge CFDictionaryRef)changes : NULL);
        } else {
            item[(__bridge id)kSecReturnData] = @YES;
            status = CopyLoginItemWithoutUI((__bridge CFDictionaryRef)item,&result);
            os_log(OS_LOG_DEFAULT, "Gemini restore account=%{public}d result=%{public}d", profile, (int)status);
        }
    }
    reply(status,CFBridgingRelease(result));
}
@end
int main(void) {
    @autoreleasepool {
        Vault * __attribute__((objc_precise_lifetime)) delegate = [Vault new];
        NSXPCListener *listener = NSXPCListener.serviceListener;
        listener.delegate = delegate;
        [listener resume];
        (void)delegate;
    }
    return 0;
}
#else
OSStatus GeminiVaultItem(CFStringRef service, CFStringRef host, CFDataRef value, Boolean replace,
                         CFTypeRef *result) {
    NSString *requirement = peerRequirement(vaultID);
    if (!requirement) return errSecNotAvailable;
    NSXPCConnection *connection = [[NSXPCConnection alloc] initWithServiceName:vaultID];
    [connection setCodeSigningRequirement:requirement];
    connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(GeminiVault)];
    [connection resume];
    __block OSStatus status = errSecNotAvailable;
    __block NSData *saved = nil;
    id<GeminiVault> proxy = [connection synchronousRemoteObjectProxyWithErrorHandler:^(NSError *error) {
        NSLog(@"Gemini Lite Keychain connection failed: %ld",(long)error.code);
    }];
    [proxy item:(__bridge NSString *)service account:(__bridge NSString *)host save:(__bridge NSData *)value
        replace:replace reply:^(int code, NSData *data) {
            status=code; saved=data;
        }];
    [connection invalidate];
    if (result && saved) *result = CFBridgingRetain(saved);
    return status;
}
#endif
