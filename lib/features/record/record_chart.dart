import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/record/play_record.dart';

/// How often something was played over time. Pressing a bar goes into it, or
/// for a day, tells its number.
class RecordChart extends StatefulWidget {
  const new(this.bars, {required this.onOpen, super.key});

  final List<RecordBar> bars;
  final void Function(Period) onOpen;

  @override
  State<RecordChart> createState() => _RecordChartState();
}

class _RecordChartState extends State<RecordChart> {
  int? _selected;

  static String _tell(RecordBar bar) => '${bar.label}${bar.unit} ${bar.count}回';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bars = widget.bars;
    final highest = bars.map((b) => b.count).reduce(max);
    final selected = _selected;
    // Of days there are too many to name each.
    final step = bars.length > 12 ? 7 : 1;

    Widget column(int i) {
      final bar = bars[i];
      return Expanded(
        child: Semantics(
          button: true,
          label: _tell(bar),
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => bar.period == null
                ? setState(() => _selected = i)
                : widget.onOpen(bar.period!),
            child: Column(
              children: [
                SizedBox(
                  height: 120,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: FractionallySizedBox(
                      heightFactor: bar.count / highest,
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 24),
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: selected == null || selected == i
                              ? colors.primary
                              : colors.primary.withValues(alpha: 0.4),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Divider(height: 1, color: colors.outlineVariant),
                const SizedBox(height: 4),
                // May be wider than its bar.
                OverflowBox(
                  maxWidth: 60,
                  fit: OverflowBoxFit.deferToChild,
                  child: Text(
                    i % step == 0 ? bar.label : '',
                    maxLines: 1,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text(
          selected != null
              ? _tell(bars[selected])
              : '最も多い${bars.first.unit}：'
                    '${_tell(bars.firstWhere((b) => b.count == highest))}',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (var i = 0; i < bars.length; i++) column(i)],
        ),
      ],
    );
  }
}
