import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/classroom_filters.dart';

/// 空教室高级筛选的当前条件。
///
/// 只保存在内存中：切换页面后保留，重启应用回到「不限」。筛选完全在本地完成，
/// 不会修改快照、缓存或产生网络请求。
final classroomFilterProvider =
    NotifierProvider<ClassroomFilterController, ClassroomFilter>(
      ClassroomFilterController.new,
    );

class ClassroomFilterController extends Notifier<ClassroomFilter> {
  @override
  ClassroomFilter build() => ClassroomFilter();

  void apply(ClassroomFilter filter) {
    if (filter == state) return;
    state = filter;
  }

  void clear() => apply(ClassroomFilter());

  void removeFloor(int floor) => apply(state.withoutFloor(floor));

  void removePeriod(int period) => apply(state.withoutPeriod(period));

  /// 切换楼栋后丢弃不适用于新楼栋的楼层条件。
  void retainFloors(Iterable<int> floors) => apply(state.retainFloors(floors));
}
