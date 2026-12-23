package org.neuqone.neuq_one.widgets

import android.content.Context
import org.neuqone.neuq_one.R
import kotlin.math.roundToInt

/** Device-wide presentation preferences. No academic or account data is stored here. */
internal data class WidgetStyle(
    val cornerRadius: Int? = null,
    val fontSize: Int? = null,
    val centerVertically: Boolean = false,
    val centerHorizontally: Boolean = false,
    val showGridLines: Boolean = true
) {
    val courseShape: Int get() = shapes[cornerRadius?.let { (it * .6).roundToInt().coerceIn(0, 10) } ?: 5]
    val courseSp: Float? get() = fontSize?.let { (it * .8f).coerceIn(8f, 13f) }

    companion object {
        // Resource-backed icons scale with the actual launcher bounds without bitmap stretching.
        private val shapes = intArrayOf(
            R.drawable.widget_course_radius_0, R.drawable.widget_course_radius_1,
            R.drawable.widget_course_radius_2, R.drawable.widget_course_radius_3,
            R.drawable.widget_course_radius_4, R.drawable.widget_course_surface,
            R.drawable.widget_course_radius_6, R.drawable.widget_course_radius_7,
            R.drawable.widget_course_radius_8, R.drawable.widget_course_radius_9,
            R.drawable.widget_course_radius_10
        )

        fun from(values: Map<*, *>) = WidgetStyle(
            cornerRadius = (values["cornerRadius"] as? Int)?.takeIf { it in 0..20 },
            fontSize = (values["fontSize"] as? Int)?.takeIf { it in 8..22 },
            centerVertically = values["centerVertically"] == true,
            centerHorizontally = values["centerHorizontally"] == true,
            showGridLines = values["showGridLines"] != false
        )
    }
}

internal class WidgetStyleStore(context: Context) {
    private val prefs = context.getSharedPreferences("desktop-widget-appearance", Context.MODE_PRIVATE)

    fun read() = WidgetStyle.from(prefs.all)

    // Called on the serial widget executor, including when no widgets are installed.
    fun update(style: WidgetStyle): Boolean {
        if (read() == style) return false
        val edit = prefs.edit().clear()
            .putBoolean("centerVertically", style.centerVertically)
            .putBoolean("centerHorizontally", style.centerHorizontally)
            .putBoolean("showGridLines", style.showGridLines)
        style.cornerRadius?.let { edit.putInt("cornerRadius", it) }
        style.fontSize?.let { edit.putInt("fontSize", it) }
        check(edit.commit())
        return true
    }
}
