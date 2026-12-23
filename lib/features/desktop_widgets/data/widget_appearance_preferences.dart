import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences.dart';

final widgetTimetableSyncProvider =
    AsyncNotifierProvider<WidgetTimetableSyncController, bool>(
      WidgetTimetableSyncController.new,
      retry: (_, _) => null,
    );

class WidgetTimetableSyncController extends AsyncNotifier<bool> {
  static const _timetableKey = 'desktopWidgets.syncTimetable';

  @override
  Future<bool> build() async {
    final prefs = ref.watch(preferencesProvider);
    return await prefs.getBool(_timetableKey) ?? true;
  }

  Future<void> setSyncTimetable(bool enabled) async {
    await ref.read(preferencesProvider).setBool(_timetableKey, enabled);
    if (!ref.mounted) return;
    state = AsyncData(enabled);
  }
}
