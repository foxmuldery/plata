package com.plata.darkroom.gl

import com.plata.darkroom.model.PrintCropAspect
import com.plata.darkroom.model.PrintCropTransform
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PrintRoomStraightenMatrixTest {

    private fun applyTexMatrix(m: FloatArray, u: Float, v: Float): Pair<Float, Float> {
        val outU = m[0] * u + m[4] * v + m[12]
        val outV = m[1] * u + m[5] * v + m[13]
        return outU to outV
    }

    @Test
    fun glCoverTransformMatrix_matchesOffscreenInverseMapAcrossAnglesZoomsPansAndAspects() {
        val matrix = FloatArray(16)
        val cases = listOf(
            Triple(0.75f, 0.75f, PrintCropTransform(straightenDegrees = -13.6f)),
            Triple(0.75f, 0.75f, PrintCropTransform(straightenDegrees = +15.0f, cropZoom = 1.4f, cropPanX = 0.08f, cropPanY = -0.05f)),
            Triple(4f / 3f, 3f / 4f, PrintCropTransform(aspect = PrintCropAspect.THREE_FOUR, straightenDegrees = -11.8f, cropZoom = 1.25f, cropPanX = -0.12f, cropPanY = 0.04f)),
            Triple(3f / 4f, 16f / 9f, PrintCropTransform(aspect = PrintCropAspect.CINEMA_WIDE, straightenDegrees = +8.5f, cropZoom = 1.6f, cropPanX = 0.05f, cropPanY = 0.09f)),
            Triple(1f, 3f / 2f, PrintCropTransform(aspect = PrintCropAspect.THREE_TWO, straightenDegrees = -6.2f, cropZoom = 1.0f))
        )
        val samplePoints = listOf(
            0.0f to 0.0f,
            1.0f to 0.0f,
            0.0f to 1.0f,
            1.0f to 1.0f,
            0.5f to 0.5f,
            0.25f to 0.75f
        )

        for ((srcAspect, targetAspect, transform) in cases) {
            val (glPanX, glPanY) = transform.previewShaderPan(srcAspect, targetAspect)
            val effScale = transform.effectiveScale(targetAspect)
            PlataGLRenderer.fillCoverTransformMatrix(
                sourceAspect = srcAspect,
                targetAspect = targetAspect,
                zoom = effScale,
                panX = glPanX,
                panY = glPanY,
                straightenDegrees = transform.straightenDegrees,
                outMatrix = matrix
            )
            for ((uIn, vIn) in samplePoints) {
                val (glU, glV) = applyTexMatrix(matrix, uIn, vIn)
                val (refU, refV) = transform.inverseMapViewportPoint(
                    vx = (uIn - 0.5).toDouble(),
                    vy = (vIn - 0.5).toDouble(),
                    srcAspect = srcAspect,
                    targetRatio = targetAspect
                )
                assertEquals("U mismatch for $transform at ($uIn,$vIn)", refU.toFloat(), glU, 1e-4f)
                assertEquals("V mismatch for $transform at ($uIn,$vIn)", refV.toFloat(), glV, 1e-4f)
                // All 4 viewport corners must stay inside [0, 1] source texture bounds (zero black corners)
                assertTrue("Corner U out of bounds: $glU for $transform", glU in -1e-4f..1.0001f)
                assertTrue("Corner V out of bounds: $glV for $transform", glV in -1e-4f..1.0001f)
            }
        }
    }

    @Test
    fun glCoverTransformMatrix_positiveAngleRotatesImageVisiblyClockwise() {
        val matrix = FloatArray(16)
        val t = PrintCropTransform(straightenDegrees = +15.0f)
        val (glPanX, glPanY) = t.previewShaderPan(0.75f, 0.75f)
        PlataGLRenderer.fillCoverTransformMatrix(
            sourceAspect = 0.75f,
            targetAspect = 0.75f,
            zoom = t.effectiveScale(0.75f),
            panX = glPanX,
            panY = glPanY,
            straightenDegrees = t.straightenDegrees,
            outMatrix = matrix
        )
        // Top-center of viewport (u=0.5, v=0.0) must sample left of center (u < 0.5) for +15 deg CW visual rotation
        val (topCenterSampleU, _) = applyTexMatrix(matrix, 0.5f, 0.0f)
        assertTrue("Expected top-center to sample left of 0.5 for CW rotation, got $topCenterSampleU", topCenterSampleU < 0.42f)
    }
}
