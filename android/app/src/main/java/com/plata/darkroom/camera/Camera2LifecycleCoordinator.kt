package com.plata.darkroom.camera

/**
 * Atomic, thread-safe Camera2 lifecycle & resource ownership coordinator.
 *
 * Isolates all cross-thread state transitions between Main Thread (`start`, `stop`, retry timers,
 * foldable SurfaceTexture swaps, permission revocation) and Camera2 background `HandlerThread`
 * callbacks (`onOpened`, `onDisconnected`, `onError`, `onConfigured`, `ImageReader` callbacks).
 *
 * Design invariants:
 * 1. All state reads/mutations happen strictly under [lock]; blocking/binder `close()`/`release()`/
 *    `quitSafely()` calls ALWAYS execute OUTSIDE [lock] on detached [ResourceSet] snapshots to
 *    guarantee zero deadlocks between Main Thread and Camera2 HandlerThread.
 * 2. Every retry path, early abort (`cameraId == null`, permission revoked, released surface),
 *    `onDisconnected`, `onError`, `onFailure`, foldable SurfaceTexture swap, and `stop()` detaches
 *    all prior resources immediately. The controller enqueues their disposal before opening
 *    another device. Hardware shutdown must never block the UI thread or hold this lock.
 * 3. `onOpened()` NEVER resets [transientRetryCount]. Only [onStablePreviewFrame] (after session
 *    configuration AND first repeating preview frame completion) resets the retry budget, preventing
 *    unbounded open-then-immediate-error retry loops.
 * 4. Every JPEG and RAW callback is gated by BOTH `sessionGeneration` AND `captureGeneration`,
 *    strictly isolating stale callbacks from closed/retried/swapped sessions.
 */
