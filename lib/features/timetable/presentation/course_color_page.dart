import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/custom_color_picker.dart';
import '../domain/course_colors.dart';
import 'timetable_palette.dart';

@immutable
class CourseColorSelection {
  const CourseColorSelection.automatic() : color = null;
  const CourseColorSelection.explicit(CourseColor this.color);

  final CourseColor? color;
  bool get automatic => color == null;
}

Future<CourseColorSelection?> showCourseColorPage(
  BuildContext context, {
  required String title,
  required CourseColor? initial,
  CourseColor? automaticPreview,
  String previewName = '课程名称',
}) => Navigator.of(context, rootNavigator: true).push<CourseColorSelection>(
  MaterialPageRoute(
    builder: (_) => CourseColorPage(
      title: title,
      initial: initial,
      automaticPreview: automaticPreview,
      previewName: previewName,
    ),
  ),
);

class CourseColorPage extends StatefulWidget {
  const CourseColorPage({
    super.key,
    this.title = '课程颜色',
    required this.initial,
    this.automaticPreview,
    this.previewName = '课程名称',
  });

  final String title;

  /// Null means the course currently uses automatic assignment.
  final CourseColor? initial;
  final CourseColor? automaticPreview;
  final String previewName;

  @override
  State<CourseColorPage> createState() => _CourseColorPageState();
}

class _CourseColorPageState extends State<CourseColorPage> {
  CourseColor? _selected;
  late HSVColor _custom;
  bool _customReady = false;

  @override
  void initState() {
    super.initState();
    _selected = widget.initial;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_customReady) return;
    final initialCustom =
        widget.initial?.argb ??
        Theme.of(context).colorScheme.primary.toARGB32();
    _custom = HSVColor.fromColor(Color(initialCustom));
    _customReady = true;
  }

  static String _hexLabel(Color color) =>
      '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  Future<void> _pickCustomColor() async {
    final selected = _selected;
    final initial = selected?.argb != null
        ? Color(selected!.argb!)
        : selected?.presetIndex != null
        ? coursePaletteColors(
            Theme.of(context).brightness,
            selected!.presetIndex!,
          ).first
        : _custom.toColor();
    final picked = await showCustomColorPicker(context, initial: initial);
    if (picked == null || !mounted) return;
    setState(() {
      _custom = HSVColor.fromColor(picked);
      _selected = CourseColor.custom(picked.toARGB32());
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final preview =
        _selected ?? widget.automaticPreview ?? const CourseColor.preset(0);
    final (background, foreground) = courseBlockColorsOf(context, preview);
    final customSelected = _selected?.isCustom ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(
              context,
              _selected == null
                  ? const CourseColorSelection.automatic()
                  : CourseColorSelection.explicit(_selected!),
            ),
            child: const Text('完成'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Text(
                  '颜色会保存到本机，并用于课表、课程提醒、日程与桌面小组件。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 14),
                Material(
                  color: background,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.previewName.trim().isEmpty
                              ? '课程名称'
                              : widget.previewName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: foreground,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _selected == null
                              ? '自动配色'
                              : _selected!.isCustom
                              ? '自定义颜色 ${_hexLabel(Color(_selected!.argb!))}'
                              : '预设颜色 ${_selected!.presetIndex! + 1}',
                          style: TextStyle(
                            color: foreground.withValues(alpha: .8),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: _selected == null
                      ? FilledButton.tonalIcon(
                          key: const ValueKey('course-color-auto'),
                          onPressed: () => setState(() => _selected = null),
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 20,
                          ),
                          label: const Text('自动配色'),
                        )
                      : OutlinedButton.icon(
                          key: const ValueKey('course-color-auto'),
                          onPressed: () => setState(() => _selected = null),
                          icon: const Icon(
                            Icons.auto_awesome_outlined,
                            size: 20,
                          ),
                          label: const Text('自动配色'),
                        ),
                ),
                const SizedBox(height: 7),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    '根据课表安排自动选择，尽量避免同一天颜色重复。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                const _ColorSectionTitle('预设颜色'),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    const count = 6;
                    return GridView.count(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      crossAxisCount: count,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      children: [
                        for (var index = 0; index < courseColorCount; index++)
                          _PresetSwatch(
                            index: index,
                            selected: _selected?.presetIndex == index,
                            onTap: () => setState(
                              () => _selected = CourseColor.preset(index),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 22),
                const _ColorSectionTitle('自定义颜色'),
                const SizedBox(height: 10),
                Card(
                  key: const ValueKey('course-color-custom'),
                  child: ListTile(
                    leading: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _custom.toColor(),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: customSelected
                              ? colors.primary
                              : colors.outlineVariant,
                          width: customSelected ? 2 : 1,
                        ),
                      ),
                    ),
                    title: const Text('自定义颜色'),
                    subtitle: Text(
                      customSelected && _selected?.argb != null
                          ? '已选择 ${_hexLabel(Color(_selected!.argb!))}'
                          : '打开取色器选择任意颜色，也可输入 HEX',
                    ),
                    trailing: Icon(
                      customSelected ? Icons.check_circle : Icons.chevron_right,
                      color: customSelected
                          ? colors.primary
                          : colors.onSurfaceVariant,
                    ),
                    onTap: _pickCustomColor,
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Text(
                    '自定义颜色会自动适配浅色与深色模式，保证课程名称清晰可读。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorSectionTitle extends StatelessWidget {
  const _ColorSectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 2),
    child: Text(
      label,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
    ),
  );
}

class _PresetSwatch extends StatelessWidget {
  const _PresetSwatch({
    required this.index,
    required this.selected,
    required this.onTap,
  });

  final int index;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final palette = coursePaletteColors(brightness, index);
    return Semantics(
      button: true,
      selected: selected,
      label: '预设颜色 ${index + 1}',
      child: Material(
        key: ValueKey('course-color-preset-$index'),
        color: palette.first,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? colors.primary : Colors.transparent,
            width: 2.5,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: selected
                ? Icon(Icons.check_rounded, color: palette.last, size: 22)
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
