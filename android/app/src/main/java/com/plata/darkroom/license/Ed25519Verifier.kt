package com.plata.darkroom.license

import java.math.BigInteger
import java.security.MessageDigest

/**
 * Pure-Kotlin RFC 8032 Ed25519 signature verifier.
 *
 * Works identically on Android API 26–35 and JVM unit tests with zero external dependencies
 * (no GPL/LGPL libraries, no Android API 33+ Conscrypt Ed25519 requirement).
 *
 * Enforces strict RFC 8032 canonical checks:
 * - Public key must be 32 bytes and decode to a valid curve point on -x^2 + y^2 = 1 + d*x^2*y^2 (mod p).
 * - Signature must be 64 bytes with canonical scalar 0 <= S < L (rejects malleable S >= L).
 * - Rejects non-canonical y >= p and negative-zero x encodings.
 */
object Ed25519Verifier {

    // Field prime p = 2^255 - 19
    private val P: BigInteger = BigInteger.ONE.shiftLeft(255).subtract(BigInteger.valueOf(19))

    // Subgroup order L = 2^252 + 27742317777372353535851937790883648493
    private val L: BigInteger = BigInteger.ONE.shiftLeft(252)
        .add(BigInteger("27742317777372353535851937790883648493"))

    // Curve parameter d = -121665 * 121666^(-1) mod p
    private val D: BigInteger = BigInteger.valueOf(-121665)
        .multiply(BigInteger.valueOf(121666).modInverse(P))
        .mod(P)

    private val TWO_D: BigInteger = D.shiftLeft(1).mod(P)

    // sqrt(-1) mod p = 2^((p - 1) / 4) mod p
    private val SQRT_MINUS_ONE: BigInteger = BigInteger.valueOf(2)
        .modPow(P.subtract(BigInteger.ONE).shiftRight(2), P)

    // Exponent (p + 3) / 8 used for square root mod p (p ≡ 5 mod 8)
    private val P_MINUS_5_DIV_8: BigInteger = P.subtract(BigInteger.valueOf(5)).shiftRight(3)

    // Standard Ed25519 base point B (RFC 8032 Section 5.1)
    private val BASE_X: BigInteger = BigInteger(
        "15112221349535400772501151409588531511454012693041857206046113283949847762202"
    )
    private val BASE_Y: BigInteger = BigInteger(
        "46316835694926478169428394003475163141307993866256225615783033603165251855960"
    )
    private val BASE_POINT: ExtPoint = ExtPoint(
        x = BASE_X,
        y = BASE_Y,
        z = BigInteger.ONE,
        t = BASE_X.multiply(BASE_Y).mod(P)
    )

    private val IDENTITY: ExtPoint = ExtPoint(
        x = BigInteger.ZERO,
        y = BigInteger.ONE,
        z = BigInteger.ONE,
        t = BigInteger.ZERO
    )

    private data class ExtPoint(
        val x: BigInteger,
        val y: BigInteger,
        val z: BigInteger,
        val t: BigInteger
    )

    /**
     * Verifies an RFC 8032 Ed25519 signature.
     *
     * @param publicKey32 32-byte raw Ed25519 public key
     * @param message UTF-8 message bytes
     * @param signature64 64-byte raw Ed25519 signature (R || S)
     * @return true iff the signature is strictly valid
     */
    fun verify(publicKey32: ByteArray, message: ByteArray, signature64: ByteArray): Boolean {
        if (publicKey32.size != 32 || signature64.size != 64) return false

        val rBytes = signature64.copyOfRange(0, 32)
        val sBytes = signature64.copyOfRange(32, 64)

        val s = decodeLittleEndian(sBytes)
        if (s.signum() < 0 || s >= L) return false

        val pointA = decodePoint(publicKey32) ?: return false
        val pointR = decodePoint(rBytes) ?: return false

        // H(R || A || M) mod L
        val sha512 = MessageDigest.getInstance("SHA-512")
        sha512.update(rBytes)
        sha512.update(publicKey32)
        sha512.update(message)
        val k = decodeLittleEndian(sha512.digest()).mod(L)

        // Check [S]B == R + [k]A
        val lhs = scalarMul(BASE_POINT, s)
        val rhs = pointAdd(pointR, scalarMul(pointA, k))
        return pointsEqual(lhs, rhs)
    }

