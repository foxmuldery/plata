package com.plata.darkroom.review

import android.app.Activity
import com.google.android.play.core.review.ReviewManagerFactory

internal fun createPlatformPlayReviewLauncher(): PlayReviewLauncher = PlayReviewLauncher { activity: Activity, onFinished ->
    try {
        val manager = ReviewManagerFactory.create(activity)
        manager.requestReviewFlow().addOnCompleteListener { requestTask ->
            if (!requestTask.isSuccessful) {
                onFinished(false)
                return@addOnCompleteListener
            }
            val reviewInfo = requestTask.result
            manager.launchReviewFlow(activity, reviewInfo).addOnCompleteListener {
                onFinished(true)
            }
        }
    } catch (_: Throwable) {
        onFinished(false)
    }
}
