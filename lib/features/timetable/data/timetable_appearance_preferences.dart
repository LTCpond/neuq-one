import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences.dart';
import '../domain/timetable_appearance.dart';

final timetableAppearanceProvider =
    AsyncNotifierProvider<TimetableAppearanceController, TimetableAppearance>(
      TimetableAppearanceController.new,
      retry: (_, _) => null,
    );

class TimetableAppearanceController extends AsyncNotifier<TimetableAppearance> {
  static const _key = 'timetableAppearance';

  @override
  Future<TimetableAppearance> build() async {
    final prefs = ref.watch(preferencesProvider);
    final stored = await prefs.getStringList(_key);
    if (stored == null || stored.length != 6) {
      return TimetableAppearance.defaults;
    }
    return TimetableAppearance(
      periodHeight: int.tryParse(stored[0]),
      cornerRadius: int.tryParse(stored[1]),
      fontSize: int.tryParse(stored[2]),
      centerVertically: stored[3] == 'true',
      centerHorizontally: stored[4] == 'true',
      showGridLines: stored[5] != 'false',
    );
  }

  Future<void> save(TimetableAppearance appearance) async {
    await ref.read(preferencesProvider).setStringList(_key, [
      appearance.periodHeight?.toString() ?? '',
      appearance.cornerRadius?.toString() ?? '',
      appearance.fontSize?.toString() ?? '',
      appearance.centerVertically.toString(),
      appearance.centerHorizontally.toString(),
      appearance.showGridLines.toString(),
    ]);
    if (!ref.mounted) return;
    ref.invalidateSelf();
    await future;
  }
}
