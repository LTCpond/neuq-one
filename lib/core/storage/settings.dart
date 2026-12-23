import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../network/campus_access/campus_resource.dart';

import 'preferences.dart';

export 'preferences.dart';

class AppSettings {
  const AppSettings({
    this.reminderMinutes = 0,
    this.allowInexactReminders = false,
    this.admissionYear = 2025,
    this.showExamsInTimetable = true,
    this.examConflictReminders = true,
  });

  final int reminderMinutes;
  final bool allowInexactReminders;
  final int admissionYear;
  final bool showExamsInTimetable;
  final bool examConflictReminders;
}

final settingsProvider = AsyncNotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);

class SettingsController extends AsyncNotifier<AppSettings> {
  SharedPreferencesAsync get _prefs => ref.read(preferencesProvider);

  @override
  Future<AppSettings> build() async {
    final prefs = ref.watch(preferencesProvider);
    return AppSettings(
      reminderMinutes: await prefs.getInt('reminderMinutes') ?? 0,
      allowInexactReminders:
          await prefs.getBool('allowInexactReminders') ?? false,
      admissionYear: await prefs.getInt('admissionYear') ?? 2025,
      showExamsInTimetable: await prefs.getBool('showExamsInTimetable') ?? true,
      examConflictReminders:
          await prefs.getBool('examConflictReminders') ?? true,
    );
  }

  Future<void> setReminder(int value) =>
      _update(() => _prefs.setInt('reminderMinutes', value));
  Future<void> setInexactReminders(bool value) =>
      _update(() => _prefs.setBool('allowInexactReminders', value));
  Future<void> setShowExamsInTimetable(bool value) =>
      _update(() => _prefs.setBool('showExamsInTimetable', value));
  Future<void> setExamConflictReminders(bool value) =>
      _update(() => _prefs.setBool('examConflictReminders', value));
  Future<void> _update(Future<void> Function() write) async {
    await write();
    ref.invalidateSelf();
    await future;
  }
}

class CampusAccessSettings {
  const CampusAccessSettings({
    this.preference = CampusAccessPreference.automatic,
    this.idleMinutes = CampusAccessLimits.idleMinutes,
  });

  final CampusAccessPreference preference;
  final int idleMinutes;
}

final campusAccessSettingsProvider =
    AsyncNotifierProvider<CampusAccessSettingsController, CampusAccessSettings>(
      CampusAccessSettingsController.new,
      retry: (_, _) => null,
    );

class CampusAccessSettingsController
    extends AsyncNotifier<CampusAccessSettings> {
  static const _preferenceKey = 'campusAccessPreference';
  static const _idleKey = 'webVpnIdleMinutes';

  @override
  Future<CampusAccessSettings> build() async {
    final prefs = ref.watch(preferencesProvider);
    final preference = await prefs.getString(_preferenceKey);
    final idle = await prefs.getInt(_idleKey);
    return CampusAccessSettings(
      preference: CampusAccessPreference.values.firstWhere(
        (value) => value.name == preference,
        orElse: () => CampusAccessPreference.automatic,
      ),
      idleMinutes: CampusAccessLimits.idleChoices.contains(idle)
          ? idle!
          : CampusAccessLimits.idleMinutes,
    );
  }

  Future<void> setPreference(CampusAccessPreference value) async {
    await ref.read(preferencesProvider).setString(_preferenceKey, value.name);
    if (ref.mounted) ref.invalidateSelf();
  }

  Future<void> setIdleMinutes(int value) async {
    if (!CampusAccessLimits.idleChoices.contains(value)) {
      throw ArgumentError.value(value);
    }
    await ref.read(preferencesProvider).setInt(_idleKey, value);
    if (ref.mounted) ref.invalidateSelf();
  }
}
