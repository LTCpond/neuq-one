import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/liquid_glass.dart';
import '../../../core/time/campus_clock.dart';
import '../../../core/time/neuq_periods.dart';
import '../../../core/widgets/campus_components.dart';
import '../../../core/widgets/campus_segmented_picker.dart';
import '../../../core/widgets/responsive.dart';
import '../../../core/widgets/screen.dart';
import '../data/classroom_filter_state.dart';
import '../data/classroom_view_preferences.dart';
import '../data/public_classrooms.dart';
import '../domain/classroom_filters.dart';
import '../domain/classrooms.dart';
import 'classroom_filter_sheet.dart';

class ClassroomsPage extends ConsumerStatefulWidget {
  const ClassroomsPage({super.key});

  @override
  ConsumerState<ClassroomsPage> createState() => _ClassroomsPageState();
}

class _ClassroomsPageState extends ConsumerState<ClassroomsPage> {
  late DateTime _today;
  late final AppLifecycleListener _lifecycle;
  Timer? _clockTimer;
  Timer? _refreshTimer;
  bool _foreground = true;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _today = campusDateAt(ref.read(classroomsClockProvider)());
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        _coordinateTimers();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    if (_visible == visible) return;
    _visible = visible;
    _coordinateTimers();
  }

  bool get _running => _foreground && _visible;

  void _coordinateTimers() {
    if (!_running) {
      _refreshTimer?.cancel();
      _refreshTimer = null;
      _clockTimer?.cancel();
      return;
    }
    if (_refreshTimer != null) return;
    _refreshTimer = Timer.periodic(
      Classrooms.refreshInterval,
      (_) => _updateClock(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _running) _updateClock();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _refresh({bool force = false}) {
    unawaited(ref.read(classroomsProvider.notifier).refresh(force: force));
  }

  void _updateClock() {
    if (!_running) return;
    final today = campusDateAt(ref.read(classroomsClockProvider)());
    final dayChanged = today != _today;
    setState(() => _today = today);
    if (dayChanged &&
        (ref.read(classroomViewProvider).date?.isBefore(today) ?? false)) {
      ref.read(classroomViewProvider.notifier).selectDate(null);
    }
    _refresh();
  }

  void _watchClock(DateTime now, Map<int, ClassroomSlot>? slots) {
    if (!_running) return;
    var next = _today.add(const Duration(days: 1)).subtract(campusOffset);
    if (slots != null) {
      for (final slot in slots.values) {
        if (slot.isFreshAt(now) && slot.expiresAt!.isBefore(next)) {
          next = slot.expiresAt!;
        }
      }
    }
    _clockTimer?.cancel();
    _clockTimer = Timer(next.difference(now), _updateClock);
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _refreshTimer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(classroomsProvider);
    final view = ref.watch(classroomViewProvider);
    final selection = ref.read(classroomViewProvider.notifier);
    final now = ref.watch(classroomsClockProvider)().toUtc();
    final dates = List.generate(
      7,
      (index) => _today.add(Duration(days: index)),
    );
    final selected = dates.contains(view.date) ? view.date! : _today;
    final day = state.snapshot?.days[selected];
    final slots = day?.buildings[view.building];
    final building = classroomBuildingAt(slots, now);
    final updated = building.updatedAt;
    _watchClock(now, slots);

    final filter = ref.watch(classroomFilterProvider);
    final filterController = ref.read(classroomFilterProvider.notifier);
    final knownRooms = <String>{
      for (final slot in slots?.values ?? const <ClassroomSlot>[])
        ...?slot.rooms,
    };
    final floors = classroomFloorOptions(knownRooms);
    final applied = filter.retainFloors(floors);
    final displaySchedule = slots == null
        ? null
        : classroomScheduleAt(slots, now, includeHistorical: true);
    final result = slots == null || !applied.isActive
        ? null
        : filterClassrooms(
            classroomScheduleAt(slots, now),
            applied,
            knownRooms: knownRooms,
          );

    final colors = Theme.of(context).colorScheme;
    final caption = Theme.of(context).textTheme.bodySmall!
        .copyWith(fontSize: 11, color: colors.onSurfaceVariant);
    void refresh() => _refresh(force: true);

    final tablet = CampusWindow.of(context).hasRail;
    Widget datePicker({bool expanded = false}) => Semantics(
      label: '选择查询日期',
      child: DropdownButtonHideUnderline(
        child: DropdownButton<DateTime>(
          value: selected,
          isExpanded: expanded,
          isDense: true,
          iconSize: 15,
          iconEnabledColor: colors.onSurfaceVariant,
          style: caption.copyWith(fontSize: 12),
          selectedItemBuilder: (context) => [
            for (final date in dates)
              Text(
                '${shortDate(date)} · ${weekdayLabel(date.weekday).replaceFirst('周', '星期')}',
              ),
          ],
          items: [
            for (final date in dates)
              DropdownMenuItem(
                value: date,
                child: Text(
                  date == _today
                      ? '今天 · ${shortDate(date)}'
                      : '${shortDate(date)} · ${weekdayLabel(date.weekday)}',
                ),
              ),
          ],
          onChanged: (date) =>
              selection.selectDate(date == _today ? null : date),
        ),
      ),
    );

    void changeBuilding(CampusBuilding next) {
      selection.selectBuilding(next);
      filterController.retainFloors(
        classroomFloorOptions({
          for (final slot
              in day?.buildings[next]?.values ?? const <ClassroomSlot>[])
            ...?slot.rooms,
        }),
      );
    }

    final refreshButton = CampusRefreshButton(
      tooltip: '刷新空教室',
      isLoading: state.isLoading,
      onPressed: refresh,
    );

    return Scaffold(
      appBar: tablet
          ? AppBar(
              title: const CampusPageTitle('空教室'),
              actions: [refreshButton],
            )
          : null,
      body: SafeArea(
        child: CampusPanes(
          leading: true,
          gap: 0,
          sideWidth: (width) => (width * .32).clamp(226.0, 330.0),
          side: tablet
              ? ListView(
                  primary: false,
                  key: const PageStorageKey('classroom-filters'),
                  padding: const EdgeInsets.fromLTRB(16, 8, 0, 24),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const CampusSectionHeading('查询条件'),
                            const SizedBox(height: 12),
                            const Text('日期'),
                            datePicker(expanded: true),
                            const SizedBox(height: 12),
                            const Text('教学楼'),
                            DropdownButton<CampusBuilding>(
                              isExpanded: true,
                              value: view.building,
                              items: [
                                for (final building in CampusBuilding.values)
                                  DropdownMenuItem(
                                    value: building,
                                    child: Text(building.label),
                                  ),
                              ],
                              onChanged: (value) {
                                if (value != null) changeBuilding(value);
                              },
                            ),
                            const SizedBox(height: 14),
                            ClassroomFilterControls(
                              floors: floors,
                              value: applied,
                              onChanged: filterController.apply,
                            ),
                            const SizedBox(height: 14),
                            OutlinedButton(
                              onPressed: applied.isActive
                                  ? filterController.clear
                                  : null,
                              child: const Text('重置筛选'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                )
              : null,
          main: ListView(
            key: const PageStorageKey('classroom-results'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            children: [
              if (tablet) ...[
                CampusSectionHeading(view.building.label),
                const SizedBox(height: 5),
              ] else ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: BackButton(
                    style: IconButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      minimumSize: const Size.square(36),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.only(left: 1),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const CampusPageTitle('空教室'),
                          const SizedBox(height: 4),
                          datePicker(),
                        ],
                      ),
                    ),
                    refreshButton,
                  ],
                ),
                const SizedBox(height: 8),
                CampusSegmentedPicker<CampusBuilding>(
                  values: CampusBuilding.values,
                  selected: view.building,
                  labelOf: (building) => building.label,
                  onChanged: changeBuilding,
                ),
                const SizedBox(height: 8),
              ],
              if (updated != null)
                Text('数据更新于 ${_collectionTime(updated)}', style: caption),
              if (building.status == ClassroomBuildingStatus.partial)
                Text('部分时段数据未更新', style: caption),
              if (slots != null &&
                  building.status == ClassroomBuildingStatus.unavailable)
                Text('此楼栋所选日期的时段数据均不可用', style: caption),
              if (state.isLoading) Text('正在更新空教室数据', style: caption),
              if (state.failure case final failure?)
                Text(failure.publicLabel, style: caption),
              if (state.refreshFailed && state.snapshot != null)
                Text(
                  updated != null
                      ? '更新失败，正在显示已有记录'
                      : '更新失败，快照生成于 ${_collectionTime(state.snapshot!.generatedAt)}',
                  style: caption,
                ),
              const SizedBox(height: 10),
              if (slots != null && displaySchedule != null)
                ..._schedule(
                  slots: slots,
                  schedule: displaySchedule,
                  now: now,
                  view: view,
                  status: building.status,
                  selectTable: selection.selectTable,
                  filter: applied,
                  floors: floors,
                  result: result,
                  inlineFilter: tablet,
                )
              else if (state.isLoading)
                DataPanel<void>(
                  value: const AsyncLoading(),
                  retry: refresh,
                  builder: (_) => const SizedBox.shrink(),
                )
              else
                StatePanel(
                  '空教室数据暂不可用',
                  state.refreshFailed ? '请稍后重试。' : '所选日期和楼栋暂无可用数据，请稍后重试。',
                  icon: Icons.meeting_room_outlined,
                  action: OutlinedButton(
                    onPressed: refresh,
                    child: const Text('重试'),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                '数据由 NEUQ One Data 提供，来源于学校教务系统，仅供参考，实际教室安排以学校通知为准。',
                style: caption,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFilter({
    required List<int> floors,
    required ClassroomFilter current,
  }) async {
    final applied = await showClassroomFilterSheet(
      context,
      floors: floors,
      initial: current,
    );
    if (applied == null || !mounted) return;
    ref.read(classroomFilterProvider.notifier).apply(applied);
  }

  List<Widget> _schedule({
    required Map<int, ClassroomSlot> slots,
    required ClassroomSchedule schedule,
    required DateTime now,
    required ClassroomView view,
    required ClassroomBuildingStatus status,
    required ValueChanged<bool> selectTable,
    required ClassroomFilter filter,
    required List<int> floors,
    required ClassroomFilterResult? result,
    required bool inlineFilter,
  }) {
    final groupByFloor = floors.isNotEmpty;
    final matched = result?.rooms.toSet();
    final controller = ref.read(classroomFilterProvider.notifier);
    void openFilter() => _openFilter(floors: floors, current: filter);
    return [
      Row(
        children: [
          Expanded(child: CampusSectionHeading(view.table ? '教室空闲表' : '分时段查询')),
          _ScheduleViewToggle(showTable: view.table, onChanged: selectTable),
          if (!inlineFilter) ...[
            const SizedBox(width: 8),
            _FilterButton(
              active: filter.isActive,
              count: filter.conditionCount,
              onPressed: openFilter,
            ),
          ],
        ],
      ),
      if (filter.isActive && result != null) ...[
        const SizedBox(height: 8),
        _FilterSummary(
          filter: filter,
          result: result,
          onRemoveFloor: controller.removeFloor,
          onRemovePeriod: controller.removePeriod,
          onClear: controller.clear,
        ),
      ],
      const SizedBox(height: 11),
      if (status == ClassroomBuildingStatus.historical)
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text('此楼栋所选日期的已有记录均已过期，暂无法确认空闲时段。'),
        ),
      if (result != null && result.isEmpty)
        StatePanel(
          '没有符合条件的教室',
          '当前筛选没有匹配的教室，可以调整条件或清除筛选。',
          icon: Icons.filter_alt_off_outlined,
          action: OutlinedButton(
            onPressed: inlineFilter ? controller.clear : openFilter,
            child: Text(inlineFilter ? '清除筛选' : '调整筛选'),
          ),
        )
      else if (view.table)
        _ClassroomTable(
          schedule: schedule,
          slots: slots,
          groupByFloor: groupByFloor,
          matchedRooms: result?.rooms,
        )
      else ...[
        _RoomLegend(showHistory: schedule.historicalPeriods.isNotEmpty),
        const SizedBox(height: 14),
        for (final start in schedule.groupStarts)
          _periodGroup(
            schedule,
            slots[start],
            start,
            now,
            groupByFloor,
            matched: matched,
          ),
      ],
    ];
  }

  Widget _periodGroup(
    ClassroomSchedule schedule,
    ClassroomSlot? slot,
    int start,
    DateTime now,
    bool groupByFloor, {
    Set<String>? matched,
  }) {
    final end = start + schedule.periodsPerGroup - 1;
    final status = slot?.statusAt(now) ?? ClassroomSlotStatus.unavailable;
    final historical = status == ClassroomSlotStatus.stale;
    final collected = slot?.collectedAt;
    final free = schedule.forPeriod(start) ?? const <FreeClassroom>[];
    final rooms = matched == null
        ? free
        : [
            for (final room in free)
              if (matched.contains(room.name)) room,
          ];
    final empty = switch (status) {
      ClassroomSlotStatus.unavailable => '当前时段暂无可用数据',
      ClassroomSlotStatus.stale when free.isEmpty => '上次采集时未发现空教室',
      _ when matched != null => '该时段没有匹配的空闲教室',
      _ => '这一时段暂无空教室',
    };
    final timestamp = collected == null
        ? null
        : '采集于 ${_collectionTime(collected)}';
    return _PeriodCard(
      title: '$start–$end 节',
      time:
          '${clockLabel(neuqPeriods[start - 1].start)}–${clockLabel(neuqPeriods[end - 1].end)}',
      rooms: rooms,
      empty: empty,
      timestamp: timestamp,
      historical: historical,
      historicalTags: {
        for (final availability in ClassroomAvailability.values)
          if (schedule.usesHistoricalData(start, availability)) availability,
      },
      groupByFloor: groupByFloor,
    );
  }

  String _collectionTime(DateTime instant) {
    final time = instant.toUtc().add(campusOffset);
    final clock = clockLabel(time.hour * 60 + time.minute);
    return calendarDate(time) == _today ? clock : '${shortDate(time)} $clock';
  }
}

class _ScheduleViewToggle extends StatelessWidget {
  const _ScheduleViewToggle({required this.showTable, required this.onChanged});

  final bool showTable;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glass = theme.extension<GlassPalette>();
    final items = [
      (false, Icons.format_list_bulleted, '时间轴视图'),
      (true, Icons.grid_on, '表格视图'),
    ];
    if (glass != null) {
      return SizedBox(
        width: 92,
        height: 40,
        child: LiquidGlassSlidingControl(
          index: showTable ? 1 : 0,
          count: 2,
          onSelected: (index) => onChanged(index == 1),
          trackRadius: 999,
          lensRadius: 999,
          padding: const EdgeInsets.all(3),
          child: Row(
            children: [
              for (final (itemIndex, (table, icon, label)) in items.indexed)
                Expanded(
                  child: Semantics(
                    selected: showTable == table,
                    child: Tooltip(
                      message: label,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => onChanged(table),
                        child: Center(
                          child: Builder(
                            builder: (context) {
                              final slotState = LiquidGlassSlotScope.stateOf(
                                context,
                                itemIndex,
                              );
                              final activeColor = liquidGlassActiveAccent(
                                context,
                              );
                              final idleColor = colors.onSurface.withValues(
                                alpha: .64,
                              );
                              final color = slotState != null
                                  ? Color.lerp(
                                      idleColor,
                                      activeColor,
                                      slotState.proximity,
                                    )!
                                  : (showTable == table
                                        ? activeColor
                                        : idleColor);
                              final scale =
                                  (slotState != null &&
                                      !CampusMotion.disabled(context))
                                  ? 1.0 +
                                        0.08 *
                                            slotState.proximity *
                                            slotState.press
                                  : 1.0;
                              return Transform.scale(
                                scale: scale,
                                child: Icon(icon, size: 19, color: color),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Material(
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (table, icon, label) in items)
              Semantics(
                selected: showTable == table,
                child: IconButton(
                  tooltip: label,
                  onPressed: () => onChanged(table),
                  icon: Icon(icon, size: 19),
                  style: IconButton.styleFrom(
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size(42, 32),
                    foregroundColor: showTable == table
                        ? colors.primary
                        : colors.onSurfaceVariant,
                    backgroundColor: showTable == table
                        ? colors.surface
                        : Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

const _roomStatuses = {
  ClassroomAvailability.allDay: '全天空闲',
  ClassroomAvailability.partial: '本时段空闲',
  ClassroomAvailability.nextBooked: '下一时段占用',
};

(Color, Color) _roomColors(ColorScheme colors, ClassroomAvailability status) {
  final dark = colors.brightness == Brightness.dark;
  return switch (status) {
    ClassroomAvailability.allDay => (colors.primaryContainer, colors.primary),
    ClassroomAvailability.partial =>
      dark
          ? (const Color(0xFF303B4A), const Color(0xFFBDC9DB))
          : (const Color(0xFFEEF1F6), const Color(0xFF54647D)),
    ClassroomAvailability.nextBooked =>
      dark
          ? (const Color(0xFF522E38), const Color(0xFFFFAAA7))
          : (const Color(0xFFFCE4E3), const Color(0xFFA53232)),
  };
}

class _RoomLegend extends StatelessWidget {
  const _RoomLegend({required this.showHistory});

  final bool showHistory;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 13,
      runSpacing: 6,
      children: [
        for (final entry in _roomStatuses.entries)
          SizedBox(
            width: 107,
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: _roomColors(colors, entry.key).$2,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    entry.value,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (showHistory)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.history_rounded,
                size: 12,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Text(
                '历史记录 · 仅供参考',
                style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
              ),
            ],
          ),
      ],
    );
  }
}

class _PeriodCard extends StatelessWidget {
  const _PeriodCard({
    required this.title,
    required this.time,
    required this.rooms,
    required this.empty,
    required this.timestamp,
    required this.historical,
    required this.historicalTags,
    required this.groupByFloor,
  });

  final String title;
  final String time;
  final List<FreeClassroom> rooms;
  final String empty;
  final String? timestamp;
  final bool historical;
  final Set<ClassroomAvailability> historicalTags;
  final bool groupByFloor;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 11, color: colors.onSurfaceVariant);
    final byFloor = <int?, List<FreeClassroom>>{};
    for (final room in rooms) {
      final floor = groupByFloor ? classroomRoomFloor(room.name) : null;
      (byFloor[floor] ??= []).add(room);
    }
    final floors = byFloor.keys.toList()
      ..sort((a, b) => (a ?? 100).compareTo(b ?? 100));
    final timeLabel = Text(time, style: muted);
    return Stack(
      children: [
        Positioned(
          top: 17,
          bottom: 0,
          left: 12,
          width: 1,
          child: ColoredBox(
            color: colors.brightness == Brightness.dark
                ? const Color(0xFF3A4D68)
                : const Color(0xFFCCD7EC),
          ),
        ),
        Positioned(
          left: 7,
          top: 12,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: CampusPalette.of(context).brand,
              shape: BoxShape.circle,
            ),
            child: const SizedBox.square(dimension: 11),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 28, bottom: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 9, 16, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (timestamp case final note?)
                        Tooltip(message: note, child: timeLabel)
                      else
                        timeLabel,
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Divider(height: 1),
                  const SizedBox(height: 8),
                  if (historical) ...[
                    Text(
                      '数据已过期，仅供参考${timestamp == null ? '' : ' · $timestamp'}',
                      style: muted,
                    ),
                    const SizedBox(height: 6),
                  ],
                  if (floors.isEmpty)
                    Text(empty, style: muted)
                  else
                    for (final (index, floor) in floors.indexed)
                      Padding(
                        padding: EdgeInsets.only(top: index == 0 ? 0 : 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (groupByFloor)
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 4,
                                  right: 7,
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 32,
                                  ),
                                  child: Text(
                                    floor == null ? '其他' : '$floor层',
                                    style: muted.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            Expanded(
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 5,
                                children: [
                                  for (final room in byFloor[floor]!)
                                    _RoomTag(
                                      room,
                                      historical: historicalTags.contains(
                                        room.availability,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RoomTag extends StatelessWidget {
  const _RoomTag(this.room, {required this.historical});

  final FreeClassroom room;
  final bool historical;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (background, foreground) = _roomColors(colors, room.availability);
    return Semantics(
      label:
          '${room.name}，${historical ? '历史记录，' : ''}${_roomStatuses[room.availability]}',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(7),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 26),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (historical) ...[
                  Icon(Icons.history_rounded, size: 12, color: foreground),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    room.name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: foreground,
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

class _ClassroomTable extends StatelessWidget {
  const _ClassroomTable({
    required this.schedule,
    required this.slots,
    required this.groupByFloor,
    this.matchedRooms,
  });

  final ClassroomSchedule schedule;
  final Map<int, ClassroomSlot> slots;
  final bool groupByFloor;

  /// 筛选结果。为 null 时展示当天所有有记录的教室。
  final List<String>? matchedRooms;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final freeColor = CampusPalette.of(context).availability;
    final unknownColor = dark
        ? const Color(0xFF3B4759)
        : const Color(0xFFDCE1E9);
    final rowColor = dark ? const Color(0xFF202A38) : Colors.white;
    final altColor = dark ? const Color(0xFF25303F) : const Color(0xFFF7F8FB);
    final headerColor = dark
        ? const Color(0xFF283444)
        : const Color(0xFFE8EDF5);
    final line = BorderSide(
      color: dark ? const Color(0xFF344154) : const Color(0xFFE0E5ED),
    );
    final periods = schedule.groupStarts.toList();
    int floor(String room) =>
        groupByFloor ? classroomRoomFloor(room) ?? 100 : 0;
    final rooms =
        matchedRooms ??
        ({for (final slot in slots.values) ...?slot.rooms}.toList()
          ..sort((a, b) {
            final order = floor(a).compareTo(floor(b));
            return order == 0 ? a.compareTo(b) : order;
          }));
    const columns = {0: FixedColumnWidth(64)};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DefaultTextStyle.merge(
          style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          child: Wrap(
            spacing: 13,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _MatrixLegendItem(color: freeColor, label: '空闲'),
              const Text('空白 · 非空闲'),
              if (schedule.historicalPeriods.isNotEmpty)
                const Text('历史列 · 仅供参考'),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: constraints.maxWidth.clamp(328.0, double.infinity),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Table(
                      columnWidths: columns,
                      border: TableBorder(bottom: line, verticalInside: line),
                      children: [
                        TableRow(
                          decoration: BoxDecoration(color: headerColor),
                          children: [
                            const _TableLabel('教室', header: true),
                            for (final period in periods)
                              _TableLabel(
                                '$period–${period + schedule.periodsPerGroup - 1}',
                                header: true,
                                historicalAt:
                                    schedule.historicalPeriods.contains(period)
                                    ? slots[period]?.collectedAt
                                    : null,
                              ),
                          ],
                        ),
                      ],
                    ),
                    if (rooms.isEmpty)
                      ColoredBox(
                        color: rowColor,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            !schedule.complete
                                ? '暂无可用教室记录'
                                : schedule.historicalPeriods.isNotEmpty
                                ? '上次采集时未发现空教室'
                                : '所选日期暂无空教室',
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: CampusWindow.of(context).hasRail
                              ? (MediaQuery.sizeOf(context).height * .67).clamp(
                                  180.0,
                                  720.0,
                                )
                              : (MediaQuery.sizeOf(context).height * .46).clamp(
                                  180.0,
                                  400.0,
                                ),
                        ),
                        child: SingleChildScrollView(
                          primary: false,
                          child: Table(
                            columnWidths: columns,
                            border: TableBorder(
                              bottom: line,
                              horizontalInside: line,
                              verticalInside: line,
                            ),
                            children: [
                              for (final (index, room) in rooms.indexed)
                                TableRow(
                                  decoration: BoxDecoration(
                                    color: index.isEven ? rowColor : altColor,
                                    border:
                                        index > 0 &&
                                            floor(room) !=
                                                floor(rooms[index - 1])
                                        ? Border(top: line.copyWith(width: 2))
                                        : null,
                                  ),
                                  children: [
                                    _TableLabel(room),
                                    for (final period in periods)
                                      TableCell(
                                        verticalAlignment:
                                            TableCellVerticalAlignment.fill,
                                        child: _AvailabilityCell(
                                          room: room,
                                          period: period,
                                          available: schedule
                                              .freeByPeriod[period]
                                              ?.contains(room),
                                          historical: schedule.historicalPeriods
                                              .contains(period),
                                          freeColor: freeColor,
                                          unknownColor: unknownColor,
                                        ),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TableLabel extends StatelessWidget {
  const _TableLabel(this.label, {this.header = false, this.historicalAt});

  final String label;
  final bool header;
  final DateTime? historicalAt;

  @override
  Widget build(BuildContext context) {
    final lastCollected = historicalAt;
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: header ? 42 : 36),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: header ? 11 : 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (lastCollected != null)
                Text(
                  '历史',
                  style: TextStyle(
                    fontSize: 10,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return lastCollected == null
        ? content
        : Tooltip(
            message: '上次采集于 ${campusDateTimeLabel(lastCollected)}',
            child: content,
          );
  }
}

class _AvailabilityCell extends StatelessWidget {
  const _AvailabilityCell({
    required this.room,
    required this.period,
    required this.available,
    required this.historical,
    required this.freeColor,
    required this.unknownColor,
  });

  final String room;
  final int period;
  final bool? available;
  final bool historical;
  final Color freeColor;
  final Color unknownColor;

  @override
  Widget build(BuildContext context) {
    final status = switch (available) {
      true => '空闲',
      false => '非空闲',
      null => '暂无有效数据',
    };
    return Semantics(
      label: '$room，第 $period 节开始，${historical ? '历史记录，' : ''}$status',
      excludeSemantics: true,
      child: available == false
          ? const SizedBox.expand()
          : Padding(
              padding: const EdgeInsets.all(2),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: available == true ? freeColor : unknownColor,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: available == null
                    ? const Center(
                        child: Text(
                          '?',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      )
                    : const SizedBox.expand(),
              ),
            ),
    );
  }
}

class _MatrixLegendItem extends StatelessWidget {
  const _MatrixLegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
        child: const SizedBox(width: 16, height: 12),
      ),
      const SizedBox(width: 5),
      Text(label),
    ],
  );
}

class _FilterButton extends StatelessWidget {
  const _FilterButton({
    required this.active,
    required this.count,
    required this.onPressed,
  });

  final bool active;
  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = active ? colors.primary : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: active,
      label: active ? '筛选已启用，共 $count 个条件' : '筛选',
      excludeSemantics: true,
      child: Material(
        key: const ValueKey('classroom-filter-button'),
        color: active ? colors.primaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.tune_rounded, size: 17, color: foreground),
                  const SizedBox(width: 5),
                  Text(
                    active ? '筛选 $count' : '筛选',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: foreground,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FilterSummary extends StatelessWidget {
  const _FilterSummary({
    required this.filter,
    required this.result,
    required this.onRemoveFloor,
    required this.onRemovePeriod,
    required this.onClear,
  });

  final ClassroomFilter filter;
  final ClassroomFilterResult result;
  final ValueChanged<int> onRemoveFloor;
  final ValueChanged<int> onRemovePeriod;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final caption = TextStyle(
      fontSize: 11,
      height: 1.5,
      color: colors.onSurfaceVariant,
    );
    final unknown = result.unknownPeriods.map(classroomPeriodLabel).join('、');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final floor in filter.floorList)
              _ConditionChip(
                key: ValueKey('classroom-filter-chip-floor-$floor'),
                label: '$floor层',
                onRemove: () => onRemoveFloor(floor),
              ),
            for (final period in filter.periodList)
              _ConditionChip(
                key: ValueKey('classroom-filter-chip-period-$period'),
                label:
                    '${classroomPeriodLabel(period)}${filter.filterOf(period).label}',
                onRemove: () => onRemovePeriod(period),
              ),
            TextButton(
              key: const ValueKey('classroom-filter-clear'),
              onPressed: onClear,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
                foregroundColor: colors.onSurfaceVariant,
              ),
              child: const Text(
                '清除全部',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          '匹配 ${result.count} 间教室',
          style: caption.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (unknown.isNotEmpty) Text('$unknown缺少有效数据，未参与筛选', style: caption),
        if (result.relyOnKnownRooms)
          Text('非空闲按已有记录的教室判断，结果可能不完整', style: caption),
      ],
    );
  }
}

class _ConditionChip extends StatelessWidget {
  const _ConditionChip({
    super.key,
    required this.label,
    required this.onRemove,
  });

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: '$label，点击移除',
      excludeSemantics: true,
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(7),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onRemove,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(9, 4, 7, 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  Icons.close_rounded,
                  size: 13,
                  color: colors.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