internal class Camera2LifecycleCoordinator<D, S, IR, RIR, PS, HT, RT>(
    private val maxTransientRetries: Int = 2,
    private val baseRetryDelayMs: Long = 280L
) {
    data class ResourceSet<D, S, IR, RIR, PS, HT>(
        val session: S? = null,
        val device: D? = null,
        val imageReader: IR? = null,
        val rawImageReader: RIR? = null,
        val previewSurface: PS? = null,
        val handlerThread: HT? = null
    ) {
        fun isEmpty(): Boolean =
            session == null &&
                device == null &&
                imageReader == null &&
                rawImageReader == null &&
                previewSurface == null &&
                handlerThread == null
    }

    data class StartTicket(
        val sessionGen: Long,
        val captureGen: Long
    )

    data class Preview<D, S, PS>(
        val device: D, val session: S, val surface: PS, val sessionGen: Long
    )

    data class BeginStartOutcome<D, S, IR, RIR, PS, HT, RT>(
        val ticket: StartTicket?,
        val staleResourcesToDispose: ResourceSet<D, S, IR, RIR, PS, HT>,
        val cancelledRetry: RT?,
        val shouldClearPendingRaw: Boolean
    )

    data class StopOutcome<D, S, IR, RIR, PS, HT, RT>(
        val resourcesToDispose: ResourceSet<D, S, IR, RIR, PS, HT>,
        val cancelledRetry: RT?
    )

    sealed class FailureDecision<D, S, IR, RIR, PS, HT, RT> {
        data class Ignored<D, S, IR, RIR, PS, HT, RT>(
            val staleDeviceOnly: D? = null
        ) : FailureDecision<D, S, IR, RIR, PS, HT, RT>()

        data class ScheduleRetry<D, S, IR, RIR, PS, HT, RT>(
            val expectedSessionGen: Long,
            val attemptNumber: Int,
            val delayMs: Long,
            val resourcesToDispose: ResourceSet<D, S, IR, RIR, PS, HT>,
            val cancelledRetry: RT?
        ) : FailureDecision<D, S, IR, RIR, PS, HT, RT>()

        data class Suspended<D, S, IR, RIR, PS, HT, RT>(
            val resourcesToDispose: ResourceSet<D, S, IR, RIR, PS, HT>,
            val cancelledRetry: RT?
        ) : FailureDecision<D, S, IR, RIR, PS, HT, RT>()

        data class Fatal<D, S, IR, RIR, PS, HT, RT>(
            val resourcesToDispose: ResourceSet<D, S, IR, RIR, PS, HT>,
            val cancelledRetry: RT?
        ) : FailureDecision<D, S, IR, RIR, PS, HT, RT>()
    }

    private val lock = Any()

    private var sessionGen: Long = 0L
    private var captureGen: Long = 0L
    private var isStarting: Boolean = false
    private var activeSurfaceToken: Any? = null
    private var transientRetryCount: Int = 0
    private var hasStablePreviewForCurrentStart: Boolean = false
    private var pendingRetry: RT? = null

    private var device: D? = null
    private var session: S? = null
    private var imageReader: IR? = null
    private var rawImageReader: RIR? = null
    private var previewSurface: PS? = null
    private var handlerThread: HT? = null

    fun currentSessionGeneration(): Long = synchronized(lock) { sessionGen }
    fun currentCaptureGeneration(): Long = synchronized(lock) { captureGen }
    fun currentTransientRetryCount(): Int = synchronized(lock) { transientRetryCount }
    fun currentDevice(): D? = synchronized(lock) { device }
    fun currentSession(): S? = synchronized(lock) { session }
    fun currentImageReader(): IR? = synchronized(lock) { imageReader }
    fun currentRawImageReader(): RIR? = synchronized(lock) { rawImageReader }
    fun currentPreviewSurface(): PS? = synchronized(lock) { previewSurface }
    fun currentActiveSurfaceToken(): Any? = synchronized(lock) { activeSurfaceToken }
    /** Snapshot one generation. A callback on an old thread cannot drive its replacement. */
    fun previewFor(owner: Any): Preview<D, S, PS>? = synchronized(lock) {
        if (handlerThread !== owner) return null
        Preview(device ?: return null, session ?: return null, previewSurface ?: return null, sessionGen)
    }

    fun isCallbackCurrent(expectedSessionGen: Long, expectedCaptureGen: Long): Boolean =
        synchronized(lock) { sessionGen == expectedSessionGen && captureGen == expectedCaptureGen }

    /**
     * Begins a fresh or retried start attempt.
     * - If permission is missing or surface is already released: cancels any pending retry,
     *   bumps generations, detaches any leftover resources, and returns `ticket = null`.
     * - If already starting/running on the SAME [surfaceToken] (non-retry): no-op (`ticket = null`, empty dispose).
     * - If switching to a new [surfaceToken] (e.g. foldable switch) OR retrying after failure:
     *   atomically detaches 100% of prior resources FIRST so zero handles can ever leak.
     */
    fun beginStart(
        surfaceToken: Any,
        hasPermission: Boolean,
        isSurfaceReleased: Boolean,
        resetRetries: Boolean,
        expectedRetrySessionGen: Long? = null
    ): BeginStartOutcome<D, S, IR, RIR, PS, HT, RT> = synchronized(lock) {
        if (expectedRetrySessionGen != null && sessionGen != expectedRetrySessionGen) {
            return BeginStartOutcome(
                ticket = null,
                staleResourcesToDispose = ResourceSet(),
                cancelledRetry = null,
                shouldClearPendingRaw = false
            )
        }
        if (isSurfaceReleased || !hasPermission) {
            val cancelled = pendingRetry
            pendingRetry = null
            sessionGen += 1L
            captureGen += 1L
            isStarting = false
            activeSurfaceToken = null
            if (resetRetries || !hasPermission) {
                transientRetryCount = 0
            }
            val detached = detachAllResourcesLocked()
            return BeginStartOutcome(
                ticket = null,
                staleResourcesToDispose = detached,
                cancelledRetry = cancelled,
                shouldClearPendingRaw = !detached.isEmpty()
            )
        }

        // Idempotent guard only for fresh calls on the exact same live surface while active/starting
        if (expectedRetrySessionGen == null && activeSurfaceToken === surfaceToken && (isStarting || device != null)) {
            return BeginStartOutcome(
                ticket = null,
                staleResourcesToDispose = ResourceSet(),
                cancelledRetry = null,
                shouldClearPendingRaw = false
            )
        }

        val cancelled = pendingRetry
        pendingRetry = null
        val stale = detachAllResourcesLocked()
        val hadStale = !stale.isEmpty()

        if (resetRetries) {
            transientRetryCount = 0
        }
        hasStablePreviewForCurrentStart = false
        sessionGen += 1L
        captureGen += 1L
        activeSurfaceToken = surfaceToken
        isStarting = true

        return BeginStartOutcome(
            ticket = StartTicket(sessionGen = sessionGen, captureGen = captureGen),
            staleResourcesToDispose = stale,
            cancelledRetry = cancelled,
            shouldClearPendingRaw = hadStale
        )
    }

    /**
     * Registers newly allocated per-attempt thread/surface/readers for [expectedSessionGen].
     * Returns `null` if accepted; returns [bundle] back for immediate disposal if a concurrent
     * `stop()` or newer `start()` already invalidated [expectedSessionGen].
     */
    fun attachAttemptResources(
        expectedSessionGen: Long,
        bundle: ResourceSet<D, S, IR, RIR, PS, HT>
    ): ResourceSet<D, S, IR, RIR, PS, HT>? = synchronized(lock) {
        if (sessionGen != expectedSessionGen ||
            handlerThread != null ||
            previewSurface != null ||
            imageReader != null ||
            rawImageReader != null
        ) {
            return bundle
        }
        handlerThread = bundle.handlerThread
        previewSurface = bundle.previewSurface
        imageReader = bundle.imageReader
        rawImageReader = bundle.rawImageReader
        return null
    }

    /**
     * Aborts an in-progress start (e.g. `cameraId == null` or synchronous exception before openCamera),
     * detaching any partially allocated resources (such as an already-started HandlerThread).
     */
    fun abortStartBeforeOpen(expectedSessionGen: Long): ResourceSet<D, S, IR, RIR, PS, HT> = synchronized(lock) {
        if (sessionGen != expectedSessionGen) return ResourceSet()
        sessionGen += 1L
        captureGen += 1L
        isStarting = false
        activeSurfaceToken = null
        detachAllResourcesLocked()
    }

    /**
     * Binds opened [openedDevice] ONLY if [expectedSessionGen] is still current and surface is live.
     * Deliberately does NOT reset [transientRetryCount] so open-then-immediate-error loops remain bounded!
     * Returns `true` if accepted; `false` means caller MUST immediately close [openedDevice].
     */
    fun onDeviceOpened(
        expectedSessionGen: Long,
        openedDevice: D,
        isSurfaceReleased: Boolean
    ): Boolean = synchronized(lock) {
        if (sessionGen != expectedSessionGen || isSurfaceReleased || device != null) {
            return false
        }
        isStarting = false
        device = openedDevice
        return true
    }

    /**
     * Binds configured [configuredSession] ONLY if [expectedSessionGen] is still current.
     * Returns `true` if accepted; `false` means caller MUST immediately close [configuredSession].
     */
    fun onSessionConfigured(
        expectedSessionGen: Long,
        configuredSession: S
    ): Boolean = synchronized(lock) {
        if (sessionGen != expectedSessionGen || device == null || session != null) {
            return false
        }
        session = configuredSession
        return true
    }

    /**
     * Replaces/drops `rawImageReader` during HAL fallback when `onConfigureFailed` retries without RAW.
     * Returns the old `rawImageReader` to close outside the lock, or `null` if stale.
     */
    fun detachRawReaderForFallback(expectedSessionGen: Long): RIR? = synchronized(lock) {
        if (sessionGen != expectedSessionGen) return null
        val old = rawImageReader
        rawImageReader = null
        old
    }

    /**
     * Called once the repeating preview actually completes a frame for [expectedSessionGen].
     * Only a verified streaming session earns a fresh transient retry budget.
     */
    fun onStablePreviewFrame(expectedSessionGen: Long): Boolean = synchronized(lock) {
        if (sessionGen != expectedSessionGen || hasStablePreviewForCurrentStart) return false
        hasStablePreviewForCurrentStart = true
        transientRetryCount = 0
        true
    }

    /**
     * Handles OS camera disconnect (fold/unfold, priority eviction): detaches 100% of resources
     * and bumps generations so stale callbacks cannot leak.
     */
    fun onDeviceDisconnected(expectedSessionGen: Long): StopOutcome<D, S, IR, RIR, PS, HT, RT>? = synchronized(lock) {
        if (sessionGen != expectedSessionGen) return null
        val cancelled = pendingRetry
        pendingRetry = null
        sessionGen += 1L
        captureGen += 1L
        isStarting = false
        activeSurfaceToken = null
        val detached = detachAllResourcesLocked()
        StopOutcome(resourcesToDispose = detached, cancelledRetry = cancelled)
    }

    /**
     * Handles `onError`, `openCamera` throw, or fatal `onConfigureFailed`.
     * ALWAYS detaches 100% of current attempt resources BEFORE deciding whether to schedule a retry
     * or terminate, eliminating retry-path and error-path leaks of HandlerThread / Surface / ImageReaders.
     */
    fun onFailureOrError(
        expectedSessionGen: Long,
        isTransient: Boolean,
        isSurfaceReleased: Boolean,
        hasPermission: Boolean,
        incomingDevice: D? = null
    ): FailureDecision<D, S, IR, RIR, PS, HT, RT> = synchronized(lock) {
        if (sessionGen != expectedSessionGen) {
            return FailureDecision.Ignored(staleDeviceOnly = incomingDevice)
        }
        val cancelled = pendingRetry
        pendingRetry = null
        isStarting = false
        // Always bump captureGeneration so no stale JPEG/RAW callback from this failed attempt can fire
        captureGen += 1L

        val detached = detachAllResourcesLocked()
        val withDevice = if (detached.device == null && incomingDevice != null) {
            detached.copy(device = incomingDevice)
        } else {
            detached
        }
        // Clear activeSurfaceToken so next retry/start won't hit the idempotent active guard
        activeSurfaceToken = null

        if (isTransient && hasPermission && !isSurfaceReleased && transientRetryCount < maxTransientRetries) {
            transientRetryCount += 1
            val delayMs = baseRetryDelayMs * transientRetryCount
            return FailureDecision.ScheduleRetry(
                expectedSessionGen = expectedSessionGen,
                attemptNumber = transientRetryCount,
                delayMs = delayMs,
                resourcesToDispose = withDevice,
                cancelledRetry = cancelled
            )
        }

        // Terminal failure or retry budget exhausted: invalidate sessionGen too
        sessionGen += 1L
        return if (isTransient) {
            FailureDecision.Suspended(resourcesToDispose = withDevice, cancelledRetry = cancelled)
        } else {
            FailureDecision.Fatal(resourcesToDispose = withDevice, cancelledRetry = cancelled)
        }
    }

    /**
     * Registers a scheduled retry handle ONLY if [expectedSessionGen] is still active.
     * Returns `true` if stored; `false` means caller must cancel [retryHandle] immediately.
     */
    fun registerPendingRetry(expectedSessionGen: Long, retryHandle: RT): Boolean = synchronized(lock) {
        if (sessionGen != expectedSessionGen || pendingRetry != null) {
            return false
        }
        pendingRetry = retryHandle
        return true
    }

    /**
     * Explicit stop (`ON_PAUSE`, permission revoked, navigation away, camera toggle, dispose).
     * Atomically invalidates generations, cancels pending retries, resets retry count, and
     * detaches every resource for safe disposal outside the lock.
     */
    fun stop(): StopOutcome<D, S, IR, RIR, PS, HT, RT> = synchronized(lock) {
        sessionGen += 1L
        captureGen += 1L
        val cancelled = pendingRetry
        pendingRetry = null
        isStarting = false
        transientRetryCount = 0
        hasStablePreviewForCurrentStart = false
        activeSurfaceToken = null
        val detached = detachAllResourcesLocked()
        StopOutcome(resourcesToDispose = detached, cancelledRetry = cancelled)
    }

    private fun detachAllResourcesLocked(): ResourceSet<D, S, IR, RIR, PS, HT> {
        val snap = ResourceSet(
            session = session,
            device = device,
            imageReader = imageReader,
            rawImageReader = rawImageReader,
            previewSurface = previewSurface,
            handlerThread = handlerThread
        )
        session = null
        device = null
        imageReader = null
        rawImageReader = null
        previewSurface = null
        handlerThread = null
        return snap
    }
}
