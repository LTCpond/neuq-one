import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../diagnostics/diagnostics.dart';
import '../storage/settings.dart';

/// Persisted choice to browse public campus services without a school account.
///
/// Guest mode is deliberately independent of [SchoolSession]: it never creates
/// a session or a subject, so public pages cannot read an account database and
/// account-only features keep their own authentication checks.
const guestModePreferenceKey = 'guestMode';

final guestModeProvider = AsyncNotifierProvider<GuestModeController, bool>(
  GuestModeController.new,
  retry: (_, _) => null,
);

class GuestModeController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    try {
      return await ref
              .watch(preferencesProvider)
              .getBool(guestModePreferenceKey) ??
          false;
    } catch (error) {
      // A missing or unreadable preference must not block startup. The user
      // simply starts on the login page and can choose guest mode again.
      diagnostics.record(
        DiagnosticModule.schoolAuth,
        DiagnosticStage.restore,
        error: error,
      );
      return false;
    }
  }

  Future<void> enter() => _write(true);

  Future<void> exit() => _write(false);

  Future<void> _write(bool value) async {
    try {
      await ref
          .read(preferencesProvider)
          .setBool(guestModePreferenceKey, value);
    } catch (error) {
      diagnostics.record(
        DiagnosticModule.schoolAuth,
        DiagnosticStage.write,
        error: error,
      );
    }
    if (ref.mounted && state.value != value) state = AsyncData(value);
  }
}
