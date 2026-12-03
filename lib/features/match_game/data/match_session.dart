import 'package:ultistats/features/match_game/domain/match_game_state.dart';
import 'package:ultistats/features/matches/domain/entities/event.dart';

/// Состояние игрового экрана, сохранённое на диск между запусками.
///
/// Снимок состояния нужен, чтобы вернуться в матч с того же места, а список
/// операций — чтобы досылать на сервер события, которые не успели уйти.
class MatchSession {
  MatchSession({
    this.state,
    this.undoState,
    this.undoTargetOpId,
    List<MatchSessionOp> ops = const [],
  }) : ops = List.unmodifiable(ops);

  /// Текущее состояние игры.
  final MatchGameState? state;

  /// Состояние до последнего отменяемого действия.
  final MatchGameState? undoState;

  /// Операция, создавшая событие последнего отменяемого действия.
  ///
  /// Нужна, чтобы после восстановления связать отмену с ещё не отправленным
  /// событием. `null`, если действие не создавало события.
  final String? undoTargetOpId;

  /// Очередь отправки, пережившая закрытие приложения.
  final List<MatchSessionOp> ops;
}

/// Операция очереди отправки.
sealed class MatchSessionOp {
  const MatchSessionOp({required this.id});

  /// Идентификатор операции. Нужен, чтобы отмена нашла своё событие даже
  /// после перезапуска приложения.
  final String id;
}

/// Отправка события на сервер.
class SendEventOp extends MatchSessionOp {
  const SendEventOp({
    required super.id,
    required this.event,
    this.sent = false,
    this.failed = false,
  });

  final Event event;

  /// Событие уже подтверждено сервером. При восстановлении повторно не шлётся.
  final bool sent;

  /// Все попытки отправки провалились. Повторять бессмысленно.
  final bool failed;

  SendEventOp copyWith({bool? sent, bool? failed}) => SendEventOp(
    id: id,
    event: event,
    sent: sent ?? this.sent,
    failed: failed ?? this.failed,
  );
}

/// Отмена последнего события на сервере.
class UndoEventOp extends MatchSessionOp {
  const UndoEventOp({required super.id, required this.targetId});

  /// Событие, которое нужно отменить.
  final String targetId;
}
