import 'dart:async';

import 'package:flutter/foundation.dart';

import 'core/diagnostics/diagnostics.dart';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'features/services/data/public_classrooms.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(diagnostics.initialize());
  final flutterHandler = FlutterError.onError;
  FlutterError.onError = (details) {
    _report(details.exception, details.stack, DiagnosticStage.render);
    flutterHandler?.call(details);
  };
  final dispatcher = PlatformDispatcher.instance;
  final handler = dispatcher.onError;
  dispatcher.onError = (error, stack) {
    _report(error, stack, DiagnosticStage.request);
    return handler?.call(error, stack) ?? false;
  };
  runApp(ProviderScope(observers: [_Observer()], child: const _Startup()));
}

void _report(Object error, StackTrace? stack, DiagnosticStage stage) {
  diagnostics.record(
    DiagnosticModule.application,
    stage,
    error: error,
    stack: stack,
    level: DiagnosticSeverity.error,
  );
}

final class _Observer extends ProviderObserver {
  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    _report(error, stackTrace, DiagnosticStage.read);
  }
}

class _Startup extends ConsumerStatefulWidget {
  const _Startup();

  @override
  ConsumerState<_Startup> createState() => _StartupState();
}

class _StartupState extends ConsumerState<_Startup> {
  @override
  void initState() {
    super.initState();
    final scheduler = SchedulerBinding.instance;
    scheduler.addPostFrameCallback((_) {
      unawaited(
        scheduler.scheduleTask<void>(() {
          if (mounted) {
            unawaited(ref.read(classroomsProvider.notifier).refresh());
          }
        }, Priority.idle),
      );
    });
  }

  @override
  Widget build(BuildContext context) => const NeuqOneApp();
}
