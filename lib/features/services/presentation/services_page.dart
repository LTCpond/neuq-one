import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/auth/school_auth.dart';
import '../../../core/time/campus_clock.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/widgets/campus_components.dart';
import '../../../core/widgets/responsive.dart';
import '../data/campus_card_balance.dart';
import '../domain/services.dart';
import 'open_campus_service.dart';

const _supportServiceHeight = 124.0;

class ServicesPage extends ConsumerWidget {
  const ServicesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The indexed stack keeps this page mounted while other tabs are visible.
    AsyncValue<CampusCardRefreshStatus?>? refresh;
    if (TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) == true) {
      refresh = ref.watch(campusCardRefreshProvider);
    }
    final cached = ref.watch(campusCardBalanceProvider);
    final balance = cached.value;
    final issue = cached.hasError
        ? '本地数据读取失败'
        : switch (refresh?.value) {
            CampusCardRefreshStatus.network => '请检查网络连接',
            CampusCardRefreshStatus.timeout => '校园卡请求超时',
            CampusCardRefreshStatus.account => '校园卡账号不一致',
            CampusCardRefreshStatus.parse => '无法解析校园卡余额',
            CampusCardRefreshStatus.cacheWrite => '本地数据保存失败',
            CampusCardRefreshStatus.signInRequired => '请重新登录校园卡',
            CampusCardRefreshStatus.unavailable => '校园卡暂不可用',
            _ => null,
          };
    final signedIn = ref.watch(
      schoolSessionProvider.select(
        (session) => session.asData?.value?.subject != null,
      ),
    );
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final cardInk = dark ? const Color(0xFFD5E2FF) : const Color(0xFF294593);
    final window = CampusWindow.of(context);
    final employment = _ServiceFeature(
      service: employmentService,
      height: window.hasRail ? _supportServiceHeight : 98,
      radius: 19,
      titleSize: 20,
      background: const Color(0xFF252936),
      foreground: Colors.white,
      glassTint: const Color(0xFF6B7CFF),
      artwork: const _ServiceArt(
        'employment-stairs',
        100,
        64,
        right: 16,
        bottom: 0,
      ),
      eyebrow: 'NEXT CHAPTER',
      secondary: const Color(0xFFBEC9E2),
    );

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: const CampusPageTitle('校园服务', eyebrow: 'NEUQ · CAMPUS LIFE'),
        actions: [
          if (!window.hasRail)
            Padding(
              padding: const EdgeInsets.only(right: 16, top: 9),
              child: Text(
                'CAMPUS\nEXPLORE',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.17,
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
      body: CampusContentWidth(
        maxWidth: 1420,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            24 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            const CampusSectionHeading('常用服务', caption: 'ESSENTIALS'),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, constraints) {
                final spread =
                    window.hasPanes &&
                    constraints.maxWidth >= 890 &&
                    MediaQuery.textScalerOf(context).scale(16) <= 22;
                final classrooms = _ServiceFeature(
                  service: classroomsService,
                  height: 222,
                  radius: 21,
                  background: CampusPalette.of(context).highlight,
                  foreground: const Color(0xFF293812),
                  glassTint: const Color(0xFF22B88A),
                  artwork: _ServiceArt(
                    'classroom-door',
                    window.hasRail ? 148 : 121,
                    window.hasRail ? 144 : 118,
                    right: 23,
                    bottom: 3,
                  ),
                  titleSize: 24,
                  subtitle: '找个地方专注学习',
                  secondary: const Color(0xFF526D25),
                );
                final mail = _ServiceFeature(
                  service: campusMailService,
                  height: spread ? 222 : 106,
                  background: const Color(0xFF2649D8),
                  foreground: Colors.white,
                  glassTint: colors.primary,
                  artwork: _ServiceArt(
                    'mail-envelope',
                    spread ? 129 : 71,
                    spread ? 91 : 50,
                    right: 5,
                    bottom: 5,
                  ),
                  subtitle: '东北大学学生邮箱',
                  secondary: const Color(0xFFDCE7FF),
                );
                final card = _ServiceFeature(
                  service: campusCardService,
                  height: spread ? 222 : 106,
                  background: dark
                      ? const Color(0xFF293B60)
                      : const Color(0xFFE2E7FC),
                  foreground: cardInk,
                  glassTint: colors.tertiary,
                  artwork: _ServiceArt(
                    'campus-card',
                    spread ? 120 : 50,
                    spread ? 91 : 38,
                    right: 8,
                    bottom: 5,
                  ),
                  value: balance == null
                      ? (signedIn ? '—' : '需登录')
                      : campusCardMoney(balance.cents),
                  subtitle: balance == null
                      ? (signedIn ? '余额待同步' : '登录后查看')
                      : '余额',
                  secondary: dark
                      ? const Color(0xFFAFC5F5)
                      : const Color(0xFF526DA3),
                );
                final other = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [mail, const SizedBox(height: 10), card],
                );
                if (constraints.maxWidth < 300 ||
                    MediaQuery.textScalerOf(context).scale(16) > 22) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [classrooms, const SizedBox(height: 10), other],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: window.hasRail ? 6 : 1, child: classrooms),
                    const SizedBox(width: 10),
                    if (spread) ...[
                      Expanded(flex: 4, child: mail),
                      const SizedBox(width: 10),
                      Expanded(flex: 4, child: card),
                    ] else
                      Expanded(flex: window.hasRail ? 4 : 1, child: other),
                  ],
                );
              },
            ),
            if (issue != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  [
                    issue,
                    if (balance != null)
                      '上次同步 ${campusDateTimeLabel(balance.readAt)}',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 20),
            if (window.hasRail) ...[
              LayoutBuilder(
                builder: (context, constraints) {
                  const study = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CampusSectionHeading('教学', caption: 'STUDY'),
                      SizedBox(height: 8),
                      _ServiceGrid(academicServices, maxColumns: 2),
                    ],
                  );
                  final jobs = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const CampusSectionHeading('就业'),
                      const SizedBox(height: 8),
                      employment,
                    ],
                  );
                  if (constraints.maxWidth < 600 ||
                      MediaQuery.textScalerOf(context).scale(14) > 19) {
                    return Column(
                      children: [study, const SizedBox(height: 18), jobs],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(flex: 2, child: study),
                      const SizedBox(width: 10),
                      Expanded(child: jobs),
                    ],
                  );
                },
              ),
              const SizedBox(height: 18),
              const CampusSectionHeading('办事与访问', caption: 'ACCESS'),
              const SizedBox(height: 8),
              const _ServiceGrid([
                ...accessServices,
                webVpnService,
                schoolPoliciesService,
              ]),
            ] else ...[
              const CampusSectionHeading('教学', caption: 'STUDY'),
              const SizedBox(height: 8),
              const _ServicePair(academicServices),
              const SizedBox(height: 18),
              const CampusSectionHeading('办事与访问', caption: 'ACCESS'),
              const SizedBox(height: 8),
              const _ServicePair(accessServices),
              const SizedBox(height: 8),
              const _ServicePair([webVpnService, schoolPoliciesService]),
              const SizedBox(height: 18),
              const CampusSectionHeading('就业'),
              const SizedBox(height: 8),
              employment,
            ],
          ],
        ),
      ),
    );
  }
}

