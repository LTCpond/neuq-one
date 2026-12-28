import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:neuq_one/core/theme/app_theme.dart';
import 'package:neuq_one/core/theme/liquid_glass.dart';
import 'package:neuq_one/core/widgets/campus_segmented_picker.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'segments share width and slide the cobalt selection in $brightness',
      (tester) async {
        var selected = '成绩';
        await tester.pumpWidget(
          MaterialApp(
            theme: appTheme(brightness),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => CampusSegmentedPicker<String>(
                  values: const ['成绩', '培养方案', '考试安排'],
                  selected: selected,
                  labelOf: (value) => value,
                  onChanged: (value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        );

        final widths = [
          for (final label in ['成绩', '培养方案', '考试安排'])
            tester
                .getSize(
                  find
                      .ancestor(
                        of: find.text(label),
                        matching: find.byType(InkWell),
                      )
                      .first,
                )
                .width,
        ];
        expect(widths[0], closeTo(widths[1], .01));
        expect(widths[1], closeTo(widths[2], .01));

        final thumbFinder = find.byKey(
          const ValueKey('campus-segmented-thumb'),
        );
        final thumb = tester.widget<DecoratedBox>(thumbFinder);
        expect((thumb.decoration as BoxDecoration).color, campusBlue);
        expect(
          tester.getCenter(thumbFinder).dx,
          closeTo(tester.getCenter(find.text('成绩')).dx, 1),
        );

        Color? textColorOf(String label) => tester
            .widget<AnimatedDefaultTextStyle>(
              find
                  .ancestor(
                    of: find.text(label),
                    matching: find.byType(AnimatedDefaultTextStyle),
                  )
                  .first,
            )
            .style
            .color;

        expect(textColorOf('成绩'), Colors.white);
        expect(
          textColorOf('培养方案'),
          Theme.of(tester.element(find.text('培养方案')))
              .colorScheme
              .onSurfaceVariant,
        );

        await tester.tap(find.text('考试安排'));
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(thumbFinder).dx,
          closeTo(tester.getCenter(find.text('考试安排')).dx, 1),
        );
        expect(textColorOf('考试安排'), Colors.white);
        expect(
          textColorOf('成绩'),
          Theme.of(tester.element(find.text('成绩')))
              .colorScheme
              .onSurfaceVariant,
        );
      },
    );

    testWidgets(
      'segments render translucent glass track and lens in Liquid Glass $brightness',
      (tester) async {
        var selected = '成绩';
        await tester.pumpWidget(
          MaterialApp(
            theme: liquidGlassTheme(brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: Builder(
                builder: (context) => glassEnvironment(context, child),
              ),
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => CampusSegmentedPicker<String>(
                  values: const ['成绩', '培养方案', '考试安排'],
                  selected: selected,
                  labelOf: (value) => value,
                  onChanged: (value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(LiquidGlassSlidingControl), findsOneWidget);
        final thumbFinder = find.byKey(
          const ValueKey('campus-segmented-thumb'),
        );
        expect(
          tester.getCenter(thumbFinder).dx,
          closeTo(tester.getCenter(find.text('成绩')).dx, 1),
        );

        await tester.tap(find.text('培养方案'));
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(thumbFinder).dx,
          closeTo(tester.getCenter(find.text('培养方案')).dx, 1),
        );

        // Dragging horizontally scrubs selection across segments like iOS glass pills.
        final start = tester.getCenter(find.text('培养方案'));
        final end = tester.getCenter(find.text('考试安排'));
        await tester.dragFrom(start, Offset(end.dx - start.dx, 0));
        await tester.pumpAndSettle();
        expect(selected, '考试安排');
        expect(
          tester.getCenter(thumbFinder).dx,
          closeTo(tester.getCenter(find.text('考试安排')).dx, 1),
        );
      },
    );

    testWidgets(
      'Liquid Glass spring flight and rubber-band overdrag settle cleanly in $brightness',
      (tester) async {
        var selected = '成绩';
        await tester.pumpWidget(
          MaterialApp(
            theme: liquidGlassTheme(brightness),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => CampusSegmentedPicker<String>(
                  values: const ['成绩', '培养方案', '考试安排'],
                  selected: selected,
                  labelOf: (value) => value,
                  onChanged: (value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        );

        final thumbFinder = find.byKey(
          const ValueKey('campus-segmented-thumb'),
        );
        final activeAccent = liquidGlassActiveAccent(
          tester.element(find.text('成绩')),
        );
        Color? textColorOf(String label) => tester
            .widget<AnimatedDefaultTextStyle>(
              find
                  .ancestor(
                    of: find.text(label),
                    matching: find.byType(AnimatedDefaultTextStyle),
                  )
                  .first,
            )
            .style
            .color;

        // Initial selected segment is illuminated with the liquid active accent.
        expect(textColorOf('成绩'), activeAccent);

        // Tapping a distant segment flies via spring physics and settles cleanly.
        await tester.tap(find.text('考试安排'));
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pumpAndSettle();
        expect(selected, '考试安排');
        expect(textColorOf('考试安排'), activeAccent);
        expect(
          tester.getCenter(thumbFinder).dx,
          closeTo(tester.getCenter(find.text('考试安排')).dx, 1),
        );

        // Overdragging past the right edge rebounds cleanly back to the last slot.
        final endCenter = tester.getCenter(find.text('考试安排'));
        await tester.dragFrom(endCenter, const Offset(120, 0));
        await tester.pumpAndSettle();
        expect(selected, '考试安排');
        expect(
          tester.getCenter(thumbFinder).dx,
          closeTo(tester.getCenter(find.text('考试安排')).dx, 1),
        );
      },
    );
  }
}
