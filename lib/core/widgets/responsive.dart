import 'package:material_ui/material_ui.dart';

enum CampusWindow {
  compact,
  medium,
  expanded;

  static CampusWindow of(BuildContext context) =>
      forWidth(MediaQuery.sizeOf(context).width);

  static CampusWindow forWidth(double width) {
    if (width >= 840) return expanded;
    if (width >= 600) return medium;
    return compact;
  }

  bool get hasRail => this != compact;
  bool get hasPanes => this == expanded;
}

/// Keep the main subtree mounted when a window gains or loses a pane.
class CampusPanes extends StatelessWidget {
  const CampusPanes({
    super.key,
    required this.main,
    this.side,
    this.sideWidth,
    this.leading = false,
    this.gap = 16,
  });

  final Widget main;
  final Widget? side;
  final double Function(double width)? sideWidth;
  final bool leading;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final side = this.side;
      final width =
          sideWidth?.call(constraints.maxWidth) ??
          (constraints.maxWidth * .34).clamp(240.0, 440.0);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (leading && side != null) ...[
            SizedBox(width: width, child: side),
            SizedBox(width: gap),
          ],
          Expanded(key: const ValueKey('main pane'), child: main),
          if (!leading && side != null) ...[
            SizedBox(width: gap),
            SizedBox(width: width, child: side),
          ],
        ],
      );
    },
  );
}

class CampusContentWidth extends StatelessWidget {
  const CampusContentWidth({
    super.key,
    required this.child,
    this.maxWidth = 760,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: CampusWindow.of(context).hasRail ? maxWidth : double.infinity,
      ),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}

class CampusCardGrid extends StatelessWidget {
  const CampusCardGrid({
    super.key,
    required this.children,
    required this.minCardWidth,
    required this.maxColumns,
    this.spacing = 10,
  });

  final List<Widget> children;
  final double minCardWidth;
  final int maxColumns;
  final double spacing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final columns =
          ((constraints.maxWidth + spacing) / (minCardWidth + spacing))
              .floor()
              .clamp(1, maxColumns);
      final width = (constraints.maxWidth - (columns - 1) * spacing) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}
