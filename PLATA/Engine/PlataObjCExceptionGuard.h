#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Domain used when an Objective-C `NSException` is caught and bridged to `NSError`.
FOUNDATION_EXPORT NSErrorDomain const PlataObjCExceptionErrorDomain;

/// Executes an Objective-C block inside `@try / @catch`, converting any uncaught
/// `NSException` (e.g. `NSInvalidArgumentException`, `NSRangeException`,
/// `NSGenericException` from `AVCaptureDevice` hardware setters) into a Swift-catchable
/// `NSError` instead of terminating the process with `SIGABRT`.
@interface PlataObjCExceptionGuard : NSObject

+ (BOOL)perform:(NS_NOESCAPE void (^)(void))block error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
