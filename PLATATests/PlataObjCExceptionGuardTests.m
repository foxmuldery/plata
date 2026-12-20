#import <XCTest/XCTest.h>
#import "../PLATA/Engine/PlataObjCExceptionGuard.h"

/// Pure Objective-C test double matching the `AVCaptureSession` controls-transaction selectors
/// invoked by `+[PlataObjCExceptionGuard replaceControls:onSession:delegate:delegateQueue:error:]`.
@interface PlataMockCaptureSession : NSObject
@property (nonatomic, assign) NSInteger beginCount;
@property (nonatomic, assign) NSInteger commitCount;
@property (nonatomic, assign) BOOL throwOnAddControl;
@property (nonatomic, assign) BOOL throwOnCommit;
@property (nonatomic, strong) NSMutableArray *storedControls;
@property (nonatomic, weak, nullable) id capturedDelegate;
@end

@implementation PlataMockCaptureSession

- (instancetype)init {
    self = [super init];
    if (self) {
        _storedControls = [NSMutableArray array];
    }
    return self;
}

- (void)beginConfiguration {
    self.beginCount += 1;
}

- (void)commitConfiguration {
    self.commitCount += 1;
    if (self.throwOnCommit) {
        [NSException raise:NSGenericException format:@"Simulated commitConfiguration failure"];
    }
}

- (NSArray *)controls {
    return [self.storedControls copy];
}

- (void)removeControl:(id)control {
    [self.storedControls removeObject:control];
}

- (BOOL)canAddControl:(id)control {
    return YES;
}

- (void)addControl:(id)control {
    if (self.throwOnAddControl) {
        [NSException raise:NSInvalidArgumentException format:@"Simulated addControl failure"];
    }
    [self.storedControls addObject:control];
}

- (void)setControlsDelegate:(nullable id)delegate queue:(nullable dispatch_queue_t)queue {
    self.capturedDelegate = delegate;
}

@end

@interface PlataObjCExceptionGuardTests : XCTestCase
@end

@implementation PlataObjCExceptionGuardTests

- (void)testReplaceControlsCommitOnlyExceptionReturnsFailureAndCommitsOnce {
    if (@available(iOS 18.0, *)) {
        PlataMockCaptureSession *mockSession = [[PlataMockCaptureSession alloc] init];
        mockSession.throwOnCommit = YES;

        NSArray *controls = @[@"FilmPickerStub"];
        NSError *error = nil;
        BOOL ok = [PlataObjCExceptionGuard replaceControls:(NSArray<AVCaptureControl *> *)controls
                                                 onSession:(AVCaptureSession *)mockSession
                                                  delegate:nil
                                             delegateQueue:dispatch_get_main_queue()
                                                     error:&error];

        XCTAssertFalse(ok, @"Commit-only NSException MUST make replaceControls return NO");
        XCTAssertNotNil(error);
        XCTAssertEqualObjects(error.domain, PlataObjCExceptionErrorDomain);
        XCTAssertEqualObjects(error.userInfo[@"NSExceptionName"], NSGenericException);
        XCTAssertEqual(mockSession.beginCount, 1);
        XCTAssertEqual(mockSession.commitCount, 1);

        // Subsequent clean replaceControls must succeed on the same session.
        mockSession.throwOnCommit = NO;
        NSError *recoveryError = nil;
        BOOL recovered = [PlataObjCExceptionGuard replaceControls:(NSArray<AVCaptureControl *> *)controls
                                                        onSession:(AVCaptureSession *)mockSession
                                                         delegate:nil
                                                    delegateQueue:dispatch_get_main_queue()
                                                            error:&recoveryError];
        XCTAssertTrue(recovered);
        XCTAssertNil(recoveryError);
        XCTAssertEqual(mockSession.beginCount, 2);
        XCTAssertEqual(mockSession.commitCount, 2);
        XCTAssertEqual(mockSession.storedControls.count, 1u);
    }
}

- (void)testReplaceControlsMidBodyExceptionCommitsExactlyOnceAndRecovers {
    if (@available(iOS 18.0, *)) {
        PlataMockCaptureSession *mockSession = [[PlataMockCaptureSession alloc] init];
        mockSession.throwOnAddControl = YES;

        NSArray *controls = @[@"FilmPickerStub", @"EVSliderStub"];
        NSError *error = nil;
        BOOL ok = [PlataObjCExceptionGuard replaceControls:(NSArray<AVCaptureControl *> *)controls
                                                 onSession:(AVCaptureSession *)mockSession
                                                  delegate:nil
                                             delegateQueue:dispatch_get_main_queue()
                                                     error:&error];

        XCTAssertFalse(ok);
        XCTAssertNotNil(error);
        XCTAssertEqualObjects(error.domain, PlataObjCExceptionErrorDomain);
        XCTAssertEqualObjects(error.userInfo[@"NSExceptionName"], NSInvalidArgumentException);
        XCTAssertEqual(mockSession.beginCount, 1);
        XCTAssertEqual(mockSession.commitCount, 1);

        mockSession.throwOnAddControl = NO;
        NSError *recoveryError = nil;
        BOOL recovered = [PlataObjCExceptionGuard replaceControls:(NSArray<AVCaptureControl *> *)controls
                                                        onSession:(AVCaptureSession *)mockSession
                                                         delegate:nil
                                                    delegateQueue:dispatch_get_main_queue()
                                                            error:&recoveryError];
        XCTAssertTrue(recovered);
        XCTAssertNil(recoveryError);
        XCTAssertEqual(mockSession.beginCount, 2);
        XCTAssertEqual(mockSession.commitCount, 2);
        XCTAssertEqual(mockSession.storedControls.count, 2u);
    }
}

- (void)testPerformTransactionCommitOnlyExceptionReturnsFailureAndCommitsOnce {
    __block NSInteger beginCount = 0;
    __block NSInteger bodyCount = 0;
    __block NSInteger commitCount = 0;
    NSError *error = nil;

    BOOL ok = [PlataObjCExceptionGuard performTransactionWithBegin:^{
        beginCount += 1;
    } body:^{
        bodyCount += 1;
    } commit:^{
        commitCount += 1;
        [NSException raise:NSGenericException format:@"Simulated commit-only exception"];
    } error:&error];

    XCTAssertFalse(ok, @"Commit-only exception in @finally must return NO");
    XCTAssertNotNil(error);
    XCTAssertEqualObjects(error.domain, PlataObjCExceptionErrorDomain);
    XCTAssertEqualObjects(error.userInfo[@"NSExceptionName"], NSGenericException);
    XCTAssertEqual(beginCount, 1);
    XCTAssertEqual(bodyCount, 1);
    XCTAssertEqual(commitCount, 1);
}

@end