class _ServiceGrid extends StatelessWidget {
  const _ServiceGrid(this.services, {this.maxColumns});

  final List<CampusService> services;
  final int? maxColumns;

  @override
  Widget build(BuildContext context) => CampusCardGrid(
    minCardWidth: MediaQuery.textScalerOf(context).scale(14) > 19 ? 220 : 145,
    maxColumns: maxColumns ?? (CampusWindow.of(context).hasPanes ? 4 : 3),
    children: [
      for (final service in services) _ServiceLink(service, featured: true),
    ],
  );
}

class _ServicePair extends StatelessWidget {
  const _ServicePair(this.services);

  final List<CampusService> services;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final singleColumn =
          constraints.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(14) > 19;
      if (singleColumn) {
        return Column(
          children: [
            _ServiceLink(services.first),
            const SizedBox(height: 8),
            _ServiceLink(services.last),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: _ServiceLink(services.first)),
          const SizedBox(width: 10),
          Expanded(child: _ServiceLink(services.last)),
        ],
      );
    },
  );
}

class _ServiceLink extends StatelessWidget {
  const _ServiceLink(this.service, {this.featured = false});

  final CampusService service;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final asset = switch (service.icon) {
      Icons.school_outlined => 'academic',
      Icons.map_outlined => 'map',
      Icons.apps_rounded => 'portal',
      Icons.wifi_rounded => 'wifi',
      Icons.vpn_lock_outlined => 'vpn',
      _ => null,
    };
    final (background, foreground) = switch (service.icon) {
      Icons.map_outlined =>
        dark
            ? (const Color(0xFF234B3A), const Color(0xFFADE3CA))
            : (const Color(0xFFD9EFE3), const Color(0xFF288264)),
      Icons.apps_rounded =>
        dark
            ? (const Color(0xFF563D25), const Color(0xFFFFD1A4))
            : (const Color(0xFFFFE8CF), const Color(0xFFA45717)),
      Icons.wifi_rounded =>
        dark
            ? (const Color(0xFF47365F), const Color(0xFFE2CCFF))
            : (const Color(0xFFE9E0FA), const Color(0xFF744BB4)),
      _ => (colors.primaryContainer, colors.primary),
    };
    Widget serviceIcon([double? size]) => asset == null
        ? Icon(service.icon, size: size, color: foreground)
        : Image.asset(
            'assets/ui/service-$asset.png',
            width: size ?? 24,
            height: size ?? 24,
            color: foreground,
            excludeFromSemantics: true,
          );
    if (featured) {
      return _ServiceFeature(
        service: service,
        height: _supportServiceHeight,
        background: background,
        foreground: background == colors.primaryContainer
            ? colors.onPrimaryContainer
            : colors.onSurface,
        secondary: foreground,
        glassTint: foreground,
        artwork: PositionedDirectional(
          bottom: 12,
          end: 14,
          child: serviceIcon(54),
        ),
      );
    }
    return CampusTapScale(
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          minTileHeight: 64,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10),
          horizontalTitleGap: 9,
          leading: CampusIconBadge(
            background: Theme.of(context).extension<GlassPalette>() != null
                ? foreground.withValues(alpha: dark ? .20 : .12)
                : background,
            foreground: foreground,
            child: serviceIcon(),
          ),
          title: Text(
            service.name,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          trailing: Icon(
            service.route != null
                ? Icons.chevron_right_rounded
                : Icons.open_in_new,
            size: 13,
            color: colors.onSurfaceVariant,
          ),
          onTap: () => openCampusService(context, service),
        ),
      ),
    );
  }
}

