# Android 桌面小组件

「我的 → 桌面小组件」提供预览。添加时长按 Android 桌面空白处，从小组件列表选择 NEUQ One，添加后可长按调整大小。

| 组件 | 支持尺寸 | 使用方式 |
| --- | --- | --- |
| 今日课表 | 2×2、4×2 | 按开始时间显示今天还没结束的课程和考试。点击条目查看详情或冲突；条目超过组件高度时只显示前几节，点击标题打开完整课表。 |
| 周课表 | 4×5、4×6 | 箭头切换教学周，点击周标题回到当前周。点击日期查看当天完整日程，日期标记提示补充考试时段。 |
| 考试安排 | 2×1、2×2、4×2 | 查看考试倒计时，点击进入详情或冲突。空状态可打开考试录入，4×2 宽版按高度显示前几场，其余场次在标题右侧提示「还有 N 场」。 |

今日课表区分等待同步时的「暂无课表」「今日无课」和「今日日程已结束」。上完的课程和考试会在结束时刻从组件里移除，当天全部结束后才显示「今日日程已结束」；周课表始终保留整周。已有考试时，即使课程尚未同步也可显示。开启「在课表中显示考试」后，周课表优先显示考试占用时段，今日课表也显示考试。被考试完全遮住的课程可在冲突详情查看，独立考试组件始终按考试记录显示。

## 显示、快照与刷新

- 浅色和深色跟随系统。格数是组件预设，实际布局按桌面提供的 dp 尺寸选择。Android 12 起可使用响应式宽高，旧版依据横竖屏尺寸。周课表空间不足时会提示拉伸。今日课表和宽版考试按固定行高显示，首行不会贴住标题：行距按剩余高度平均分配（最多 16dp），所有行共用同一间距，多出的高度留在末行下方。
- 课程与考试行直接由 RemoteViews 逐行添加，不使用桌面托管的 ListView。部分第三方桌面不会绑定 RemoteViewsService，改用滚动列表后宽版考试只剩标题。行数上限由高度和系统字体缩放决定，超出部分通过点击标题打开完整列表查看。
- [Flutter 桥接](../lib/features/desktop_widgets/)发送当前账号的课表与考试分段快照，包括冲突摘要和显示位置。[Android 原生模块](../android/app/src/main/kotlin/org/neuqone/neuq_one/widgets/)在 `noBackupFilesDir` 中用 `AtomicFile` 保存并校验快照。身份恢复期间隐藏旧显示，同账号确认后可离线恢复。换账号或退出时丢弃旧快照和教学周选择。
- 添加、移除、调整大小、配置与系统时间变化、设备重启和覆盖安装都会触发刷新。组件按北京时间计算午夜、今天每一项日程的结束时刻及可见考试起止等刷新点，使用非精确闹钟，因此上完的条目最多延后几分钟才消失。休眠、强行停止和桌面调度可能延后刷新，重新打开 App 后会重新检查。

## 开发检查与真机验收

运行 [Flutter 提交前检查](../CONTRIBUTING.md#提交前检查)，并构建调试 APK。Flutter 侧的桥接和七种尺寸预览由[小组件测试](../test/desktop_widgets/desktop_widget_bridge_test.dart)覆盖。在 `android/` 执行 `./gradlew :app:assembleDebugAndroidTest`，Windows 使用 `.\gradlew.bat :app:assembleDebugAndroidTest`。在测试设备安装调试主 APK 和测试 APK 后运行原生检查。

```sh
adb shell am instrument -w org.neuqone.neuq_one.debug.test/org.neuqone.neuq_one.widgets.WidgetInstrumentation
```

[原生测试](../android/app/src/androidTest/kotlin/org/neuqone/neuq_one/widgets/WidgetInstrumentation.kt)使用虚构课程、考试和旧版测试快照，涵盖账号隔离、尺寸、行距、日程边界、任务取消和浅深色 RemoteViews。渲染截图保存在调试应用的 `files/widget-test-previews/`。可用 `-e host true` 额外检查桌面宿主绑定、跳转鉴权与退出后的快照清理，仅用于无真实小组件数据的调试安装，并需授权测试宿主绑定组件。

模拟器可以检查布局和标准宿主行为。标准 Android、HyperOS、OriginOS 和 ColorOS 的真机桌面仍需核对七种尺寸，特别是长课程名、大字体、行数截断、教学周箭头、点击跳转、拉伸、深色切换、重启恢复及退出后快照清理。
