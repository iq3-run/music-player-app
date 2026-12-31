package com.iq3run.music_widgets

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Shader
import kotlin.math.max
import kotlin.math.min

/**
 * The picture in [path] as a square with round corners, or null if there is
 * none. Small, as it is copied to the home screen's process.
 */
internal fun loadCover(context: Context, path: String?, sideDp: Int): Bitmap? {
    if (path == null) return null
    val density = context.resources.displayMetrics.density
    val side = (sideDp * density).toInt()
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(path, bounds)
    val options = BitmapFactory.Options().apply {
        inSampleSize = max(1, min(bounds.outWidth, bounds.outHeight) / side)
    }
    // Android may have cleared the cache with the pictures.
    val picture = BitmapFactory.decodeFile(path, options) ?: return null
    val scale = side.toFloat() / min(picture.width, picture.height)
    val shader = BitmapShader(picture, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
    shader.setLocalMatrix(
        Matrix().apply {
            setScale(scale, scale)
            postTranslate((side - picture.width * scale) / 2, (side - picture.height * scale) / 2)
        },
    )
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
        this.shader = shader
    }
    val cover = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
    val radius = 8 * density
    Canvas(cover).drawRoundRect(0f, 0f, side.toFloat(), side.toFloat(), radius, radius, paint)
    return cover
}
