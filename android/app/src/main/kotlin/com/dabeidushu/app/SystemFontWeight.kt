package com.dabeidushu.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.os.Build
import android.provider.Settings
import android.util.TypedValue
import android.view.View
import android.widget.TextView

/**
 * 手机系统现在用多粗的字。
 *
 * 小米 HyperOS 的"字体粗细"、安卓的"粗体文字"只作用于系统自己画的字（TextView）；
 * Flutter 自己排版、自己画字，不受影响，所以改了手机的字体粗细，App 里的字不跟着变。
 * 系统没有公开"现在是多粗"的接口，这里用比墨量的办法测出来：
 *  1. 按系统的方式（一个普通的 TextView）画一行中文；
 *  2. 用同一个字体按已知的字重（100–900）各画一遍；
 *  3. 墨量最接近的就是系统现在的字重。
 * 字体不能调粗细（只有一种字重）时测不出来，返回 null，App 用默认值。
 */
object SystemFontWeight {
    private const val SAMPLE = "永和九年岁在癸丑暮春之初"
    private const val SIZE = 64f

    fun detect(context: Context): Map<String, Any?> {
        val out = mutableMapOf<String, Any?>()
        try {
            val tv = TextView(context).apply {
                setTextSize(TypedValue.COMPLEX_UNIT_PX, SIZE)
                setTextColor(Color.BLACK)
                includeFontPadding = false
                setSingleLine(true)
                text = SAMPLE
            }
            val system = inkOfView(tv)
            val base = tv.typeface ?: Typeface.DEFAULT
            if (Build.VERSION.SDK_INT >= 28) out["typefaceWeight"] = base.weight
            if (Build.VERSION.SDK_INT >= 26) out["variation"] = tv.paint.fontVariationSettings
            if (Build.VERSION.SDK_INT >= 31) {
                out["adjustment"] = context.resources.configuration.fontWeightAdjustment
            }
            out["settings"] = fontSettings(context)

            // 同一个字体按已知字重画：可变字体直接设 wght 轴，否则按字重挑字体文件
            val curve = mutableListOf<Pair<Int, Double>>()
            for (w in 100..900 step 50) {
                val p = Paint(tv.paint)
                val axis = Build.VERSION.SDK_INT >= 26 && p.setFontVariationSettings("'wght' $w")
                if (!axis) {
                    if (Build.VERSION.SDK_INT < 28) continue
                    p.setFontVariationSettings(null)
                    p.typeface = Typeface.create(base, w, false)
                }
                curve += w to inkOfPaint(p)
            }
            out["ink"] = system
            out["curve"] = curve.joinToString(" ") { "${it.first}:${"%.1f".format(it.second)}" }
            out["weight"] = match(system, curve)
        } catch (e: Throwable) {
            out["error"] = e.toString()
        }
        return out
    }

    /** 在曲线上找墨量最接近的字重（相邻两点之间按直线插值）；曲线太平（字体不能调粗细）返回 null */
    private fun match(ink: Double, curve: List<Pair<Int, Double>>): Int? {
        if (curve.size < 3) return null
        val lo = curve.minOf { it.second }
        val hi = curve.maxOf { it.second }
        if (hi - lo < lo * 0.15) return null
        var best = curve.first().first.toDouble()
        var bestDiff = Double.MAX_VALUE
        for (i in 0 until curve.size - 1) {
            val (w1, a) = curve[i]
            val (w2, b) = curve[i + 1]
            val t = if (b == a) 0.0 else ((ink - a) / (b - a)).coerceIn(0.0, 1.0)
            val v = a + (b - a) * t
            val diff = Math.abs(v - ink)
            if (diff < bestDiff) {
                bestDiff = diff
                best = w1 + (w2 - w1) * t
            }
        }
        return (Math.round(best / 10.0) * 10).toInt()
    }

    private fun inkOfView(tv: TextView): Double {
        val spec = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
        tv.measure(spec, spec)
        tv.layout(0, 0, tv.measuredWidth, tv.measuredHeight)
        val bmp = Bitmap.createBitmap(
            maxOf(1, tv.measuredWidth),
            maxOf(1, tv.measuredHeight),
            Bitmap.Config.ARGB_8888,
        )
        tv.draw(Canvas(bmp))
        return alphaSum(bmp)
    }

    private fun inkOfPaint(p: Paint): Double {
        p.textSize = SIZE
        p.color = Color.BLACK
        p.isAntiAlias = true
        val fm = p.fontMetricsInt
        val w = maxOf(1, p.measureText(SAMPLE).toInt() + 4)
        val h = maxOf(1, fm.descent - fm.ascent + 4)
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        Canvas(bmp).drawText(SAMPLE, 2f, (2 - fm.ascent).toFloat(), p)
        return alphaSum(bmp)
    }

    /** 整张图的墨量（不透明度之和，按一个字 64×64 归一） */
    private fun alphaSum(bmp: Bitmap): Double {
        val px = IntArray(bmp.width * bmp.height)
        bmp.getPixels(px, 0, bmp.width, 0, 0, bmp.width, bmp.height)
        var sum = 0L
        for (c in px) sum += (c ushr 24) and 0xFF
        bmp.recycle()
        return sum / 255.0 / SAMPLE.length
    }

    /** 系统设置里和字体有关的几项（只用来排查，不参与计算；有的系统不让读，读不到就算了） */
    private fun fontSettings(context: Context): String {
        return try {
            val names = mutableListOf<String>()
            context.contentResolver.query(
                Settings.System.CONTENT_URI,
                arrayOf("name", "value"),
                null,
                null,
                null,
            )?.use { c ->
                while (c.moveToNext() && names.size < 12) {
                    val name = c.getString(0) ?: continue
                    val lower = name.lowercase()
                    if (lower.contains("font") || lower.contains("weight")) {
                        names += "$name=${c.getString(1)}"
                    }
                }
            }
            names.joinToString("; ")
        } catch (e: Throwable) {
            ""
        }
    }
}
