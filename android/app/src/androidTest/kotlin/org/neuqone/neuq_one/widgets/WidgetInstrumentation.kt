package org.neuqone.neuq_one.widgets

import android.app.Activity
import android.app.Instrumentation
import android.appwidget.AppWidgetHost
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.net.Uri
import android.os.Bundle
import android.os.Parcel
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.RemoteViews
import android.widget.TextView
import org.json.JSONArray
import org.json.JSONObject
import org.neuqone.neuq_one.R
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.time.Instant
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.io.path.createTempDirectory
import kotlin.math.abs

class WidgetInstrumentation : Instrumentation() {
    private var assertHost = false
    private var styleCheckpoint: String? = null

    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        assertHost = arguments?.getString("host") == "true"
        styleCheckpoint = arguments?.getString("styleCheckpoint")
        start()
    }

    override fun onStart() {
        val outcome = runCatching {
            snapshotLifecycle()
            timetableAndClock()
            legacyCardCleanup()
            todayCourseBoundaries()
            fusedSchedule()
            instanceOptions()
            providerRegistration()
            rendererPreviews()
            launcherCourseLayout()
            appearanceAndRestart()
            serialQueue()
            if (assertHost) hostBinding()
        }
        val report = Bundle().apply {
            putString("stream", outcome.fold(
                { "\nWidget checks passed (snapshot, timetable, exam and course clocks, sizing, launcher registration, Light/Dark RemoteViews, appearance, queue${if (assertHost) " and host binding" else ""}).\n" },
                { error -> StringWriter().apply { error.printStackTrace(PrintWriter(this)) }.toString() }
            ))
        }
        finish(if (outcome.isSuccess) Activity.RESULT_OK else Activity.RESULT_CANCELED, report)
    }

    private fun snapshotLifecycle() = withTempStore { directory ->
        val first = WidgetSnapshotStore(directory)
        val owner = "a".repeat(64)
        val lease = first.confirm(owner)
        check(first.update(lease, "timetable", timetable.toString()))
        check(!first.update(lease, "timetable", timetable.toString()))
        check(runCatching { first.update(lease, "timetable", "{}") }.isFailure)
        check(first.snapshot()!!.has("timetable"))
        File(directory, "widget-snapshot.json.new").writeText("{")
        check(WidgetSnapshotStore(directory).snapshot()!!.has("timetable"))
        first.suspendVerification()
        check(first.snapshot() == null && WidgetSnapshotStore(directory).snapshot() == null)
        check(!first.update(lease, "exams", exams.toString()))
        val restored = first.confirm(owner)
        check(lease != restored && first.snapshot()!!.has("timetable"))
        val other = first.confirm("b".repeat(64))
        check(!first.snapshot()!!.has("timetable"))
        check(!first.update(restored, "exams", exams.toString()))
        check(first.update(other, "exams", exams.toString()))
        first.clear()
        check(first.snapshot() == null && WidgetSnapshotStore(directory).snapshot() == null)
        check(!first.update(other, "exams", exams.toString()))
    }

    private fun timetableAndClock() {
        val data = WidgetData(sample, now)
        check(data.today.toString() == "2026-11-30")
        check(data.currentWeek() == 14)
        check(data.courses(14, 1).map { it.getString("id") } == listOf("a", "b", "c", "d"))
        check(data.courses(13, 1).none { it.getString("id") == "b" })
        check(data.courses(14, 7).single().getInt("last") == 8)
        check(data.courses(14, 2).isEmpty())
        check(data.courses(1, 1).isEmpty())
        check(WidgetData(sample, Instant.parse("2026-08-30T16:00:00Z")).currentWeek() == null)
        check(WidgetData(sample, Instant.parse("2027-01-31T16:00:00Z")).currentWeek() == null)
        check(data.timetable!!.getJSONArray("periods").getJSONArray(11).getInt(0) == 1275)
        check(data.examStatus(data.exams.first()) == ExamStatus("3", "天"))
        val exam = data.exams.first()
        val examStart = Instant.ofEpochMilli(exam.getLong("start"))
        val examEnd = Instant.ofEpochMilli(exam.getLong("end"))
        check(WidgetData(sample, examStart.minusSeconds(86_400)).examStatus(exam).label == "明天")
        val before = WidgetData(sample, examStart.minusSeconds(60))
        check(before.examStatus(exam) == ExamStatus("今天", warning = true))
        check(before.nextUpdate(includeToday = false, includeExams = true) == examStart.toEpochMilli())
        val running = WidgetData(sample, examStart)
        check(running.examStatus(exam).label == "进行中")
        check(running.nextUpdate(includeToday = false, includeExams = true) == examEnd.toEpochMilli())
        check(WidgetData(sample, examEnd).exams.none { it.getString("id") == exam.getString("id") })
        val nextDay = WidgetData(sample, Instant.parse("2026-11-30T16:00:00Z"))
        check(nextDay.today.toString() == "2026-12-01" && nextDay.courses(14, 2).isEmpty())
    }

    private fun legacyCardCleanup() = withTempStore { folder ->
        val store = WidgetSnapshotStore(folder)
        val lease = store.confirm("c".repeat(64))
        check(store.update(lease, "timetable", timetable.toString()))
        check(store.update(lease, "exams", exams.toString()))
        val file = File(folder, "widget-snapshot.json")
        file.writeText(JSONObject(file.readText()).put("card", JSONObject().put("cents", 5340)).toString())
        val migrated = WidgetSnapshotStore(folder)
        check(migrated.snapshot()?.has("timetable") == true && migrated.snapshot()?.has("exams") == true)
        check(!JSONObject(file.readText()).has("card"))
        check(runCatching { migrated.update(lease, "card", "{}") }.isFailure)
    }

    private fun todayCourseBoundaries() {
        // 10:00: the 08:00–09:35 course is over, so it leaves the widget and the next refresh
        // waits for the 11:40 end of the course after it.
        val morning = WidgetData(sample, now)
        check(morning.todayCourses.map { it.getString("id") } == listOf("b", "c", "d"))
        check(!morning.todayCoursesEnded)
        check(morning.nextUpdate(includeToday = true, includeExams = false) == Instant.parse("2026-11-30T03:40:00Z").toEpochMilli())
        val before = WidgetData(sample, lastCourseEnd.minusSeconds(1))
        check(before.todayCourses.map { it.getString("id") } == listOf("d") && !before.todayCoursesEnded)
        check(before.nextUpdate(includeToday = true, includeExams = true) == lastCourseEnd.toEpochMilli())
        val finished = WidgetData(sample, lastCourseEnd)
        check(finished.todayCoursesEnded && finished.todayCourses.isEmpty())
        val midnight = Instant.parse("2026-11-30T16:00:00Z")
        check(finished.nextUpdate(includeToday = true, includeExams = false) == midnight.toEpochMilli())
        val dayOff = WidgetData(sample, midnight)
        check(dayOff.todayCourses.isEmpty() && !dayOff.todayCoursesEnded)
        check(WidgetData(null, now).todayCourses.isEmpty())
    }

    private fun fusedSchedule() = withTempStore { directory ->
        val store = WidgetSnapshotStore(directory)
        val lease = store.confirm("e".repeat(64))
        val start = "2026-11-30T00:00:00Z"
        val end = "2026-11-30T01:40:00Z"
        val merged = exam("same-day", "考试样例", "考场 A", start, end)
            .put("conflicts", 1)
            .put("covered", JSONObject().put("2026-11-30", JSONArray(listOf("a"))))
        val colors = JSONArray(listOf(0xfffbe2df, 0xffa52d28, 0xff783934, 0xffffdad4))
        val finished = JSONArray(listOf(0xfff2e9e7, 0xff78605c, 0xff493c3b, 0xffe1c8c4))
        val examSection = JSONObject().put("items", JSONArray(listOf(merged)))
            .put("showOnTimetable", true).put("colors", colors).put("finishedColors", finished)
        val table = JSONObject(timetable.toString())
        table.getJSONArray("terms").getJSONObject(0).put("examDays",
            JSONObject().put("2026-11-30", JSONObject()
                .put("items", JSONArray(listOf(JSONObject(merged.toString())
                    .put("from", 480).put("to", 580).put("gridFrom", 0).put("gridTo", 2)
                    .put("examCount", 1).put("examEnd", Instant.parse(end).toEpochMilli()))))
                .put("supplement", true)))
        check(runCatching {
            store.updateAll(lease, mapOf("timetable" to table.toString(), "exams" to "{}"))
        }.isFailure)
        check(!store.snapshot()!!.has("timetable"))
        check(store.updateAll(lease, mapOf("timetable" to table.toString(), "exams" to examSection.toString())))
        val during = WidgetData(store.snapshot(), Instant.parse(start))
        check(during.todayCourses.map { it.getString("id") } == listOf("same-day", "b", "c", "d"))
        check(during.weekExamDay(during.today)?.optBoolean("supplement") == true)
        check(during.hasExam("same-day"))
        check(during.nextUpdate(includeToday = true, includeExams = false) == Instant.parse(end).toEpochMilli())
        val examOnly = WidgetData(JSONObject().put("exams", examSection), Instant.parse(start))
        check(!examOnly.timetableReady && examOnly.todayCourses.size == 1 && !examOnly.todayCoursesEnded)
        check(WidgetData(JSONObject().put("exams", examSection), Instant.parse(end)).todayCoursesEnded)
        check(store.update(lease, "exams", examSection.put("showOnTimetable", false).toString()))
        val disabled = WidgetData(store.snapshot(), Instant.parse(start))
        check(disabled.todayCourses.first().getString("id") == "a")
        check(disabled.weekExamDay(disabled.today) == null && disabled.exams.size == 1)

        val context = targetContext
        for (size in listOf(WidgetSize(150, 152), WidgetSize(304, 152))) {
            val views = WidgetRenderer(context).render(WidgetKind.TODAY, 0, size, during, null, null)
            runOnMainSync {
                val view = views.apply(context, FrameLayout(context))
                check(view.findViewById<TextView>(R.id.widget_course_badge).text == "⚠ 考试")
                val image = WidgetPreview.draw(context, views, size)
                check(image.width > 0 && image.height > 0)
                image.recycle()
            }
        }
        for (size in listOf(WidgetSize(304, 380), WidgetSize(304, 456))) {
            val views = WidgetRenderer(context).render(WidgetKind.WEEK, 0, size, during, null, null)
            runOnMainSync {
                val view = views.apply(context, FrameLayout(context))
                check(view.findViewById<TextView>(R.id.widget_day_name).text == "周一·")
                val image = WidgetPreview.draw(context, views, size)
                check(image.width > 0 && image.height > 0)
                image.recycle()
            }
        }
    }

    private fun instanceOptions() {
        val two = WidgetSize(150, 152)
        val four = WidgetSize(304, 152)
        // Rows keep their content height and share the leftover space as equal gaps.
        check(WidgetSizePolicy.stack(WidgetKind.TODAY, two, 1f, 4) == WidgetStack(2, 53, 8))
        check(WidgetSizePolicy.stack(WidgetKind.TODAY, four, 1f, 4) == WidgetStack(3, 36, 5))
        check(WidgetSizePolicy.stack(WidgetKind.EXAMS, four, 1f, 3) == WidgetStack(2, 53, 8))
        check(WidgetSizePolicy.stack(WidgetKind.TODAY, WidgetSize(140, 126), 1.4f, 4).rows == 1)
        // A 411dp-wide home screen reports these sizes for the reported 2×2 and 4×2 cells.
        check(WidgetSizePolicy.stack(WidgetKind.TODAY, WidgetSize(160, 178), 1f, 2) == WidgetStack(2, 61, 16))
        check(WidgetSizePolicy.stack(WidgetKind.TODAY, WidgetSize(353, 178), 1f, 3) == WidgetStack(3, 43, 12))
        check(WidgetSizePolicy.stack(WidgetKind.EXAMS, WidgetSize(353, 178), 1f, 5) == WidgetStack(2, 61, 16))
        // Fewer rows than the height allows: the gap stops at MAX_ROW_GAP instead of spreading.
        check(WidgetSizePolicy.stack(WidgetKind.TODAY, WidgetSize(353, 178), 1f, 2) == WidgetStack(2, 47, 16))
        check(!WidgetSizePolicy.weekFits(WidgetSize(304, 320)))
        check(WidgetSizePolicy.weekFits(WidgetSize(304, 380)))
        val legacy = Bundle().apply {
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 150)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 304)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 72)
            putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 152)
        }
        check(WidgetSizePolicy.choices(legacy, WidgetKind.TODAY.defaultSize) == listOf(two, WidgetSize(304, 72)))
        if (android.os.Build.VERSION.SDK_INT >= 31) {
            legacy.putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, arrayListOf(SizeF(304f, 152f)))
            check(WidgetSizePolicy.choices(legacy, WidgetKind.TODAY.defaultSize) == listOf(four))
        }
        val configs = WidgetConfigStore(targetContext)
        val a = 820_001
        val b = 820_002
        try {
            configs.select(a, "term", 9)
            configs.select(b, "term", 3)
            configs.resize(a, two)
            configs.resize(b, four)
            check(configs.week(a, "term") == 9 && configs.week(b, "term") == 3)
            check(configs.week(a, "new") == null)
            configs.delete(a)
            check(configs.size(a) == null && configs.week(a, "term") == null)
            check(configs.size(b) == four && configs.week(b, "term") == 3)
        } finally {
            configs.delete(a)
            configs.delete(b)
        }
    }

    private fun providerRegistration() {
        val manager = AppWidgetManager.getInstance(targetContext)
        val providers = manager.installedProviders.filter { it.provider.packageName == targetContext.packageName }
        check(providers.map { it.provider }.toSet() == WidgetKind.entries.map { WidgetUpdateManager.component(targetContext, it) }.toSet())
    }

    private fun rendererPreviews() {
        val output = File(targetContext.filesDir, "widget-test-previews").apply { mkdirs() }
        val configurations = listOf("light" to Configuration.UI_MODE_NIGHT_NO, "dark" to Configuration.UI_MODE_NIGHT_YES)
        val layouts = listOf(
            Triple("today-2x2", WidgetKind.TODAY, WidgetSize(150, 152)),
            Triple("today-4x2", WidgetKind.TODAY, WidgetSize(304, 152)),
            Triple("today-2x2-tall", WidgetKind.TODAY, WidgetSize(160, 178)),
            Triple("today-4x2-tall", WidgetKind.TODAY, WidgetSize(353, 178)),
            Triple("week-4x5", WidgetKind.WEEK, WidgetSize(304, 380)),
            Triple("week-4x6", WidgetKind.WEEK, WidgetSize(304, 456)),
            Triple("exams-2x1", WidgetKind.EXAMS, WidgetSize(150, 72)),
            Triple("exams-2x2", WidgetKind.EXAMS, WidgetSize(150, 152)),
            Triple("exams-4x2", WidgetKind.EXAMS, WidgetSize(304, 152)),
            Triple("exams-4x2-tall", WidgetKind.EXAMS, WidgetSize(353, 178)),
            Triple("today-two-4x2-tall", WidgetKind.TODAY, WidgetSize(353, 178)),
            Triple("today-two-2x2-tall", WidgetKind.TODAY, WidgetSize(160, 178)),
            Triple("today-free-2x2", WidgetKind.TODAY, WidgetSize(150, 152)),
            Triple("today-free-4x2", WidgetKind.TODAY, WidgetSize(304, 152)),
            Triple("today-done-2x2", WidgetKind.TODAY, WidgetSize(150, 152)),
            Triple("today-done-4x2", WidgetKind.TODAY, WidgetSize(304, 152))
        )
        for ((theme, mode) in configurations) {
            val context = targetContext.createConfigurationContext(Configuration(targetContext.resources.configuration).apply {
                uiMode = uiMode and Configuration.UI_MODE_NIGHT_MASK.inv() or mode
                fontScale = 1f
            })
            for ((label, kind, size) in layouts) {
                val instant = when {
                    label.startsWith("today-free") -> Instant.parse("2026-12-01T02:00:00Z")
                    label.startsWith("today-done") -> lastCourseEnd
                    else -> now
                }
                val data = WidgetData(if (label.startsWith("today-two")) twoCourseToday else sample, instant)
                val views = WidgetRenderer(context, WidgetStyle()).render(kind, 0, size, data, null, null)
                var bitmap: Bitmap? = null
                var error: Throwable? = null
                runOnMainSync {
                    runCatching {
                        val expected = when {
                            label.startsWith("today-free") -> "今日无课" to "好好享受今天"
                            label.startsWith("today-done") -> "今日日程已结束" to "今天辛苦了"
                            else -> null
                        }
                        if (expected != null) {
                            val view = views.apply(context, FrameLayout(context))
                            check(view.findViewById<TextView>(R.id.widget_empty_title).text == expected.first)
                            check(view.findViewById<TextView>(R.id.widget_empty_hint).text == expected.second)
                            check(view.findViewById<View>(R.id.widget_today_status_icon).visibility == View.VISIBLE)
                            check(view.findViewById<View>(R.id.widget_static).visibility == View.GONE)
                        }
                        WidgetPreview.draw(context, views, size)
                    }
                        .onSuccess { bitmap = it }.onFailure { error = it }
                }
                error?.let { throw IllegalStateException("$theme/$label", it) }
                val image = checkNotNull(bitmap)
                try {
                    val pixel = image.getPixel(image.width / 2, image.height / 2)
                    check(image.getPixel(image.width / 2, 4) == context.getColor(R.color.widget_surface))
                    check(Color.alpha(pixel) == 255)
                    File(output, "$theme-$label.png").outputStream().use { check(image.compress(Bitmap.CompressFormat.PNG, 100, it)) }
                } finally {
                    image.recycle()
                }
            }
        }
    }

    private fun launcherCourseLayout() {
        val courses = listOf(
            course("first", "课程甲", "教学楼", 3, 3, 4, 1),
            course("second", "课程乙", "实验楼", 3, 5, 8, 3),
            course("last", "课程甲", "教学楼", 4, 11, 12, 1),
            course("other", "课程丙", "实验楼", 5, 5, 6, 2)
        )
        val snapshot = JSONObject(sample.toString()).apply {
            getJSONObject("timetable").getJSONArray("terms").getJSONObject(0).put("courses", JSONArray(courses))
        }
        val data = WidgetData(snapshot, Instant.parse("2026-12-02T01:00:00Z"))
        for (dark in listOf(false, true)) {
            val context = targetContext.createConfigurationContext(Configuration(targetContext.resources.configuration).apply {
                val mode = if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
                uiMode = uiMode and Configuration.UI_MODE_NIGHT_MASK.inv() or mode
            })
            val color = if (dark) 2 else 0
            val renderer = WidgetRenderer(context, WidgetStyle())
            val week = renderer.render(WidgetKind.WEEK, 0, WidgetSize(304, 456), data, null, null)
            // A launcher can measure the same RemoteViews taller or shorter than its reported size.
            for (height in listOf(456, 560, 660, 380)) {
                checkHosted(context, week, WidgetSize(353, height)) { host ->
                    val grid = host.findViewById<ViewGroup>(R.id.widget_week_grid)
                    val periods = grid.getChildAt(0).findViewById<ViewGroup>(R.id.widget_periods)
                    val gap = WidgetAppearance(context).dp(1)
                    val bottoms = mutableMapOf<Int, Int>()
                    for (course in courses) {
                        val day = course.getInt("day")
                        val blocks = grid.getChildAt(day).findViewById<ViewGroup>(R.id.widget_courses)
                        val block = (0 until blocks.childCount).map { blocks.getChildAt(it) }.single {
                            it.findViewById<TextView>(R.id.widget_course_name).text == course.getString("name")
                        }
                        val card = block.findViewById<View>(R.id.widget_week_course_click)
                        val bounds = Rect(0, 0, card.width, card.height)
                        grid.offsetDescendantRectToMyCoords(card, bounds)
                        val start = periods.getChildAt(course.getInt("first")).top
                        val end = periods.getChildAt(course.getInt("last") - 1).bottom
                        // Weighted rows can differ by a few pixels from a single proportional span.
                        check(abs(bounds.top - start - gap) <= 3 && abs(bounds.bottom - end + gap) <= 3) {
                            "height=$height, expected $start..$end with insets, got ${bounds.top}..${bounds.bottom}"
                        }
                        val previous = bottoms.put(day, bounds.bottom)
                        check(previous == null || bounds.top > previous) { "Adjacent courses touch at height=$height" }
                        val fill = card.findViewById<View>(R.id.widget_course_background)
                        checkFill(fill, course.getJSONArray("colors").getLong(color).toInt())
                    }
                    if (height == 560 && !dark) saveHostedPreview(host, "resized-week")
                }
            }
            for (width in listOf(150, 304)) {
                val size = WidgetSize(width, 152)
                val today = renderer.render(WidgetKind.TODAY, 0, size, data, null, null)
                checkHosted(context, today, size) { host ->
                    val rows = host.findViewById<ViewGroup>(R.id.widget_static)
                    check(rows.childCount == 2)
                    data.todayCourses.forEachIndexed { index, course ->
                        val stripe = rows.getChildAt(index).findViewById<View>(R.id.widget_course_stripe)
                        checkFill(stripe, course.getJSONArray("colors").getLong(color + 1).toInt())
                    }
                    if (width == 304 && !dark) saveHostedPreview(host, "matching-today")
                }
            }
        }
    }

    private fun appearanceAndRestart() = withTempStore { folder ->
        // Exercise persisted settings in a test-only namespace, including across adb reboot.
        val context = object : ContextWrapper(targetContext) {
            override fun getSharedPreferences(name: String, mode: Int) =
                super.getSharedPreferences("test-$name", mode)
        }
        val store = WidgetStyleStore(context)
        val custom = WidgetStyle.from(mapOf(
            "cornerRadius" to 20, "fontSize" to 22,
            "centerHorizontally" to true, "centerVertically" to true, "showGridLines" to false
        ))
        check(custom.courseSp == 13f && custom.courseShape == R.drawable.widget_course_radius_10)
        check(WidgetStyle(fontSize = 8).courseSp == 8f)
        check(WidgetStyle(cornerRadius = 0).courseShape == R.drawable.widget_course_radius_0)
        check(WidgetStyle.from(mapOf("fontSize" to 27, "cornerRadius" to -1)) == WidgetStyle())
        if (styleCheckpoint == "read") check(store.read() == custom)
        store.update(WidgetStyle())
        check(store.update(custom) && !store.update(custom))
        // A saved theme flag from an older build must not change the widget.
        check(context.getSharedPreferences("desktop-widget-appearance", Context.MODE_PRIVATE)
            .edit().putBoolean("glass", true).commit())
        check(!store.update(custom))
        val snapshot = WidgetSnapshotStore(folder)
        val lease = snapshot.confirm("c".repeat(64))
        snapshot.update(lease, "timetable", timetable.toString())
        snapshot.confirm("b".repeat(64))
        WidgetConfigStore(context).resetSelections()
        check(snapshot.snapshot()?.has("timetable") == false)
        snapshot.clear()
        check(WidgetStyleStore(context).read() == custom)

        val size = WidgetSize(304, 456)
        val data = WidgetData(sample, now)
        val views = WidgetRenderer(context).render(WidgetKind.WEEK, 0, size, data, null, null)
        val classic = WidgetRenderer(context, WidgetStyle()).render(WidgetKind.WEEK, 0, size, data, null, null)
        for (height in listOf(380, 560)) {
            val measured = WidgetSize(353, height)
            var cardHeight = 0
            checkHosted(context, views, measured) { host ->
                val grid = host.findViewById<ViewGroup>(R.id.widget_week_grid)
                val day = grid.getChildAt(1)
                check(day.findViewById<View>(R.id.widget_column_border).visibility == View.INVISIBLE)
                check(day.findViewById<View>(R.id.widget_period_border).visibility == View.INVISIBLE)
                check(host.findViewById<View>(R.id.widget_days)
                    .findViewById<View>(R.id.widget_column_border).visibility == View.INVISIBLE)
                val card = day.findViewById<ViewGroup>(R.id.widget_week_course_click)
                cardHeight = card.height
                val name = card.findViewById<TextView>(R.id.widget_course_name)
                check(name.visibility == View.VISIBLE && name.lineCount > 0)
                val expected = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 13f, context.resources.displayMetrics)
                check(abs(name.textSize - expected) <= 1f)
                val text = card.findViewById<ViewGroup>(R.id.widget_course_text)
                val bottom = (0 until text.childCount).map { text.getChildAt(it) }
                    .last { it.visibility == View.VISIBLE }.bottom
                check(abs(name.top - (text.height - bottom)) <= 1)
                check(abs(name.layout.getLineLeft(0) + name.layout.getLineRight(0) - name.width) <= 2)
                val fill = card.findViewById<ImageView>(R.id.widget_course_background)
                check(fill.imageAlpha == 255)
                if (height == 560) saveHostedPreview(host, "customized-week")
            }
            checkHosted(context, classic, measured) { host ->
                check(host.findViewById<View>(R.id.widget_week_course_click).height == cardHeight)
                check(host.findViewById<View>(R.id.widget_period_border).visibility == View.VISIBLE)
            }
        }
        val small = WidgetSize(238, 350)
        val onePeriod = JSONObject(sample.toString()).apply {
            getJSONObject("timetable").getJSONArray("terms").getJSONObject(0).put("courses",
                JSONArray(listOf(course("short", "计算机科学与技术导论", "实验楼 201", 1, 1, 1, 1))))
        }
        val shortViews = WidgetRenderer(context).render(WidgetKind.WEEK, 0, small,
            WidgetData(onePeriod, now), null, null)
        checkHosted(context, shortViews, small) { host ->
            val name = host.findViewById<TextView>(R.id.widget_course_name)
            check(name.visibility == View.VISIBLE && name.lineCount == 1)
            check(name.layout.getLineBottom(0) <= name.height)
            check(host.findViewById<View>(R.id.widget_course_room).visibility == View.GONE)
        }
        if (styleCheckpoint != "write") {
            store.update(WidgetStyle())
            check(WidgetStyleStore(context).read() == WidgetStyle())
        }
    }

    private fun checkHosted(context: Context, views: RemoteViews, size: WidgetSize, verify: (ViewGroup) -> Unit) {
        val parcel = Parcel.obtain()
        val delivered = try {
            views.writeToParcel(parcel, 0)
            parcel.setDataPosition(0)
            RemoteViews.CREATOR.createFromParcel(parcel)
        } finally {
            parcel.recycle()
        }
        var error: Throwable? = null
        runOnMainSync {
            runCatching {
                val host = FrameLayout(context)
                val view = delivered.apply(context, host)
                host.addView(view)
                delivered.reapply(context, view)
                val look = WidgetAppearance(context)
                fun exact(dp: Int) = View.MeasureSpec.makeMeasureSpec(look.dp(dp), View.MeasureSpec.EXACTLY)
                host.measure(exact(size.width), exact(size.height))
                host.layout(0, 0, host.measuredWidth, host.measuredHeight)
                verify(host)
            }.onFailure { error = it }
        }
        error?.let { throw it }
    }

    private fun saveHostedPreview(host: View, name: String) = withImage(host) { image ->
        File(targetContext.filesDir, "widget-test-previews/$name.png").outputStream().use {
            check(image.compress(Bitmap.CompressFormat.PNG, 100, it))
        }
    }

    private fun checkFill(view: View, expected: Int) = withImage(view) { image ->
        val actual = image.getPixel(image.width / 2, image.height / 2)
        check(actual == expected) { "Expected ${expected.toUInt().toString(16)}, got ${actual.toUInt().toString(16)}" }
    }

    private fun withImage(view: View, checkImage: (Bitmap) -> Unit) {
        val image = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
        try {
            view.draw(Canvas(image))
            checkImage(image)
        } finally {
            image.recycle()
        }
    }

    private fun serialQueue() {
        val entered = CountDownLatch(1)
        val release = CountDownLatch(1)
        WidgetUpdateManager.submit {
            entered.countDown()
            release.await(4, TimeUnit.SECONDS)
        }
        check(entered.await(1, TimeUnit.SECONDS))
        var ran = false
        try {
            check(!WidgetUpdateManager.await(false) { ran = true; true })
        } finally {
            release.countDown()
        }
        check(WidgetUpdateManager.await(false) { !ran })
    }

    private fun hostBinding() {
        val context = targetContext
        check(!File(context.noBackupFilesDir, "widget-snapshot.json").exists()) {
            "Host binding uses a disposable app installation."
        }
        val manager = AppWidgetManager.getInstance(context)
        val host = AppWidgetHost(context, 215)
        val id = host.allocateAppWidgetId()
        try {
            check(WidgetUpdateManager.await(false) {
                val widgetNow = campusDay(Instant.now())
                val todayTable = JSONObject(timetable.toString())
                val term = todayTable.getJSONArray("terms").getJSONObject(0)
                term.put("start", widgetNow.toString())
                term.getJSONArray("courses").objects().forEach { course ->
                    course.put("day", widgetNow.dayOfWeek.value).put("weeks", JSONArray(listOf(1)))
                    if (course.getString("id") == "d") course.put("to", 1439)
                }
                val store = WidgetUpdateManager.store(context)
                val lease = store.confirm("d".repeat(64))
                store.update(lease, "timetable", todayTable.toString())
            })
            check(manager.bindAppWidgetIdIfAllowed(id, WidgetUpdateManager.component(context, WidgetKind.TODAY)))
            val options = Bundle().apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 150)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 150)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 152)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 152)
            }
            manager.updateAppWidgetOptions(id, options)
            val contextLink = WidgetUpdateManager.await<String?>(null) { WidgetUpdateManager.store(context).link() }
            val open = Intent("org.neuqone.neuq_one.widget.OPEN", Uri.parse("neuq-widget://open/$id/$contextLink/course"))
                .putExtra(WidgetNavigation.COURSE_ID, "a")
            val parsed = WidgetUpdateManager.await<WidgetNavigation.Link?>(null) {
                WidgetNavigation.read(context, open, WidgetUpdateManager.store(context))
            }
            check(parsed?.course == "a")
            val forged = open.setData(Uri.parse("neuq-widget://open/$id/$contextLink/card"))
            check(WidgetUpdateManager.await<WidgetNavigation.Link?>(null) {
                WidgetNavigation.read(context, forged, WidgetUpdateManager.store(context))
            } == null)
            check(WidgetUpdateManager.await(false) {
                WidgetUpdateManager.refresh(context)
                WidgetUpdateManager.store(context).suspendVerification()
                true
            })
        } finally {
            host.deleteAppWidgetId(id)
            WidgetUpdateManager.await(Unit) {
                WidgetUpdateManager.store(context).clear()
                WidgetUpdateManager.refresh(context)
            }
        }
        check(manager.getAppWidgetInfo(id) == null)
    }

    private inline fun withTempStore(block: (File) -> Unit) {
        val directory = createTempDirectory(targetContext.cacheDir.toPath(), "widget-check-").toFile()
        try { block(directory) } finally { directory.deleteRecursively() }
    }

    companion object {
        private val now = Instant.parse("2026-11-30T02:00:00Z")
        private val lastCourseEnd = Instant.parse("2026-11-30T12:15:00Z")
        private val palette = listOf(
            longArrayOf(0xffb6cdff, 0xff204696, 0xff3459ce, 0xffe4ecff),
            longArrayOf(0xffddc6fa, 0xff69419f, 0xff6d509d, 0xfff0e7ff),
            longArrayOf(0xffb5e5d2, 0xff216c51, 0xff235e50, 0xffc8f3e2),
            longArrayOf(0xffffda9d, 0xff75470f, 0xff775428, 0xffffe5bb),
            longArrayOf(0xffbae4ef, 0xff236c84, 0xff245a71, 0xffc6eefa)
        )
        private val periods = listOf(
            480 to 525, 530 to 575, 605 to 650, 655 to 700, 840 to 885, 890 to 935,
            965 to 1010, 1015 to 1060, 1120 to 1165, 1170 to 1215, 1225 to 1270, 1275 to 1320
        )
        private fun course(id: String, name: String, room: String, day: Int, first: Int, last: Int, color: Int, weeks: List<Int> = (1..18).toList()) =
            JSONObject().put("id", id).put("name", name).put("room", room).put("day", day).put("first", first - 1).put("last", last)
                .put("from", periods[first - 1].first).put("to", periods[last - 1].second).put("weeks", JSONArray(weeks))
                .put("colors", JSONArray(palette[color].toList()))
        private val timetable = JSONObject()
            .put("periods", JSONArray(periods.map { JSONArray(listOf(it.first, it.second)) }))
            .put("terms", JSONArray(listOf(JSONObject().put("id", "term").put("weeks", 18).put("start", "2026-09-02").put("courses", JSONArray(listOf(
                course("a", "数据结构", "实验楼 301", 1, 1, 2, 1),
                course("b", "计算机网络", "信息楼 205", 1, 3, 4, 0, (2..18 step 2).toList()),
                course("c", "编译技术", "教学楼 204", 1, 5, 6, 2),
                course("d", "离散数学", "教学楼 202", 1, 9, 10, 3),
                course("e", "软件设计", "实验楼 315", 3, 1, 2, 1),
                course("f", "计算机组成", "信息楼 231", 4, 3, 6, 4),
                course("g", "数据库系统", "教学楼 105", 5, 5, 6, 1),
                course("h", "数学建模", "实验楼 118", 7, 5, 8, 3),
            ))))))
        private fun exam(id: String, name: String, room: String, start: String, end: String) =
            JSONObject().put("id", id).put("name", name).put("room", room)
                .put("start", Instant.parse(start).toEpochMilli()).put("end", Instant.parse(end).toEpochMilli())
        private val exams = JSONObject().put("items", JSONArray(listOf(
            exam("e1", "数据结构", "实验楼 301", "2026-12-03T01:00:00Z", "2026-12-03T03:00:00Z"),
            exam("e2", "计算机组成", "信息楼 231", "2026-12-06T06:00:00Z", "2026-12-06T08:00:00Z"),
            exam("e3", "数学建模", "实验楼 118", "2026-12-08T06:00:00Z", "2026-12-08T08:00:00Z"),
        )))
        private val sample = JSONObject().put("timetable", timetable).put("exams", exams)
        // Two courses that are both still ahead at [now], to check the gaps of a widget that
        // holds fewer rows than it fits.
        private val twoCourseToday = JSONObject(sample.toString()).apply {
            getJSONObject("timetable").getJSONArray("terms").getJSONObject(0).put(
                "courses",
                JSONArray(listOf(
                    course("b", "计算机网络", "信息楼 205", 1, 3, 4, 0),
                    course("c", "编译技术", "教学楼 204", 1, 5, 6, 2)
                ))
            )
        }
    }
}