    private fun decodeLittleEndian(bytes: ByteArray): BigInteger {
        val be = ByteArray(bytes.size)
        for (i in bytes.indices) {
            be[bytes.size - 1 - i] = bytes[i]
        }
        return BigInteger(1, be)
    }

    private fun decodePoint(encoded: ByteArray): ExtPoint? {
        if (encoded.size != 32) return null
        val signBit = (encoded[31].toInt() ushr 7) and 1
        val yBytes = encoded.copyOf()
        yBytes[31] = (yBytes[31].toInt() and 0x7F).toByte()
        val y = decodeLittleEndian(yBytes)
        if (y >= P) return null

        val y2 = y.multiply(y).mod(P)
        val u = y2.subtract(BigInteger.ONE).mod(P)
        val v = D.multiply(y2).add(BigInteger.ONE).mod(P)

        // x = u * v^3 * (u * v^7)^((p - 5) / 8) mod p
        val v3 = v.multiply(v).mod(P).multiply(v).mod(P)
        val v7 = v3.multiply(v3).mod(P).multiply(v).mod(P)
        val uv7 = u.multiply(v7).mod(P)
        var x = u.multiply(v3).mod(P).multiply(uv7.modPow(P_MINUS_5_DIV_8, P)).mod(P)

        val vx2 = v.multiply(x).mod(P).multiply(x).mod(P)
        if (vx2 != u) {
            val negU = P.subtract(u).mod(P)
            if (vx2 == negU) {
                x = x.multiply(SQRT_MINUS_ONE).mod(P)
            } else {
                return null
            }
        }

        // RFC 8032 Section 5.1.3: if x == 0 and signBit == 1, decoding fails
        if (x.signum() == 0 && signBit == 1) return null

        if ((x.testBit(0) && signBit == 0) || (!x.testBit(0) && signBit == 1)) {
            x = P.subtract(x).mod(P)
        }

        return ExtPoint(
            x = x,
            y = y,
            z = BigInteger.ONE,
            t = x.multiply(y).mod(P)
        )
    }

    // Complete unified addition on twisted Edwards curve with a = -1 (Hisil et al., 2008)
    private fun pointAdd(p1: ExtPoint, p2: ExtPoint): ExtPoint {
        val a = p1.y.subtract(p1.x).multiply(p2.y.subtract(p2.x)).mod(P)
        val b = p1.y.add(p1.x).multiply(p2.y.add(p2.x)).mod(P)
        val c = TWO_D.multiply(p1.t).mod(P).multiply(p2.t).mod(P)
        val d = p1.z.multiply(p2.z).shiftLeft(1).mod(P)
        val e = b.subtract(a).mod(P)
        val f = d.subtract(c).mod(P)
        val g = d.add(c).mod(P)
        val h = b.add(a).mod(P)
        return ExtPoint(
            x = e.multiply(f).mod(P),
            y = g.multiply(h).mod(P),
            z = f.multiply(g).mod(P),
            t = e.multiply(h).mod(P)
        )
    }

    private fun scalarMul(point: ExtPoint, scalar: BigInteger): ExtPoint {
        var result = IDENTITY
        var addend = point
        var k = scalar
        while (k.signum() > 0) {
            if (k.testBit(0)) {
                result = pointAdd(result, addend)
            }
            addend = pointAdd(addend, addend)
            k = k.shiftRight(1)
        }
        return result
    }

    private fun pointsEqual(p1: ExtPoint, p2: ExtPoint): Boolean {
        val xEq = p1.x.multiply(p2.z).mod(P) == p2.x.multiply(p1.z).mod(P)
        val yEq = p1.y.multiply(p2.z).mod(P) == p2.y.multiply(p1.z).mod(P)
        return xEq && yEq
    }
}
