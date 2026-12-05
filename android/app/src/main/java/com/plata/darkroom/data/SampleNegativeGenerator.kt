package com.plata.darkroom.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import com.plata.darkroom.R

object SampleNegativeGenerator {

    fun loadReferencePhoto(context: Context): Bitmap {
        val opts = BitmapFactory.Options().apply {
            inScaled = false
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        return runCatching {
            BitmapFactory.decodeResource(context.resources, R.drawable.sample_reference_photo, opts)
        }.getOrNull() ?: generateStreetNegative()
    }

    fun generateStreetNegative(width: Int = 1200, height: Int = 900): Bitmap {
        val bmp = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        paint.shader = LinearGradient(
            0f, 0f, 0f, height * 0.62f,
            intArrayOf(Color.rgb(36, 87, 168), Color.rgb(107, 163, 224)),
            null, Shader.TileMode.CLAMP
        )
        canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint)
        paint.shader = null
        paint.color = Color.rgb(219, 184, 143)
        canvas.drawRect(width * 0.56f, height * 0.08f, width.toFloat(), height * 0.80f, paint)
        paint.color = Color.rgb(31, 33, 38)
        canvas.drawRect(0f, 0f, width * 0.42f, height * 0.85f, paint)
        paint.color = Color.rgb(199, 184, 163)
        canvas.drawRect(width * 0.42f, height * 0.55f, width.toFloat(), height.toFloat(), paint)
        return bmp
    }
}
