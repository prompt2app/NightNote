package com.prompt2app.diary100

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.media.ExifInterface
import java.io.ByteArrayOutputStream

/** 缩小、转正、转成 JPEG。重新编码后不带拍摄位置等信息。 */
object PhotoShrink {
    fun run(path: String, side: Int, quality: Int): ByteArray {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, o)
        check(o.outWidth > 0 && o.outHeight > 0) { "not an image" }
        val long = maxOf(o.outWidth, o.outHeight)
        var sample = 1
        while (long / (sample * 2) >= side) sample *= 2
        val src = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            ?: error("cannot decode")
        val orientation = runCatching {
            ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
        val scale = minOf(1f, side.toFloat() / maxOf(src.width, src.height))
        val m = Matrix().apply {
            postScale(scale, scale)
            when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> postRotate(90f)
                ExifInterface.ORIENTATION_ROTATE_180 -> postRotate(180f)
                ExifInterface.ORIENTATION_ROTATE_270 -> postRotate(270f)
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> postScale(-1f, 1f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> postScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> { postRotate(90f); postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_TRANSVERSE -> { postRotate(270f); postScale(-1f, 1f) }
            }
        }
        val box = android.graphics.RectF(0f, 0f, src.width.toFloat(), src.height.toFloat())
        m.mapRect(box)
        m.postTranslate(-box.left, -box.top)
        val out = Bitmap.createBitmap(
            Math.round(box.width()).coerceAtLeast(1), Math.round(box.height()).coerceAtLeast(1), Bitmap.Config.ARGB_8888
        )
        Canvas(out).apply {
            drawColor(Color.WHITE) // 透明图片垫白底
            drawBitmap(src, m, Paint(Paint.FILTER_BITMAP_FLAG or Paint.ANTI_ALIAS_FLAG))
        }
        src.recycle()
        return ByteArrayOutputStream().use {
            out.compress(Bitmap.CompressFormat.JPEG, quality, it)
            out.recycle()
            it.toByteArray()
        }
    }
}
