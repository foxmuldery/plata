#import "PlataObjCExceptionGuard.h"

NSErrorDomain const PlataObjCExceptionErrorDomain = @"com.plata.darkroom.objcException";

@implementation PlataObjCExceptionGuard

+ (BOOL)perform:(NS_NOESCAPE void (^)(void))block error:(NSError * _Nullable * _Nullable)error {
    @try {
        block();
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            NSString *name = exception.name ?: @"NSException";
            NSString *reason = exception.reason ?: @"Unknown Objective-C exception";
            NSString *description = [NSString stringWithFormat:@"%@: %@", name, reason];
            NSMutableDictionary<NSErrorUserInfoKey, id> *userInfo = [NSMutableDictionary dictionary];
            userInfo[NSLocalizedDescriptionKey] = description;
            userInfo[@"NSExceptionName"] = name;
            userInfo[@"NSExceptionReason"] = reason;
            *error = [NSError errorWithDomain:PlataObjCExceptionErrorDomain code:1 userInfo:userInfo];
        }
        return NO;
    }
}

@end
