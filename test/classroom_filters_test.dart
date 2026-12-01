import 'package:flutter_test/flutter_test.dart';
import 'package:neuq_one/features/services/data/classroom_week_json.dart';
import 'package:neuq_one/features/services/domain/classroom_filters.dart';
import 'package:neuq_one/features/services/domain/classrooms.dart';

import 'fixtures/classroom_week.dart';

void main() {
  const known = {'101', '102', '601', '602'};

  ClassroomSlot slot(
    List<String> rooms, {
    ClassroomSlotStatus status = ClassroomSlotStatus.success,
    DateTime? expiresAt,
  }) => ClassroomSlot(
    status: status,
    rooms: rooms.toSet(),
    collectedAt: DateTime.utc(2026, 11, 25, 8, 19),
    expiresAt: expiresAt ?? DateTime.utc(2026, 11, 25, 9, 19),
  );

  ClassroomSchedule scheduleOf(Map<int, ClassroomSlot> slots) =>
      classroomScheduleAt(slots, classroomNow);

  ClassroomFilterResult filterOf(
    Map<int, ClassroomSlot> slots,
    ClassroomFilter filter,
  ) => filterClassrooms(scheduleOf(slots), filter, knownRooms: known);

  // 工学馆：601/602 在六楼，101/102 在一楼。
  Map<int, ClassroomSlot> engineering() => {
    1: slot(['101', '102', '601', '602']),
    3: slot(['101']),
    5: slot(['102', '601']),
    7: slot(['601']),
    9: slot(['102']),
    11: slot(['602']),
  };

  test('不限条件时返回全部已知教室', () {
    final result = filterOf(engineering(), ClassroomFilter());
    expect(result.rooms, ['101', '102', '601', '602']);
    expect(result.count, 4);
    expect(result.unknownPeriods, isEmpty);
    expect(result.relyOnKnownRooms, isFalse);
    expect(ClassroomFilter().isActive, isFalse);
  });

  test('楼层支持多选与自动恢复不限', () {
    var filter = ClassroomFilter();
    filter = filter.toggleFloor(6);
    expect(filter.floors, {6});
    expect(filter.isActive, isTrue);
    filter = filter.toggleFloor(1);
    expect(filter.floorList, [1, 6]);
    filter = filter.toggleFloor(6);
    expect(filter.floors, {1});
    filter = filter.toggleFloor(1);
    expect(filter.floors, isEmpty);
    expect(filter.isActive, isFalse);
    // 点击「不限」即清除所有具体楼层。
    expect(filter.toggleFloor(6).clearFloors().floors, isEmpty);
  });

  test('楼层之间为或，节次之间为与', () {
    final slots = engineering();
    expect(filterOf(slots, ClassroomFilter(floors: {1, 6})).rooms, [
      '101',
      '102',
      '601',
      '602',
    ]);
    expect(filterOf(slots, ClassroomFilter(floors: {6})).rooms, ['601', '602']);
    expect(filterOf(slots, ClassroomFilter(floors: {9})).rooms, isEmpty);

    expect(
      filterOf(
        slots,
        ClassroomFilter(periods: {1: ClassroomPeriodFilter.free}),
      ).rooms,
      ['101', '102', '601', '602'],
    );
    expect(
      filterOf(
        slots,
        ClassroomFilter(periods: {5: ClassroomPeriodFilter.free}),
      ).rooms,
      ['102', '601'],
    );
    final combined = ClassroomFilter(
      floors: {6},
      periods: {1: ClassroomPeriodFilter.free, 5: ClassroomPeriodFilter.free},
    );
    expect(filterOf(slots, combined).rooms, ['601']);
  });

  test('非空闲基于已知教室集合推断并提示可能不完整', () {
    final slots = engineering();
    final result = filterOf(
      slots,
      ClassroomFilter(periods: {3: ClassroomPeriodFilter.occupied}),
    );
    expect(result.rooms, ['102', '601', '602']);
    expect(result.relyOnKnownRooms, isTrue);
    expect(result.unknownPeriods, isEmpty);

    final empty = filterOf(
      slots,
      ClassroomFilter(periods: {5: ClassroomPeriodFilter.occupied}),
    );
    expect(empty.rooms, ['101', '602']);

    final combined = filterOf(
      slots,
      ClassroomFilter(
        periods: {
          1: ClassroomPeriodFilter.free,
          3: ClassroomPeriodFilter.occupied,
        },
      ),
    );
    expect(combined.rooms, ['102', '601', '602']);
    expect(combined.relyOnKnownRooms, isTrue);
  });

  test('过期、缺失与采集失败的节次不参与筛选，也不视为非空闲', () {
    final slots = {
      1: slot(['101', '102', '601', '602']),
      3: slot(const [], status: ClassroomSlotStatus.unavailable),
      5: slot(['601'], status: ClassroomSlotStatus.stale),
      7: slot(['601'], expiresAt: DateTime.utc(2026, 11, 25, 8)),
      9: slot(['102']),
      11: slot(['602']),
    };
    final schedule = scheduleOf(slots);
    expect(schedule.freeByPeriod.containsKey(3), isFalse);
    expect(schedule.freeByPeriod.containsKey(5), isFalse);
    expect(schedule.freeByPeriod.containsKey(7), isFalse);

    final result = filterClassrooms(
      schedule,
      ClassroomFilter(
        periods: {
          1: ClassroomPeriodFilter.free,
          3: ClassroomPeriodFilter.free,
          5: ClassroomPeriodFilter.occupied,
          7: ClassroomPeriodFilter.free,
        },
      ),
      knownRooms: known,
    );
    expect(result.unknownPeriods, [3, 5, 7]);
    // 只应用了 1–2 空闲；非空闲条件被跳过，因此不标记为可能不完整。
    expect(result.rooms, ['101', '102', '601', '602']);
    expect(result.relyOnKnownRooms, isFalse);
  });

  test('未参与筛选的节次缺少数据时不影响其他条件', () {
    final slots = {
      1: slot(['101']),
      3: slot(const [], status: ClassroomSlotStatus.unavailable),
      5: slot(const [], status: ClassroomSlotStatus.unavailable),
      7: slot(const [], status: ClassroomSlotStatus.unavailable),
      9: slot(['102']),
      11: slot(const [], status: ClassroomSlotStatus.unavailable),
    };
    final result = filterOf(
      slots,
      ClassroomFilter(periods: {9: ClassroomPeriodFilter.free}),
    );
    expect(result.unknownPeriods, isEmpty);
    expect(result.rooms, ['102']);
  });

  test('楼层选项按教室数据生成，三个楼栋使用同一规则', () {
    expect(classroomFloorOptions(['101', '207', 'G410']), [1, 2, 4]);
    expect(classroomFloorOptions(['210']), [2]);
    expect(classroomFloorOptions(['1062', '6001-A自习室A']), [1, 6]);
    expect(classroomFloorOptions(['101', '1201']), [1]);
    // 出现无法识别的编号时不提供楼层。
    expect(classroomFloorOptions(['101', '12']), isEmpty);
    expect(classroomFloorOptions(const <String>[]), isEmpty);
  });

  test('切换楼栋时丢弃不适用的楼层条件', () {
    final filter = ClassroomFilter(
      floors: {6},
      periods: {5: ClassroomPeriodFilter.free},
    );
    expect(
      filter.retainFloors([1, 2]),
      ClassroomFilter(periods: {5: ClassroomPeriodFilter.free}),
    );
    expect(filter.retainFloors([1, 6]), filter);
    expect(filter.retainFloors(const <int>[]), filter.clearFloors());
    expect(
      ClassroomFilter(periods: {5: ClassroomPeriodFilter.free})
          .retainFloors(const <int>[])
          .isActive,
      isTrue,
    );
  });

  test('重置清空全部楼层与节次条件', () {
    final filter = ClassroomFilter(
      floors: {1, 6},
      periods: {1: ClassroomPeriodFilter.free},
    );
    final cleared = filter.clearFloors().withoutPeriod(1);
    expect(cleared.isActive, isFalse);
    expect(cleared, ClassroomFilter());
    expect(filterOf(engineering(), cleared).rooms, [
      '101',
      '102',
      '601',
      '602',
    ]);
    // 「不限」不会作为条件保存。
    expect(
      ClassroomFilter(periods: {1: ClassroomPeriodFilter.any}),
      ClassroomFilter(),
    );
  });

  test('条件相等性与条件数量', () {
    expect(
      ClassroomFilter(floors: {1}, periods: {1: ClassroomPeriodFilter.free}),
      ClassroomFilter(periods: {1: ClassroomPeriodFilter.free}, floors: {1}),
    );
    expect(ClassroomFilter(floors: {1}), isNot(ClassroomFilter(floors: {2})));
    expect(
      ClassroomFilter(periods: {1: ClassroomPeriodFilter.free}),
      isNot(ClassroomFilter(periods: {1: ClassroomPeriodFilter.occupied})),
    );
    expect(
      ClassroomFilter(
        floors: {1, 6},
        periods: {3: ClassroomPeriodFilter.free},
      ).conditionCount,
      3,
    );
  });

  test('解析后的七日快照可直接筛选', () {
    final week = readClassroomWeek(classroomWeekBody());
    final slots =
        week.days[classroomToday]!.buildings[CampusBuilding.engineering]!;
    final rooms = <String>{for (final slot in slots.values) ...?slot.rooms};
    expect(rooms, {'101', '102', '207'});
    final schedule = classroomScheduleAt(slots, classroomNow);
    expect(
      filterClassrooms(
        schedule,
        ClassroomFilter(floors: {2}, periods: {1: ClassroomPeriodFilter.free}),
        knownRooms: rooms,
      ).rooms,
      ['207'],
    );
    expect(
      filterClassrooms(
        schedule,
        ClassroomFilter(periods: {5: ClassroomPeriodFilter.occupied}),
        knownRooms: rooms,
      ).rooms,
      ['101', '102', '207'],
    );
  });
}
