package com.plata.darkroom.review

import android.app.Activity

/**
 * Flavor-isolated bridge for Google Play In-App Review.
 * `play` uses Play Core ReviewManagerFactory; `direct` / `directFree` provide a zero-dependency no-op.
 */
fun interface PlayReviewLauncher {
    fun launch(activity: Activity, onFinished: (Boolean) -> Unit)
}