class _ServiceFeature extends StatelessWidget {
  const _ServiceFeature({
    required this.service,
    required this.height,
    required this.background,
    required this.foreground,
    required this.artwork,
    required this.secondary,
    this.glassTint,
    this.titleSize = 17,
    this.radius = 18,
    this.eyebrow,
    this.subtitle,
    this.value,
  });

  final CampusService service;
  final double height;
  final Color background;
  final Color foreground;
  final Color secondary;
  final Color? glassTint;
  final Widget artwork;
  final double titleSize;
  final double radius;
  final String? eyebrow;
  final String? subtitle;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final glass = theme.extension<GlassPalette>();
    final ink = glass == null ? foreground : theme.colorScheme.onSurface;
    final muted = glass == null
        ? secondary
        : theme.colorScheme.onSurfaceVariant;
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Stack(
        children: [
          artwork,
          Positioned(
            top: titleSize >= 20 ? 17 : 13,
            right: 12,
            child: Icon(
              service.route == null ? Icons.open_in_new : Icons.chevron_right,
              color: glass != null ? muted : ink,
              size: 17,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 11, 30, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (eyebrow case final label?) ...[
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      color: muted,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .4,
                    ),
                  ),
                  const SizedBox(height: 9),
                ],
                Text(
                  service.name,
                  style: TextStyle(
                    fontSize: titleSize,
                    color: ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (value case final label?)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 28,
                        height: 1.25,
                        color: ink,
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                if (subtitle case final label?) ...[
                  const SizedBox(height: 4),
                  Text(label, style: TextStyle(fontSize: 11, color: muted)),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    if (glass != null) {
      return CampusTapScale(
        child: LiquidGlassSurface(
          radius: radius,
          level: 1,
          onTap: () => openCampusService(context, service),
          child: content,
        ),
      );
    }

    return CampusTapScale(
      child: Card(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openCampusService(context, service),
          child: content,
        ),
      ),
    );
  }
}

class _ServiceArt extends StatelessWidget {
  const _ServiceArt(
    this.asset,
    this.width,
    this.height, {
    required this.right,
    required this.bottom,
  });

  final String asset;
  final double width;
  final double height;
  final double right;
  final double bottom;

  @override
  Widget build(BuildContext context) => Positioned(
    right: right,
    bottom: bottom,
    child: Image.asset(
      'assets/ui/$asset.png',
      width: width,
      height: height,
      excludeFromSemantics: true,
    ),
  );
}
