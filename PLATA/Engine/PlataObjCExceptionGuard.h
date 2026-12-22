#import <AVFoundation/AVFoundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Domain used when an Objective-C `NSException` is caught and bridged to `NSError`.
FOUNDATION_EXPORT NSErrorDomain const PlataObjCExceptionErrorDomain;

/// Pure Objective-C exception shield for AVFoundation hardware calls.
///
/// Every AVFoundation method that can raise an Objective-C `NSException`
/// (`NSInvalidArgumentException`, `NSRangeException`, `NSGenericException`) is invoked
/// directly inside Objective-C `@try / @catch / @finally` so exceptions NEVER unwind
/// across Swift stack frames or bypass Swift `defer` cleanup.
@interface PlataObjCExceptionGuard : NSObject

/// Generic `@try / @catch` wrapper (used by unit tests and pure ObjC blocks).
+ (BOOL)perform:(NS_NOESCAPE void (^)(void))block
          error:(NSError * _Nullable * _Nullable)error;

/// Pure Objective-C `@try / @catch / @finally` transaction wrapper guaranteeing `commit`
/// executes exactly once whenever `begin` succeeds, even if `body` raises an `NSException`.
+ (BOOL)performTransactionWithBegin:(NS_NOESCAPE void (^)(void))begin
                               body:(NS_NOESCAPE void (^)(void))body
                             commit:(NS_NOESCAPE void (^)(void))commit
                              error:(NSError * _Nullable * _Nullable)error;

/// Safely locks `device` for configuration, catching both `NSError` and any `NSException`.
+ (BOOL)lockDeviceForConfiguration:(AVCaptureDevice *)device
                             error:(NSError * _Nullable * _Nullable)error;

/// Safely unlocks `device` for configuration inside `@try / @catch`.
+ (void)unlockDeviceForConfiguration:(AVCaptureDevice *)device;

+ (BOOL)setVideoZoomFactor:(CGFloat)zoomFactor
                  onDevice:(AVCaptureDevice *)device
                     error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)setExposureMode:(AVCaptureExposureMode)mode
               onDevice:(AVCaptureDevice *)device
                  error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)setExposureTargetBias:(float)bias
                     onDevice:(AVCaptureDevice *)device
                        error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)setCustomExposureDuration:(CMTime)duration
                              iso:(float)iso
                         onDevice:(AVCaptureDevice *)device
                            error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)querySupportsCustomExposureOnFormat:(AVCaptureDeviceFormat *)format
                               lensAperture:(float)lensAperture
                                   duration:(CMTime)duration
                                        iso:(float)iso
                               outSupported:(BOOL *)outSupported
                                      error:(NSError * _Nullable * _Nullable)error
    API_AVAILABLE(ios(27.0));

+ (BOOL)setCustomExposureLensAperture:(float)lensAperture
                             duration:(CMTime)duration
                                  iso:(float)iso
                             onDevice:(AVCaptureDevice *)device
                                error:(NSError * _Nullable * _Nullable)error
    API_AVAILABLE(ios(27.0));

+ (BOOL)setFocusModeLockedWithLensPosition:(float)lensPosition
                                  onDevice:(AVCaptureDevice *)device
                                     error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)setFocusMode:(AVCaptureFocusMode)mode
            onDevice:(AVCaptureDevice *)device
               error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)setFocusPointOfInterest:(CGPoint)point
                       onDevice:(AVCaptureDevice *)device
                          error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)setExposurePointOfInterest:(CGPoint)point
                          onDevice:(AVCaptureDevice *)device
                             error:(NSError * _Nullable * _Nullable)error;

+ (BOOL)setSubjectAreaChangeMonitoringEnabled:(BOOL)enabled
                                     onDevice:(AVCaptureDevice *)device
                                        error:(NSError * _Nullable * _Nullable)error;

/// Safely constructs raw `AVCapturePhotoSettings` inside Objective-C `@try / @catch`.
+ (nullable AVCapturePhotoSettings *)createRawPhotoSettingsWithPixelFormat:(OSType)pixelFormat
                                                                     error:(NSError * _Nullable * _Nullable)error;

/// Safely dispatches `-[AVCapturePhotoOutput capturePhotoWithSettings:delegate:]` inside `@try / @catch`.
+ (BOOL)capturePhotoWithOutput:(AVCapturePhotoOutput *)output
                      settings:(AVCapturePhotoSettings *)settings
                      delegate:(id<AVCapturePhotoCaptureDelegate>)delegate
                         error:(NSError * _Nullable * _Nullable)error;

/// Replaces hardware Camera Controls inside a pure Objective-C `@try / @catch / @finally`
/// `beginConfiguration` / `commitConfiguration` transaction (zero Swift frames crossed).
+ (BOOL)replaceControls:(NSArray<AVCaptureControl *> *)controls
              onSession:(AVCaptureSession *)session
               delegate:(nullable id<AVCaptureSessionControlsDelegate>)delegate
          delegateQueue:(nullable dispatch_queue_t)queue
                  error:(NSError * _Nullable * _Nullable)error
    API_AVAILABLE(ios(18.0));

/// Safely sets `AVCaptureConnection.videoRotationAngle` inside `@try / @catch`.
+ (BOOL)setVideoRotationAngle:(CGFloat)angle
                 onConnection:(AVCaptureConnection *)connection
                        error:(NSError * _Nullable * _Nullable)error;

/// Safely disables `automaticallyAdjustsVideoMirroring` and sets `isVideoMirrored` inside `@try / @catch`.
+ (BOOL)setVideoMirrored:(BOOL)mirrored
            onConnection:(AVCaptureConnection *)connection
                   error:(NSError * _Nullable * _Nullable)error;

/// Safely mutates `AVCapturePhotoSettings` prioritization, flash mode, and iOS 18+ shutter-sound
/// suppression inside pure Objective-C `@try / @catch`.
+ (BOOL)configurePhotoSettings:(AVCapturePhotoSettings *)settings
         qualityPrioritization:(AVCapturePhotoQualityPrioritization)prioritization
                    applyFlash:(BOOL)applyFlash
                     flashMode:(AVCaptureFlashMode)flashMode
          suppressShutterSound:(BOOL)suppressShutterSound
                         error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
