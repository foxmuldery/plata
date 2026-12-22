#import "PlataObjCExceptionGuard.h"

NSErrorDomain const PlataObjCExceptionErrorDomain = @"com.plata.darkroom.objcException";

static NSError *PlataMakeExceptionError(NSException *exception) {
    NSString *name = exception.name ?: @"NSException";
    NSString *reason = exception.reason ?: @"Unknown Objective-C exception";
    NSString *description = [NSString stringWithFormat:@"%@: %@", name, reason];
    NSMutableDictionary<NSErrorUserInfoKey, id> *userInfo = [NSMutableDictionary dictionary];
    userInfo[NSLocalizedDescriptionKey] = description;
    userInfo[@"NSExceptionName"] = name;
    userInfo[@"NSExceptionReason"] = reason;
    return [NSError errorWithDomain:PlataObjCExceptionErrorDomain code:1 userInfo:userInfo];
}

@implementation PlataObjCExceptionGuard

+ (BOOL)perform:(NS_NOESCAPE void (^)(void))block
          error:(NSError * _Nullable * _Nullable)error {
    @try {
        block();
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)performTransactionWithBegin:(NS_NOESCAPE void (^)(void))begin
                               body:(NS_NOESCAPE void (^)(void))body
                             commit:(NS_NOESCAPE void (^)(void))commit
                              error:(NSError * _Nullable * _Nullable)error {
    BOOL didBegin = NO;
    BOOL succeeded = NO;
    NSError *capturedError = nil;
    @try {
        begin();
        didBegin = YES;
        body();
        succeeded = YES;
    } @catch (NSException *exception) {
        succeeded = NO;
        capturedError = PlataMakeExceptionError(exception);
    } @finally {
        if (didBegin) {
            @try {
                commit();
            } @catch (NSException *commitException) {
                succeeded = NO;
                if (capturedError == nil) {
                    capturedError = PlataMakeExceptionError(commitException);
                }
            }
        }
    }
    if (!succeeded && error != NULL) {
        *error = capturedError;
    }
    return succeeded;
}

+ (BOOL)lockDeviceForConfiguration:(AVCaptureDevice *)device
                             error:(NSError * _Nullable * _Nullable)error {
    @try {
        return [device lockForConfiguration:error];
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (void)unlockDeviceForConfiguration:(AVCaptureDevice *)device {
    @try {
        [device unlockForConfiguration];
    } @catch (NSException * _unused) {
        // Ignore defensive unlock exceptions if device state changed concurrently.
    }
}

+ (BOOL)setVideoZoomFactor:(CGFloat)zoomFactor
                  onDevice:(AVCaptureDevice *)device
                     error:(NSError * _Nullable * _Nullable)error {
    @try {
        device.videoZoomFactor = zoomFactor;
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setExposureMode:(AVCaptureExposureMode)mode
               onDevice:(AVCaptureDevice *)device
                  error:(NSError * _Nullable * _Nullable)error {
    @try {
        device.exposureMode = mode;
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setExposureTargetBias:(float)bias
                     onDevice:(AVCaptureDevice *)device
                        error:(NSError * _Nullable * _Nullable)error {
    @try {
        [device setExposureTargetBias:bias completionHandler:nil];
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setCustomExposureDuration:(CMTime)duration
                              iso:(float)iso
                         onDevice:(AVCaptureDevice *)device
                            error:(NSError * _Nullable * _Nullable)error {
    @try {
        [device setExposureModeCustomWithDuration:duration ISO:iso completionHandler:nil];
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)querySupportsCustomExposureOnFormat:(AVCaptureDeviceFormat *)format
                               lensAperture:(float)lensAperture
                                   duration:(CMTime)duration
                                        iso:(float)iso
                               outSupported:(BOOL *)outSupported
                                      error:(NSError * _Nullable * _Nullable)error {
    if (outSupported != NULL) {
        *outSupported = NO;
    }
    @try {
        BOOL supported = [format supportsExposureModeCustomWithLensAperture:lensAperture
                                                                   duration:duration
                                                                        ISO:iso];
        if (outSupported != NULL) {
            *outSupported = supported;
        }
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setCustomExposureLensAperture:(float)lensAperture
                             duration:(CMTime)duration
                                  iso:(float)iso
                             onDevice:(AVCaptureDevice *)device
                                error:(NSError * _Nullable * _Nullable)error {
    @try {
        [device setExposureModeCustomWithLensAperture:lensAperture
                                             duration:duration
                                                  ISO:iso
                                    completionHandler:nil];
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setFocusModeLockedWithLensPosition:(float)lensPosition
                                  onDevice:(AVCaptureDevice *)device
                                     error:(NSError * _Nullable * _Nullable)error {
    @try {
        [device setFocusModeLockedWithLensPosition:lensPosition completionHandler:nil];
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setFocusMode:(AVCaptureFocusMode)mode
            onDevice:(AVCaptureDevice *)device
               error:(NSError * _Nullable * _Nullable)error {
    @try {
        device.focusMode = mode;
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setFocusPointOfInterest:(CGPoint)point
                       onDevice:(AVCaptureDevice *)device
                          error:(NSError * _Nullable * _Nullable)error {
    @try {
        device.focusPointOfInterest = point;
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setExposurePointOfInterest:(CGPoint)point
                          onDevice:(AVCaptureDevice *)device
                             error:(NSError * _Nullable * _Nullable)error {
    @try {
        device.exposurePointOfInterest = point;
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setSubjectAreaChangeMonitoringEnabled:(BOOL)enabled
                                     onDevice:(AVCaptureDevice *)device
                                        error:(NSError * _Nullable * _Nullable)error {
    @try {
        device.subjectAreaChangeMonitoringEnabled = enabled;
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (nullable AVCapturePhotoSettings *)createRawPhotoSettingsWithPixelFormat:(OSType)pixelFormat
                                                                     error:(NSError * _Nullable * _Nullable)error {
    @try {
        return [AVCapturePhotoSettings photoSettingsWithRawPixelFormatType:pixelFormat];
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return nil;
    }
}

+ (BOOL)capturePhotoWithOutput:(AVCapturePhotoOutput *)output
                      settings:(AVCapturePhotoSettings *)settings
                      delegate:(id<AVCapturePhotoCaptureDelegate>)delegate
                         error:(NSError * _Nullable * _Nullable)error {
    @try {
        [output capturePhotoWithSettings:settings delegate:delegate];
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)replaceControls:(NSArray<AVCaptureControl *> *)controls
              onSession:(AVCaptureSession *)session
               delegate:(nullable id<AVCaptureSessionControlsDelegate>)delegate
          delegateQueue:(nullable dispatch_queue_t)queue
                  error:(NSError * _Nullable * _Nullable)error {
    BOOL didBegin = NO;
    BOOL succeeded = NO;
    NSError *capturedError = nil;
    @try {
        [session beginConfiguration];
        didBegin = YES;
        for (AVCaptureControl *existing in [session.controls copy]) {
            [session removeControl:existing];
        }
        for (AVCaptureControl *control in controls) {
            if ([session canAddControl:control]) {
                [session addControl:control];
            }
        }
        [session setControlsDelegate:delegate queue:queue];
        succeeded = YES;
    } @catch (NSException *exception) {
        succeeded = NO;
        capturedError = PlataMakeExceptionError(exception);
    } @finally {
        if (didBegin) {
            @try {
                [session commitConfiguration];
            } @catch (NSException *commitException) {
                succeeded = NO;
                if (capturedError == nil) {
                    capturedError = PlataMakeExceptionError(commitException);
                }
            }
        }
    }
    if (!succeeded && error != NULL) {
        *error = capturedError;
    }
    return succeeded;
}

+ (BOOL)setVideoRotationAngle:(CGFloat)angle
                 onConnection:(AVCaptureConnection *)connection
                        error:(NSError * _Nullable * _Nullable)error {
    @try {
        if ([connection isVideoRotationAngleSupported:angle] && connection.videoRotationAngle != angle) {
            connection.videoRotationAngle = angle;
        }
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)setVideoMirrored:(BOOL)mirrored
            onConnection:(AVCaptureConnection *)connection
                   error:(NSError * _Nullable * _Nullable)error {
    @try {
        if (connection.isVideoMirroringSupported) {
            connection.automaticallyAdjustsVideoMirroring = NO;
            connection.videoMirrored = mirrored;
        }
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

+ (BOOL)configurePhotoSettings:(AVCapturePhotoSettings *)settings
         qualityPrioritization:(AVCapturePhotoQualityPrioritization)prioritization
                    applyFlash:(BOOL)applyFlash
                     flashMode:(AVCaptureFlashMode)flashMode
          suppressShutterSound:(BOOL)suppressShutterSound
                         error:(NSError * _Nullable * _Nullable)error {
    @try {
        settings.photoQualityPrioritization = prioritization;
        if (applyFlash) {
            settings.flashMode = flashMode;
        }
        if (@available(iOS 18.0, *)) {
            if (suppressShutterSound) {
                settings.shutterSoundSuppressionEnabled = YES;
            }
        }
        return YES;
    } @catch (NSException *exception) {
        if (error != NULL) {
            *error = PlataMakeExceptionError(exception);
        }
        return NO;
    }
}

@end
