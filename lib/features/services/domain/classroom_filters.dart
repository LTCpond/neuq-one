import 'classrooms.dart';

/// 节次筛选状态：不限、空闲或非空闲。
enum ClassroomPeriodFilter {
  any('不限'),
  free('空闲'),
  occupied('非空闲');

  const ClassroomPeriodFilter(this.label);

  final String label;
}

/// 节次分组的显示名称，例如 `1–2 节`。
String classroomPeriodLabel(int period) => '$period–${period + 1} 节';

/// 空教室高级筛选条件。楼层为空表示不限，未列出的节次表示不限。
class ClassroomFilter {
  ClassroomFilter({
    Iterable<int> floors = const <int>[],
    Map<int, ClassroomPeriodFilter> periods =
        const <int, ClassroomPeriodFilter>{},
  }) : floors = Set<int>.unmodifiable(floors),
       periods = Map<int, ClassroomPeriodFilter>.unmodifiable({
         for (final entry in periods.entries)
           if (entry.value != ClassroomPeriodFilter.any) entry.key: entry.value,
       });

  final Set<int> floors;
  final Map<int, ClassroomPeriodFilter> periods;

  bool get isActive => floors.isNotEmpty || periods.isNotEmpty;

  /// 选中的楼层，升序。
  List<int> get floorList => floors.toList()..sort();

  /// 设置过条件的节次，升序。
  List<int> get periodList => periods.keys.toList()..sort();

  int get conditionCount => floors.length + periods.length;

  ClassroomPeriodFilter filterOf(int period) =>
      periods[period] ?? ClassroomPeriodFilter.any;

  /// 点击具体楼层：未选中则加入，已选中则取消。
  ClassroomFilter toggleFloor(int floor) => ClassroomFilter(
    floors: floors.contains(floor)
        ? (floors.toSet()..remove(floor))
        : {...floors, floor},
    periods: periods,
  );

  ClassroomFilter withoutFloor(int floor) => ClassroomFilter(
    floors: floors.where((value) => value != floor),
    periods: periods,
  );

  ClassroomFilter clearFloors() => ClassroomFilter(periods: periods);

  ClassroomFilter withPeriod(int period, ClassroomPeriodFilter filter) =>
      ClassroomFilter(floors: floors, periods: {...periods, period: filter});

  ClassroomFilter withoutPeriod(int period) =>
      withPeriod(period, ClassroomPeriodFilter.any);

  /// 丢弃不适用于当前楼栋或日期的楼层条件。
  ClassroomFilter retainFloors(Iterable<int> available) {
    if (floors.isEmpty) return this;
    final allowed = available.toSet();
    final kept = floors.where(allowed.contains).toSet();
    if (kept.length == floors.length) return this;
    return ClassroomFilter(floors: kept, periods: periods);
  }

  @override
  bool operator ==(Object other) =>
      other is ClassroomFilter &&
      _sameInts(floors, other.floors) &&
      _samePeriods(periods, other.periods);

  @override
  int get hashCode => Object.hashAll([
    Object.hashAll(floorList),
    for (final period in periodList) period,
    for (final period in periodList) periods[period],
  ]);

  @override
  String toString() => 'ClassroomFilter(floors: $floorList, periods: $periods)';
}

/// 高级筛选的结果。
class ClassroomFilterResult {
  const ClassroomFilterResult({
    required this.rooms,
    required this.unknownPeriods,
    required this.relyOnKnownRooms,
  });

  /// 匹配的教室名称，按楼层和编号排序。
  final List<String> rooms;

  /// 设置了条件但缺少有效数据、因而未参与筛选的节次。
  final List<int> unknownPeriods;

  /// 是否用「已知教室 − 空闲教室」推断非空闲。推断基于已有记录的教室集合。
  final bool relyOnKnownRooms;

  int get count => rooms.length;
  bool get isEmpty => rooms.isEmpty;
}

/// 根据教室编号动态生成楼层选项。
///
/// 三个楼栋使用同一套编号规则（见 [classroomRoomFloor]）。出现无法识别的编号时返回
/// 空列表，页面据此隐藏楼层筛选与楼层分组。
List<int> classroomFloorOptions(Iterable<String> rooms) {
  final floors = <int>{};
  for (final room in rooms) {
    final floor = classroomRoomFloor(room);
    if (floor == null) return const <int>[];
    floors.add(floor);
  }
  return floors.toList()..sort();
}

/// 在本地对快照应用筛选条件，不发起任何网络请求。
///
/// 楼层之间为「或」，节次之间为「与」。过期、缺失或采集失败的时段不参与筛选，
/// 并在 [ClassroomFilterResult.unknownPeriods] 中返回，绝不视为非空闲。
ClassroomFilterResult filterClassrooms(
  ClassroomSchedule schedule,
  ClassroomFilter filter, {
  required Set<String> knownRooms,
}) {
  final unknownPeriods = <int>[];
  final conditions = <ClassroomPeriodFilter>[];
  final freeByPeriod = <Set<String>>[];
  for (final period in filter.periodList) {
    final free = schedule.freeByPeriod[period];
    if (free == null) {
      unknownPeriods.add(period);
      continue;
    }
    conditions.add(filter.filterOf(period));
    freeByPeriod.add(free);
  }

  final rooms = <String>[
    for (final room in knownRooms)
      if (_matchesFloors(room, filter.floors) &&
          _matchesPeriods(room, conditions, freeByPeriod))
        room,
  ]..sort(_compareRooms);

  return ClassroomFilterResult(
    rooms: List<String>.unmodifiable(rooms),
    unknownPeriods: List<int>.unmodifiable(unknownPeriods),
    relyOnKnownRooms: conditions.contains(ClassroomPeriodFilter.occupied),
  );
}

bool _matchesFloors(String room, Set<int> floors) =>
    floors.isEmpty || floors.contains(classroomRoomFloor(room));

bool _matchesPeriods(
  String room,
  List<ClassroomPeriodFilter> conditions,
  List<Set<String>> freeByPeriod,
) {
  for (var index = 0; index < conditions.length; index++) {
    final free = freeByPeriod[index].contains(room);
    final matches = switch (conditions[index]) {
      ClassroomPeriodFilter.any => true,
      ClassroomPeriodFilter.free => free,
      ClassroomPeriodFilter.occupied => !free,
    };
    if (!matches) return false;
  }
  return true;
}

int _compareRooms(String a, String b) {
  final order = (classroomRoomFloor(a) ?? 100).compareTo(
    classroomRoomFloor(b) ?? 100,
  );
  return order == 0 ? a.compareTo(b) : order;
}

bool _sameInts(Set<int> a, Set<int> b) =>
    a.length == b.length && a.containsAll(b);

bool _samePeriods(
  Map<int, ClassroomPeriodFilter> a,
  Map<int, ClassroomPeriodFilter> b,
) =>
    a.length == b.length &&
    a.entries.every((entry) => b[entry.key] == entry.value);
