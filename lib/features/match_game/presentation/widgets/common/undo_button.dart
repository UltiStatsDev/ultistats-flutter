import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ultistats/features/match_game/domain/match_action.dart';
import 'package:ultistats/features/match_game/presentation/providers/match_game_notifier.dart';
import 'package:ultistats/features/matches/domain/entities/match_detail.dart';

/// Кнопка отмены последнего действия матча.
///
/// Отмена доступна только один раз: после отката кнопка гаснет до следующего
/// действия. Состояние откатывается сразу, а удаление события на сервере
/// уходит в очередь в фоне.
class UndoButton extends ConsumerWidget {
  const UndoButton({super.key, required this.match});

  /// Ширина кнопки. Экран оставляет столько же места слева, чтобы счёт был
  /// ровно по центру.
  static const width = 48.0;

  final MatchDetail match;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Пересчитываем доступность отмены после каждого изменения игры.
    ref.watch(matchGameProvider(match));
    final notifier = ref.read(matchGameProvider(match).notifier);

    return SizedBox(
      width: width,
      height: width,
      child: IconButton(
        onPressed: notifier.canUndo
            ? () => notifier.dispatch(const UndoLastAction())
            : null,
        tooltip: 'Отменить последнее действие',
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(),
        icon: const Icon(Icons.undo),
        disabledColor: Theme.of(context).disabledColor,
      ),
    );
  }
}
