package org.neuqone.neuq_one.widgets

import android.content.Context
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.os.Build
import android.text.Layout
import android.text.SpannableString
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextPaint
import android.text.style.AlignmentSpan
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import org.neuqone.neuq_one.R
import java.time.Instant
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt

internal class WidgetAppearance(private val context: Context) {
    val dark = context.resources.configuration.uiMode and 0x30 == 0x20
    val fontScale = context.resources.configuration.fontScale
    fun dp(value: Int): Int = (value * context.resources.displayMetrics.density).roundToInt()
    fun color(resource: Int) = context.getColor(resource)
}

internal class WidgetRenderer(
    private val context: Context,
    private val style: WidgetStyle = WidgetStyleStore(context).read()
) {
    private val look = WidgetAppearance(context)

    fun render(
        kind: WidgetKind, id: Int, size: WidgetSize, data: WidgetData,
        selectedWeek: Int?, link: String?
    ): RemoteViews = when (kind) {
        WidgetKind.TODAY -> today(id, size, data, link)
        WidgetKind.WEEK -> week(id, size, data, selectedWeek, link)
        WidgetKind.EXAMS -> exams(id, size, data, link)
    }.apply {
        // Reset the background even when the launcher reuses a previous installation's view.
        setInt(R.id.widget_root, "setBackgroundResource", R.drawable.widget_surface)
    }

    private fun views(layout: Int) = RemoteViews(context.packageName, layout)

    private fun gridViews(layout: Int, border: Int = R.id.widget_column_border) = views(layout).apply {
        if (!style.showGridLines) setViewVisibility(border, View.INVISIBLE)
    }

    private fun today(id: Int, size: WidgetSize, data: WidgetData, link: String?): RemoteViews {
        val teachingWeek = data.currentWeek()
        val day = data.today.dayOfWeek.value
        val wide = WidgetSizePolicy.wide(size)
        val courses = data.todayCourses
        return views(R.layout.widget_today_list).apply {
            listInsets()
            val weekday = weekday(day)
            text(R.id.widget_trail, if (wide && teachingWeek != null) "第${teachingWeek}周 · $weekday" else weekday)
            open(R.id.widget_header, id, link, WidgetNavigation.TIMETABLE)
            if (courses.isEmpty() || data.todayCoursesEnded) {
                when {
                    data.todayCoursesEnded -> todayStatus("今日日程已结束", "今天辛苦了", R.drawable.widget_day_done)
                    !data.timetableReady -> todayStatus("暂无课表", "点击打开课表", 0)
                    else -> todayStatus("今日无课", "好好享受今天", R.drawable.widget_day_free)
                }
                open(R.id.widget_empty, id, link, WidgetNavigation.TIMETABLE)
            } else {
                val stack = WidgetSizePolicy.stack(WidgetKind.TODAY, size, look.fontScale, courses.size)
                rows(stack) { index ->
                    courseRow(courses[index], wide, stack.rowHeight, id, link)
                }
            }
        }
    }

    private fun courseRow(course: JSONObject, wide: Boolean, height: Int, id: Int, link: String?) =
        views(if (wide) R.layout.widget_course_wide else R.layout.widget_course_small).apply {
            setInt(R.id.widget_row_height, "setHeight", look.dp(height))
            text(R.id.widget_course_name, course.getString("name"))
            val exam = course.optInt("examCount") > 0
            val conflict = course.optInt("conflicts") > 0
            setViewVisibility(R.id.widget_course_badge, if (exam) View.VISIBLE else View.GONE)
            if (exam) text(R.id.widget_course_badge, if (conflict) "⚠ 考试" else "考试")
            text(R.id.widget_course_room, course.getString("room").ifBlank { "地点待定" })
            text(R.id.widget_course_time, "${clock(course.getInt("from"))}–${clock(course.getInt("to"))}")
            val colors = course.getJSONArray("colors")
            // Match the leading stripe in the app's CourseTile.
            courseFill(R.id.widget_course_stripe, R.drawable.widget_pill, colors.getLong(1).toInt(), colors.getLong(3).toInt())
            if (exam) themedColor(R.id.widget_course_badge, "setTextColor", colors.getLong(1).toInt(), colors.getLong(3).toInt())
            open(R.id.widget_row_click, id, link, if (exam) WidgetNavigation.EXAM else WidgetNavigation.COURSE,
                course.getString("id"))
        }

    private fun exams(id: Int, size: WidgetSize, data: WidgetData, link: String?): RemoteViews {
        val first = data.exams.firstOrNull()
        val wide = WidgetSizePolicy.wide(size) && WidgetSizePolicy.tall(size)
        if (!wide) {
            if (first == null) return views(R.layout.widget_exam_empty).apply {
                text(R.id.widget_empty_title, "暂无考试")
                text(R.id.widget_empty_hint, "点击添加考试")
                open(R.id.widget_root, id, link, WidgetNavigation.ADD_EXAM)
            }
            val layout = if (WidgetSizePolicy.tall(size)) R.layout.widget_exam_square else R.layout.widget_exam_small
            return examRow(first, data, layout).apply {
                open(R.id.widget_root, id, link, WidgetNavigation.EXAM, first.getString("id"))
            }
        }
        return views(R.layout.widget_exams_list).apply {
            listInsets()
            open(R.id.widget_header, id, link, WidgetNavigation.EXAMS)
            if (first == null) {
                text(R.id.widget_trail, "")
                empty("暂无考试", "点击添加考试")
                open(R.id.widget_empty, id, link, WidgetNavigation.ADD_EXAM)
            } else {
                val stack = WidgetSizePolicy.stack(WidgetKind.EXAMS, size, look.fontScale, data.exams.size)
                val hidden = data.exams.size - stack.rows
                text(R.id.widget_trail, if (hidden > 0) "还有 $hidden 场" else "")
                rows(stack) { index ->
                    examRow(data.exams[index], data, R.layout.widget_exam_wide, stack.rowHeight).apply {
                        open(R.id.widget_row_click, id, link, WidgetNavigation.EXAM, data.exams[index].getString("id"))
                    }
                }
            }
        }
    }

    private fun examRow(exam: JSONObject, data: WidgetData, layout: Int, height: Int = 0) = views(layout).apply {
        if (height > 0) {
            setInt(R.id.widget_row_height, "setHeight", look.dp(height))
        }
        val status = data.examStatus(exam)
        text(R.id.widget_count, status.label)
        text(R.id.widget_unit, status.unit)
        setViewVisibility(R.id.widget_unit, if (status.unit.isEmpty()) View.GONE else View.VISIBLE)
        val square = layout == R.layout.widget_exam_square
        val numberSize = when {
            status.unit.isEmpty() -> if (square) 27f else 16f
            status.label.length >= 4 -> if (square) 29f else 17f
            status.label.length == 3 -> if (square) 34f else 22f
            square -> 38f
            else -> 28f
        }
        setTextViewTextSize(R.id.widget_count, TypedValue.COMPLEX_UNIT_SP, numberSize)
        colorResource(R.id.widget_count, "setTextColor", if (status.warning) R.color.widget_warning else R.color.widget_brand)
        val start = Instant.ofEpochMilli(exam.getLong("start")).atOffset(campusZone)
        val end = Instant.ofEpochMilli(exam.getLong("end")).atOffset(campusZone)
        val date = start.format(if (layout == R.layout.widget_exam_square) chineseDate else dottedDate)
        val startTime = start.format(time)
        val endDay = if (start.toLocalDate() == end.toLocalDate()) "" else "${end.format(dottedDate)} "
        val whenLabel = if (layout == R.layout.widget_exam_small && start.toLocalDate() != data.today) {
            "$date $startTime"
        } else {
            val prefix = if (layout == R.layout.widget_exam_small) "" else "$date "
            "$prefix$startTime–$endDay${end.format(time)}"
        }
        val conflict = exam.optInt("conflicts") > 0
        text(R.id.widget_exam_name, if (conflict) "⚠ ${exam.getString("name")}" else exam.getString("name"))
        text(R.id.widget_exam_time, whenLabel)
        val room = exam.getString("room").ifBlank { "地点待定" }
        text(R.id.widget_exam_room, if (conflict) "时间冲突 · $room" else room)
    }

    /**
     * Draws [WidgetStack.rows] rows straight into the widget. Launcher-hosted list views are
     * skipped on purpose: several home screens never bind a RemoteViewsService, which left the
     * 4×2 exam card blank even though the data was there.
     */
    private fun RemoteViews.rows(stack: WidgetStack, row: (Int) -> RemoteViews) {
        setViewVisibility(R.id.widget_empty, View.GONE)
        setViewVisibility(R.id.widget_static, View.VISIBLE)
        removeAllViews(R.id.widget_static)
        setViewPadding(R.id.widget_static, 0, look.dp(stack.gap), 0, 0)
        repeat(stack.rows) { addView(R.id.widget_static, row(it)) }
    }

    private fun RemoteViews.listInsets() =
        setViewPadding(R.id.widget_root, look.dp(10), look.dp(8), look.dp(10), look.dp(8))

    private fun week(id: Int, size: WidgetSize, data: WidgetData, selected: Int?, link: String?): RemoteViews =
        views(R.layout.widget_week).apply {
            val term = data.term
            val week = selected?.coerceIn(1, term?.getInt("weeks") ?: 1) ?: data.defaultWeek()
            text(R.id.widget_week_title, if (term == null) "周课表" else "第 $week 周")
            val fits = WidgetSizePolicy.weekFits(size)
            if (term == null || !fits) {
                setViewVisibility(R.id.widget_days, View.GONE)
                setViewVisibility(R.id.widget_week_grid, View.GONE)
                setViewVisibility(R.id.widget_previous, View.GONE)
                setViewVisibility(R.id.widget_next, View.GONE)
                text(R.id.widget_week_range, "")
                val examsAvailable = data.showExams && data.exams.isNotEmpty()
                empty(if (!fits) "请拉高周课表" else "暂无课表",
                    if (!fits) "周课表需要至少 4×5 的空间" else if (examsAvailable) "点击查看考试安排" else "点击打开课表")
                open(R.id.widget_week_reset, id, link, WidgetNavigation.TIMETABLE)
                open(R.id.widget_empty, id, link, if (fits && examsAvailable) WidgetNavigation.EXAMS else WidgetNavigation.TIMETABLE)
                return@apply
            }

            val monday = with(data) { term.monday() }.plusWeeks(week - 1L)
            setViewVisibility(R.id.widget_empty, View.GONE)
            setViewVisibility(R.id.widget_days, View.VISIBLE)
            setViewVisibility(R.id.widget_week_grid, View.VISIBLE)
            setViewVisibility(R.id.widget_previous, View.VISIBLE)
            setViewVisibility(R.id.widget_next, View.VISIBLE)
            text(R.id.widget_week_range, "${monday.format(chineseDate)} – ${monday.plusDays(6).format(chineseDate)}")
            arrow(R.id.widget_previous, id, week > 1, "previous")
            arrow(R.id.widget_next, id, week < term.getInt("weeks"), "next")
            if (id > 0) {
                setContentDescription(R.id.widget_week_reset, "第 $week 周，点击返回当前教学周")
                setOnClickPendingIntent(R.id.widget_week_reset, WidgetNavigation.action(context, id, "current"))
            }

            removeAllViews(R.id.widget_days)
            removeAllViews(R.id.widget_week_grid)
            addView(R.id.widget_days, gridViews(R.layout.widget_week_month).apply { text(R.id.widget_month, "${monday.monthValue}月") })
            val periods = data.timetable!!.getJSONArray("periods")
            addView(R.id.widget_week_grid, gridViews(R.layout.widget_week_periods).apply {
                repeat(12) { index ->
                    addView(R.id.widget_periods, gridViews(R.layout.widget_week_period, R.id.widget_period_border).apply {
                        text(R.id.widget_period_number, (index + 1).toString())
                        text(R.id.widget_period_time, clock(periods.getJSONArray(index).getInt(0)))
                    })
                }
            })
            val estimatedHeight = size.usableHeight - 120
            val columnWidth = (size.width - 48) / 7
            for (day in 1..7) {
                val date = monday.plusDays(day - 1L)
                val today = date == data.today
                val examDay = data.weekExamDay(date)
                val items = examDay?.getJSONArray("items")?.objects() ?: data.courses(week, day)
                addView(R.id.widget_days, weekDay(date, today, examDay?.optBoolean("supplement") == true, id, link))
                addView(R.id.widget_week_grid, weekColumn(items, estimatedHeight, columnWidth, today, id, link, data, date))
            }
        }

    private fun weekDay(date: LocalDate, today: Boolean, supplement: Boolean, id: Int, link: String?) =
        gridViews(R.layout.widget_week_day).apply {
        text(R.id.widget_day_name, if (supplement) "${weekday(date.dayOfWeek.value)}·" else weekday(date.dayOfWeek.value))
        text(R.id.widget_day_number, date.dayOfMonth.toString())
        if (today) {
            highlight()
            colorResource(R.id.widget_day_name, "setTextColor", R.color.widget_brand)
            setInt(R.id.widget_day_number, "setBackgroundResource", R.drawable.widget_date_badge)
            colorResource(R.id.widget_day_number, "setTextColor", R.color.widget_on_brand)
        }
        setContentDescription(R.id.widget_column, "${date.format(chineseDate)} ${weekday(date.dayOfWeek.value)}" +
            (if (today) "，今天" else "") + (if (supplement) "，有补充考试时段" else "") + "，点击查看日程")
        open(R.id.widget_column, id, link, WidgetNavigation.DAY, date.toString())
    }

    private fun weekColumn(
        courses: List<JSONObject>, estimatedHeight: Int, width: Int, today: Boolean, id: Int, link: String?,
        data: WidgetData, date: LocalDate
    ) =
        gridViews(R.layout.widget_week_column).apply {
            if (today) highlight()
            repeat(12) { addView(R.id.widget_periods, gridViews(R.layout.widget_week_cell, R.id.widget_period_border)) }
            for (block in placeBlocks(courses)) {
                val course = block.course
                val left = width * block.lane / block.lanes + 1
                val right = width - width * (block.lane + 1) / block.lanes + 1
                val end = course.gridEnd()
                val span = end - course.gridStart()
                val examCount = course.optInt("examCount")
                val conflict = course.optInt("conflicts") > 0 || examCount > 1
                val palette = if (examCount > 0) {
                    data.examColors(data.now.toEpochMilli() >= course.getLong("examEnd")) ?: continue
                } else course.getJSONArray("colors")
                addView(R.id.widget_courses, views(R.layout.widget_week_course).apply {
                    // The launcher may measure a different height than it reported. The outer
                    // layout ends at end/12 of the real grid, the bottom-aligned card fills
                    // span/end of that space. This also works for fractional exam periods.
                    setFloat(R.id.widget_course_end, "setWeightSum", (12 / end).toFloat())
                    setFloat(R.id.widget_course_span, "setWeightSum", (end / span).toFloat())
                    setViewPadding(R.id.widget_course_position, look.dp(left), look.dp(1), look.dp(right), look.dp(1))
                    val courseStyle = if (examCount == 0) style else WidgetStyle()
                    courseFill(R.id.widget_course_background, courseStyle.courseShape,
                        palette.getLong(0).toInt(), palette.getLong(2).toInt())
                    for (view in listOf(R.id.widget_course_name, R.id.widget_course_room)) {
                        themedColor(view, "setTextColor", palette.getLong(1).toInt(), palette.getLong(3).toInt())
                    }
                    val subject = course.getString("name")
                    val name = when {
                        examCount > 1 -> "⚠ ${examCount}场考试 $subject"
                        conflict -> "⚠ 考试 $subject"
                        examCount == 1 -> "考试 $subject"
                        else -> subject
                    }
                    val room = course.getString("room")
                    val contentWidth = look.dp(width) - look.dp(left) - look.dp(right) - 2 * look.dp(1)
                    val contentHeight = (look.dp(estimatedHeight) * span / 12).roundToInt() - look.dp(5)
                    courseText(courseStyle, name, room, contentWidth, contentHeight)
                    setContentDescription(R.id.widget_week_course_click, listOf(name, room,
                        "${clock(course.getInt("from"))}–${clock(course.getInt("to"))}").filter { it.isNotBlank() }.joinToString("，"))
                    if (examCount > 0) open(R.id.widget_week_course_click, id, link, WidgetNavigation.DAY, date.toString())
                    else open(R.id.widget_week_course_click, id, link, WidgetNavigation.COURSE, course.getString("id"))
                })
            }
        }

    private fun RemoteViews.courseText(
        format: WidgetStyle, name: String, room: String, contentWidth: Int, contentHeight: Int
    ) {
        if (format.centerVertically) {
            setInt(R.id.widget_course_text, "setGravity", Gravity.CENTER_VERTICAL)
            val inset = look.dp(1)
            setViewPadding(R.id.widget_course_text, inset, inset, inset, inset)
        }
        // Use a paragraph span so even older launchers center wrapped lines.
        fun aligned(value: String): CharSequence =
            if (!format.centerHorizontally || value.isEmpty()) value
            else SpannableString(value).apply {
                setSpan(AlignmentSpan.Standard(Layout.Alignment.ALIGN_CENTER), 0, length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        var nameSize = format.courseSp ?: 10f
        val roomSize = format.courseSp ?: 9f
        var subjectText = measureBlockText(name, nameSize, true, contentWidth)
        // At the minimum widget height a one-period class can be shorter than
        // a single large-font line. Keep the grid fixed and fit the title first.
        while (nameSize > 8f && subjectText.getLineBottom(0) > contentHeight) {
            nameSize = (nameSize - 1f).coerceAtLeast(8f)
            subjectText = measureBlockText(name, nameSize, true, contentWidth)
        }
        val roomText = room.takeIf { it.isNotBlank() }?.let { measureBlockText(it, roomSize, false, contentWidth) }
        val reservedRoomHeight = roomText?.getLineBottom(0) ?: 0
        val nameLines = fullLines(subjectText, contentHeight - reservedRoomHeight)
            .takeIf { it > 0 } ?: fullLines(subjectText, contentHeight)
        val roomLines = if (nameLines == 0 || roomText == null) 0
            else fullLines(roomText, contentHeight - subjectText.getLineBottom(nameLines - 1))
        fun field(view: Int, value: String, sp: Float, lines: Int) {
            if (lines == 0) {
                setViewVisibility(view, View.GONE)
                return
            }
            setTextViewTextSize(view, TypedValue.COMPLEX_UNIT_SP, sp)
            setInt(view, "setMaxLines", lines)
            text(view, aligned(value))
        }
        field(R.id.widget_course_name, name, nameSize, nameLines)
        field(R.id.widget_course_room, room, roomSize, roomLines)
    }

    private fun measureBlockText(value: String, sp: Float, bold: Boolean, width: Int): StaticLayout {
        val paint = TextPaint(TextPaint.ANTI_ALIAS_FLAG).apply {
            textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, context.resources.displayMetrics)
            typeface = Typeface.create("sans-serif", if (bold) Typeface.BOLD else Typeface.NORMAL)
        }
        return StaticLayout.Builder.obtain(value, 0, value.length, paint, width.coerceAtLeast(1))
            .setIncludePad(false)
            .setBreakStrategy(Layout.BREAK_STRATEGY_SIMPLE)
            .build()
    }

    private fun fullLines(layout: StaticLayout, height: Int): Int =
        (0 until minOf(layout.lineCount, 3)).count { layout.getLineBottom(it) <= height }

    private fun RemoteViews.highlight() = colorResource(R.id.widget_column, "setBackgroundColor", R.color.widget_highlight)

    // Send a separate tinted drawable for each item. Launchers can reuse the same
    // image resource across rows, losing the individual ImageView color filters.
    private fun RemoteViews.courseFill(view: Int, shape: Int, light: Int, dark: Int) {
        fun tinted(color: Int) = Icon.createWithResource(context, shape).setTint(color)
        if (Build.VERSION.SDK_INT >= 31) setIcon(view, "setImageIcon", tinted(light), tinted(dark))
        else setImageViewIcon(view, tinted(if (look.dark) dark else light))
    }

    private fun RemoteViews.themedColor(view: Int, method: String, light: Int, dark: Int) {
        if (Build.VERSION.SDK_INT >= 31) setColorInt(view, method, light, dark)
        else setInt(view, method, if (look.dark) dark else light)
    }

    private fun RemoteViews.colorResource(view: Int, method: String, resource: Int) {
        if (Build.VERSION.SDK_INT >= 31) setColor(view, method, resource)
        else setInt(view, method, look.color(resource))
    }

    private fun RemoteViews.arrow(view: Int, id: Int, enabled: Boolean, action: String) {
        setInt(view, "setImageAlpha", if (enabled) 255 else 80)
        if (enabled && id > 0) setOnClickPendingIntent(view, WidgetNavigation.action(context, id, action))
        else setOnClickPendingIntent(view, null)
    }

    private fun RemoteViews.empty(title: String, hint: String) {
        setViewVisibility(R.id.widget_empty, View.VISIBLE)
        setViewVisibility(R.id.widget_static, View.GONE)
        text(R.id.widget_empty_title, title)
        text(R.id.widget_empty_hint, hint)
    }

    private fun RemoteViews.todayStatus(title: String, hint: String, icon: Int) {
        empty(title, hint)
        setImageViewResource(R.id.widget_today_status_icon, icon)
        setViewVisibility(R.id.widget_today_status_icon, if (icon == 0) View.GONE else View.VISIBLE)
    }

    private fun RemoteViews.text(view: Int, value: CharSequence) = setTextViewText(view, value)

    private fun RemoteViews.open(view: Int, id: Int, link: String?, target: String, course: String? = null) {
        if (id > 0) setOnClickPendingIntent(view, WidgetNavigation.open(context, id, link, target, course))
    }

    private fun weekday(day: Int) = "周${"一二三四五六日"[day - 1]}"

    companion object {
        private val time = DateTimeFormatter.ofPattern("HH:mm", Locale.ROOT)
        private val dottedDate = DateTimeFormatter.ofPattern("MM.dd", Locale.ROOT)
        private val chineseDate = DateTimeFormatter.ofPattern("M月d日", Locale.CHINA)
        private fun clock(minute: Int) = "%02d:%02d".format(Locale.ROOT, minute / 60, minute % 60)
    }
}

internal data class CourseBlock(val course: JSONObject, val lane: Int, val lanes: Int)

private fun JSONObject.gridStart() = optDouble("gridFrom", optInt("first").toDouble())
private fun JSONObject.gridEnd() = optDouble("gridTo", optInt("last").toDouble())

internal fun placeBlocks(courses: List<JSONObject>): List<CourseBlock> {
    val result = mutableListOf<CourseBlock>()
    val group = mutableListOf<Pair<JSONObject, Int>>()
    val ends = mutableListOf<Double>()
    fun flush() {
        group.forEach { (course, lane) -> result.add(CourseBlock(course, lane, ends.size)) }
        group.clear()
        ends.clear()
    }
    for (course in courses.sortedBy { it.gridStart() }) {
        val first = course.gridStart()
        if (ends.all { it <= first }) flush()
        val lane = ends.indexOfFirst { it <= first }.let { if (it < 0) ends.size else it }
        val end = course.gridEnd()
        if (lane == ends.size) ends.add(end) else ends[lane] = end
        group.add(course to lane)
    }
    flush()
    return result
}
