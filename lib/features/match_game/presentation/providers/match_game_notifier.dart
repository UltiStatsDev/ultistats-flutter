import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:ultistats/core/di.dart';
import 'package:ultistats/core/logging/app_logger.dart';
import 'package:ultistats/features/match_game/data/match_session.dart';
import 'package:ultistats/features/match_game/domain/match_action.dart';
import 'package:ultistats/features/match_game/domain/match_game_engine.dart';
import 'package:ultistats/features/match_game/domain/match_game_state.dart';
import 'package:ultistats/features/matches/domain/entities/match_detail.dart';
import 'package:ultistats/features/matches/presentation/providers/match_detail/match_detail_notifier.dart';
import 'package:ultistats/features/matches/presentation/providers/match_list/matches_list_notifier.dart';

import 'match_timer_notifier.dart';

part 'match_game_notifier.g.dart';

@riverpod
class MatchGameNotifier extends _$MatchGameNotifier {
  static const _engine = MatchGameEngine();

  /// Точка отмены: состояние до последнего действия и операция отправки его
  /// события. `opId == null`, если действие не создавало событий.
  ///
  /// Живёт только до одной отмены.
  ({MatchGameState state, String? opId})? _undoPoint;

  @override
  MatchGameState build(MatchDetail match) {
    final initialElapsed = match.startedAt != null
        ? DateTime.now().difference(match.startedAt!)
        : Duration.zero;

    Future.microtask(() {
      ref
          .read(matchTimerProvider(match.id).notifier)
          .start(initialDuration: initialElapsed);
    });

    final store = ref.read(matchSessionStoreProvider);
    final session = store.read(match.id);
    final saved = session?.state;

    final MatchGameState initial;
    if (saved != null && saved.match.id == match.id) {
      initial = saved;

      final undoState = session!.undoState;
      if (undoState != null) {
        _undoPoint = (state: undoState, opId: session.undoTargetOpId);
      }
    } else {
      initial = GameStateLineupSelection(match: match);
      store.save(
        match.id,
        MatchSession(state: initial, ops: session?.ops ?? const []),
      );
    }

    // Досылаем события, не ушедшие до закрытия приложения, до того как
    // пользователь сможет добавить новые.
    unawaited(ref.read(matchEventQueueProvider).restore(match.id));

    return initial;
  }

  /// Можно ли отменить последнее действие. Отмена доступна только один раз:
  /// после отката предыдущее состояние очищается.
  bool get canUndo => _undoPoint != null;

  /// Единственная точка изменения состояния игры.
  ///
  /// Перевод состояния и события для сервера вычисляет [MatchGameEngine].
  /// [UndoLastAction] движок не обрабатывает — его перехватывает нотифаер.
  void dispatch(MatchAction action) {
    if (action is UndoLastAction) {
      undo();
      return;
    }

    final previous = state;
    final transition = _engine.apply(state, action);

    if (transition == null) {
      log(
        "Action ${action.runtimeType} is not allowed in ${state.runtimeType} state",
        name: runtimeType.toString(),
        level: AppLogLevel.warning,
      );
      return;
    }

    log(
      "Action ${action.runtimeType} in ${state.runtimeType} -> "
      "${transition.state.runtimeType}, "
      "events: ${transition.events.map((e) => e.type.name).join(', ')}",
      name: runtimeType.toString(),
      level: AppLogLevel.debug,
    );

    state = transition.state;

    // Движок создаёт не больше одного события на действие, поэтому для
    // отмены достаточно одного undo-запроса.
    final queue = ref.read(matchEventQueueProvider);
    String? opId;
    for (final event in transition.events) {
      opId = queue.enqueue(state.match.id, event).opId;
    }

    // Выбор игроков состава не занимает слот отмены и не сбрасывает его:
    // после гола можно случайно переключить игрока и всё равно отменить гол.
    if (action.isUndoable) {
      _undoPoint = (state: previous, opId: opId);
    }

    _saveSession(state);
  }

  /// Откатывает последнее действие.
  ///
  /// Состояние меняется сразу, не дожидаясь сети: удаление события встаёт в
  /// очередь после его отправки, поэтому сервер догоняет отмену в фоне.
  /// Возвращает `true`, если было что откатывать.
  bool undo() {
    final point = _undoPoint;
    if (point == null) return false;

    final matchId = state.match.id;
    final targetOpId = point.opId;

    _undoPoint = null;
    state = point.state;

    if (targetOpId != null) {
      // Задача встаёт в очередь сразу после отправки события. Даже если
      // пользователь тут же сделает новое действие, удалится именно это
      // событие, а не следующее.
      unawaited(
        ref.read(matchEventQueueProvider).enqueueUndo(matchId, targetOpId),
      );
    }

    _saveSession(state);

    log("Undid last action for match $matchId", name: runtimeType.toString());
    return true;
  }

  /// Сохраняет текущее состояние и точку отмены, не трогая очередь отправки.
  void _saveSession(MatchGameState current) {
    final store = ref.read(matchSessionStoreProvider);
    final existing = store.read(current.match.id);

    store.save(
      current.match.id,
      MatchSession(
        state: current,
        undoState: _undoPoint?.state,
        undoTargetOpId: _undoPoint?.opId,
        ops: existing?.ops ?? const [],
      ),
    );
  }

  Future<void> finishMatch() async {
    final currentState = state;
    if (currentState is! GameStateLineupSelection) {
      log(
        "Invalid state, can not finish match in ${currentState.runtimeType} state",
        name: runtimeType.toString(),
        level: AppLogLevel.warning,
      );
      return;
    }

    final matchId = currentState.match.id;
    final repository = ref.read(matchesRepositoryProvider);
    final queue = ref.read(matchEventQueueProvider);
    final undoPointBeforeFinish = _undoPoint;

    log("Finishing match $matchId", name: runtimeType.toString());

    // Сразу уводим экран в состояние «Завершаем матч», иначе игрок может
    // нажать «Окончить матч» ещё раз, пока очередь досылает события.
    state = GameStateFinished(match: currentState.match, isSyncing: true);
    _undoPoint = null;

    try {
      // Сначала дожидаемся последних событий, иначе сервер посчитает
      // статистику без них.
      await queue.drain(matchId);
      await repository.endMatch(matchId, DateTime.now());

      // Матч завершён: снимок больше не нужен, а очередь уже пуста.
      ref.read(matchSessionStoreProvider).delete(matchId);

      if (!ref.mounted) return;

      ref.invalidate(matchDetailProvider);
      ref.invalidate(matchesListProvider);

      log("Match $matchId finished", name: runtimeType.toString());

      state = GameStateFinished(match: currentState.match);
    } catch (e, st) {
      log(
        "Error while finishMatch",
        error: e,
        stackTrace: st,
        name: runtimeType.toString(),
      );

      // Возвращаем экран в рабочее состояние, чтобы можно было попробовать
      // завершить матч снова.
      if (!ref.mounted) return;
      _undoPoint = undoPointBeforeFinish;
      state = currentState;
    }
  }
}
