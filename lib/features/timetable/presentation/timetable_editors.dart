import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/theme/liquid_glass.dart';
import '../../../core/time/campus_clock.dart';
import '../../../core/widgets/editor.dart';
import '../domain/timetable.dart';

Future<void> editSemester(
  BuildContext context,
  TimetableRepository repository, [
  Semester? semester,
]) {
  final today = campusNow();
  var name = semester?.name ?? '';
  var weeks = semester?.weeks ?? 18;
  var start = semester?.start ?? calendarDate(today);
  return showDialog<void>(
    context: context,
    barrierColor: glassModalBarrierColor(context),
    builder: (context) => StatefulBuilder(
      builder: (context, update) => RecordEditor(
        title: semester == null ? '新增学期' : '编辑学期',
        onSave: () => repository.saveSemester(
          Semester(
            id: semester?.id ?? const Uuid().v4(),
            name: name,
            start: start,
            weeks: weeks,
          ),
        ),
        children: [
          TextFormField(
            initialValue: name,
            autofocus: true,
            maxLength: 40,
            decoration: const InputDecoration(labelText: '学期名称'),
            validator: requireText,
            onSaved: (value) => name = value!.trim(),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_outlined),
            title: const Text('开学日期'),
            subtitle: Text('${start.year}年${shortDate(start)}'),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: start,
                firstDate: DateTime(2000),
                lastDate: DateTime(2100, 12, 31),
              );
              if (picked != null && context.mounted) {
                update(() => start = calendarDate(picked));
              }
            },
          ),
          TextFormField(
            initialValue: '$weeks',
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '教学周数',
              helperText: '开学所在的自然周为第 1 周',
            ),
            validator: (value) {
              final number = int.tryParse(value?.trim() ?? '');
              return number == null || number < 1 || number > 30
                  ? '请输入 1–30'
                  : null;
            },
            onSaved: (value) => weeks = int.parse(value!.trim()),
          ),
        ],
      ),
    ),
  );
}
