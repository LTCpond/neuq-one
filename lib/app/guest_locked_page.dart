import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/guest_mode.dart';
import '../core/auth/school_auth.dart';
import '../core/widgets/campus_components.dart';
import '../core/widgets/screen.dart';

enum GuestSection { timetable, academic }

/// Builds account-only pages only when a school session exists. Guest mode
/// therefore never constructs account providers or opens an account database.
class SignedInGate extends ConsumerWidget {
  const SignedInGate({super.key, required this.section, required this.child});

  final GuestSection section;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(
      schoolSessionProvider.select(
        (session) => session.asData?.value?.subject != null,
      ),
    );
    return signedIn ? child : GuestLockedPage(section: section);
  }
}

class GuestLockedPage extends ConsumerWidget {
  const GuestLockedPage({super.key, required this.section});

  final GuestSection section;

  Future<void> _openLogin(BuildContext context, WidgetRef ref) async {
    final router = GoRouter.of(context);
    await ref.read(guestModeProvider.notifier).exit();
    if (context.mounted) router.go('/login');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (title, eyebrow, icon, heading, description) = switch (section) {
      GuestSection.timetable => (
        '课表',
        'NEUQ · TIMETABLE',
        Icons.calendar_month_outlined,
        '登录后查看课表',
        '使用学校统一身份认证账号登录后，可查看教务课表、考试安排并接收课程提醒。\n'
            '游客模式暂不支持创建本地课程与考试。',
      ),
      GuestSection.academic => (
        '学业',
        'NEUQ · ACADEMIC',
        Icons.school_outlined,
        '登录后查看学业',
        '使用学校统一身份认证账号登录后，可查看成绩、培养方案与考试安排。\n'
            '游客模式暂不支持创建本地课程与考试。',
      ),
    };
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight:
            72 + (MediaQuery.textScalerOf(context).scale(30) - 30).clamp(0, 36),
        title: CampusPageTitle(title, eyebrow: eyebrow),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          StatePanel(
            heading,
            description,
            icon: icon,
            action: FilledButton(
              onPressed: () => _openLogin(context, ref),
              child: const Text('登录学校账号'),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '游客可用的公共服务',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '空教室、校园地图、学校政策与就业活动无需学校账号即可使用。',
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => context.go('/services'),
                      child: const Text('前往校园服务'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
