package com.plata.darkroom.review

internal fun createPlatformPlayReviewLauncher(): PlayReviewLauncher = PlayReviewLauncher { _, onFinished ->
    onFinished(false)
}
