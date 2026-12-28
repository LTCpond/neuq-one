import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../network/data_failure.dart';
import '../network/official_browser.dart';
import '../auth/neuq_login_protocol.dart';
import '../time/campus_clock.dart';

class SchoolSyncStatus extends StatelessWidget {
  const SchoolSyncStatus({
    super.key,
    required this.available,
    required this.refresh,
    required this.syncedAt,
    required this.label,
    this.cacheError = false,
    this.restoring = false,
    this.reconnect,
    this.compactSuccessLabel,
  });

  final bool available;
  final AsyncValue<void> refresh;
  final DateTime? syncedAt;
  final String label;
  final bool cacheError;
  final bool restoring;
  final Widget? reconnect;
  final String? compactSuccessLabel;

  @override
  Widget build(BuildContext context) {
    final time = syncedAt?.toUtc().add(campusOffset);
    final last = time == null
        ? null
        : '${shortDate(time)} ${clockLabel(time.hour * 60 + time.minute)}';
    final failure = refresh.hasError && !refresh.isLoading
        ? DataFailure.of(refresh.error)
        : null;
    final reasons = {
      if (cacheError) DataFailure.cacheRead.label,
      if (failure != null) failure.label,
    };
    final status = reasons.isNotEmpty
        ? '${reasons.join(' · ')}${last == null ? '' : ' · 上次成功同步 $last'}'
        : !available
        ? '$label待接入'
        : restoring
        ? '正在自动恢复教务连接'
        : refresh.isLoading
        ? (last == null ? '正在$label…' : '正在$label · 上次 $last')
        : (last == null ? '尚未$label' : '上次$label $last');
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final compact = compactSuccessLabel != null;
    if (compact &&
        available &&
        !restoring &&
        !refresh.isLoading &&
        !refresh.hasError &&
        !cacheError &&
        last != null) {
      return Tooltip(
        message: status,
        child: Text(compactSuccessLabel!, style: style),
      );
    }
    return Row(
      children: [
        if (!compact) ...[
          Icon(
            available ? Icons.cloud_outlined : Icons.cloud_off_outlined,
            size: 16,
          ),
          const SizedBox(width: 7),
        ],
        Expanded(child: Text(status, style: style)),
        if (available && failure?.reconnect == true && !restoring) ?reconnect,
        if (failure == DataFailure.verification ||
            failure == DataFailure.unsupported)
          TextButton(
            onPressed: () =>
                openOfficialPage(context, schoolWebEntry.toString()),
            child: const Text('打开官方教务'),
          ),
      ],
    );
  }
}
