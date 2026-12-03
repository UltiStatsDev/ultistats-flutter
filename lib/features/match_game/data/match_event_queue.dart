import 'dart:async';

import 'package:dio/dio.dart';
import 'package:ultistats/core/logging/app_logger.dart';
import 'package:ultistats/features/match_game/data/match_session.dart';
import 'package:ultistats/features/match_game/data/match_session_store.dart';
import 'package:ultistats/features/matches/domain/entities/event.dart';
import 'package:ultistats/features/matches/domain/params/create_event_params.dart';
import 'package:ultistats/features/matches/domain/repositories/match_events_repository.dart';

/// Ссылка на поставленное в очередь событие.
class MatchEventHandle {
  const MatchEventHandle({required this.opId, required this.sent});

  /// Идентификатор операции в сохранённой сессии.
  ///
  /// По нему отмена находит событие даже после перезапуска приложения.
  final String opId;

  /// Завершается, когда событие отправлено или окончательно провалилось.
  final Future<bool> sent;
}

/// Последовательная отправка событий матча на сервер.
///
/// События одного матча уходят строго по одному и в порядке постановки в
/// очередь: следующий запрос стартует только после завершения предыдущего,
/// поэтому ответы не могут обогнать друг друга.
///
/// Очередь сохраняется в [MatchSessionStore]. После перезапуска приложения
/// неотправленные события и отмены досылаются заново в исходном порядке.
///
/// Очередь живёт в провайдере уровня приложения, поэтому переживает
/// пересоздание notifier-а экрана матча.
class MatchEventQueue {
  MatchEventQueue(
    this._repository,
    this._store, {
    int maxAttempts = 3,
    List<Duration> retryDelays = const [
      Duration(milliseconds: 300),
      Duration(seconds: 1),
      Duration(seconds: 3),
    ],
  }) : _maxAttempts = maxAttempts,
       _retryDelays = retryDelays;

  final MatchEventsRepository _repository;
  final MatchSessionStore _store;

  final int _maxAttempts;
  final List<Duration> _retryDelays;

  /// Хвост очереди для каждого матча: разные матчи не блокируют друг друга.
  final Map<String, Future<void>> _tails = {};

  /// Операции, уже поставленные в очередь в этом запуске приложения.
  ///
  /// Защищает от повторной отправки, если [restore] вызовут несколько раз.
  final Set<String> _scheduledOpIds = {};

  var _sequence = 0;

  /// Ставит событие в очередь. Запрос уйдёт после всех предыдущих событий
  /// этого матча.
  MatchEventHandle enqueue(String matchId, Event event) {
    log(
      'Enqueued ${event.type.name} event of match $matchId',
      name: 'MatchEventQueue',
      level: AppLogLevel.debug,
    );

    final op = SendEventOp(id: _newOpId(), event: event);
    _appendOp(matchId, op);
    _scheduledOpIds.add(op.id);

    final sent = _enqueue(matchId, () => _processSend(matchId, op.id, event));
    return MatchEventHandle(opId: op.id, sent: sent);
  }

  /// Ставит в очередь удаление последнего события матча.
  ///
  /// Запрос уйдёт после всех уже поставленных событий этого матча, поэтому на
  /// сервере удалится именно последнее из них. Удаление выполняется, только
  /// если [targetOpId] действительно дошёл до сервера.
  ///
  /// Повторов нет: v1 undo не идемпотентен, и повтор после потерянного ответа
  /// удалил бы ещё одно событие. Возвращает `true`, если событие удалено.
  Future<bool> enqueueUndo(String matchId, String targetOpId) {
    log(
      'Enqueued undo of last event of match $matchId',
      name: 'MatchEventQueue',
      level: AppLogLevel.debug,
    );

    final op = UndoEventOp(id: _newOpId(), targetId: targetOpId);
    _appendOp(matchId, op);
    _scheduledOpIds.add(op.id);

    return _enqueue(matchId, () => _processUndo(matchId, op.id, targetOpId));
  }

  /// Досылает операции, сохранённые до перезапуска приложения.
  ///
  /// Вызывается при открытии матча до любых новых действий, чтобы новые
  /// события встали в очередь после восстановленных.
  Future<void> restore(String matchId) {
    final ops = _store.read(matchId)?.ops ?? const <MatchSessionOp>[];

    for (final op in ops) {
      switch (op) {
        case SendEventOp():
          if (op.sent || op.failed) continue;
          if (!_scheduledOpIds.add(op.id)) continue;
          _enqueue(matchId, () => _processSend(matchId, op.id, op.event));
        case UndoEventOp():
          if (!_scheduledOpIds.add(op.id)) continue;
          _enqueue(matchId, () => _processUndo(matchId, op.id, op.targetId));
      }
    }

    return drain(matchId);
  }

  /// Добавляет задачу в хвост очереди матча и возвращает её результат.
  ///
  /// Хвост не пробрасывает ошибки задачи дальше: иначе одна неудачная задача
  /// навсегда заблокировала бы все следующие.
  Future<bool> _enqueue(String matchId, Future<bool> Function() task) {
    final previous = _tails[matchId] ?? Future<void>.value();

    final result = previous.then((_) => task());

    late final Future<void> tail;
    tail = result
        .then<void>((_) {}, onError: (Object _, StackTrace __) {})
        .whenComplete(() {
          if (identical(_tails[matchId], tail)) {
            _tails.remove(matchId);
          }
        });

    _tails[matchId] = tail;
    return result;
  }

  /// Завершается, когда все события матча отправлены (или окончательно
  /// провалились).
  ///
  /// Нужен перед завершением матча: иначе сервер посчитает статистику раньше,
  /// чем до него дойдут последние события.
  Future<void> drain(String matchId) async {
    Future<void>? tail;
    do {
      tail = _tails[matchId];
      await tail;
    } while (!identical(tail, _tails[matchId]));
  }

  Future<bool> _processSend(String matchId, String opId, Event event) async {
    final sent = await _sendWithRetry(matchId, event);

    _scheduledOpIds.remove(opId);
    _updateOps(matchId, (ops) {
      return [
        for (final op in ops)
          if (op is SendEventOp && op.id == opId)
            op.copyWith(sent: sent, failed: !sent)
          else
            op,
      ];
    });

    return sent;
  }

  Future<bool> _processUndo(
    String matchId,
    String undoOpId,
    String targetId,
  ) async {
    final target = _findSendOp(matchId, targetId);
    var undone = false;

    if (target != null && target.sent) {
      undone = await _undo(matchId);
    } else {
      log(
        'Skipped undo of match $matchId: last event was not sent',
        name: 'MatchEventQueue',
        level: AppLogLevel.warning,
      );
    }

    _scheduledOpIds
      ..remove(undoOpId)
      ..remove(targetId);
    _updateOps(
      matchId,
      (ops) => [
        for (final op in ops)
          if (op.id != undoOpId && op.id != targetId) op,
      ],
    );

    return undone;
  }

  void _appendOp(String matchId, MatchSessionOp op) {
    _updateOps(matchId, (ops) => [...ops, op]);
  }

  void _updateOps(
    String matchId,
    List<MatchSessionOp> Function(List<MatchSessionOp> ops) update,
  ) {
    final session = _store.read(matchId) ?? MatchSession();
    _store.save(
      matchId,
      MatchSession(
        state: session.state,
        undoState: session.undoState,
        undoTargetOpId: session.undoTargetOpId,
        ops: update(session.ops),
      ),
    );
  }

  SendEventOp? _findSendOp(String matchId, String opId) {
    final ops = _store.read(matchId)?.ops ?? const <MatchSessionOp>[];
    for (final op in ops) {
      if (op is SendEventOp && op.id == opId) return op;
    }
    return null;
  }

  String _newOpId() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';

  Future<bool> _sendWithRetry(String matchId, Event event) async {
    final params = CreateEventParams(matchId: matchId, event: event);

    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      try {
        await _repository.addEvent(params);
        log(
          'Sent ${event.type.name} event of match $matchId '
          '(attempt ${attempt + 1})',
          name: 'MatchEventQueue',
          level: AppLogLevel.debug,
        );
        return true;
      } catch (error, stackTrace) {
        final isLastAttempt = attempt == _maxAttempts - 1;
        if (isLastAttempt || !_isRetryable(error)) {
          log(
            'Failed to send ${event.type} event of match $matchId',
            error: error,
            stackTrace: stackTrace,
            name: 'MatchEventQueue',
          );
          return false;
        }

        log(
          'Retrying ${event.type.name} event of match $matchId '
          '(attempt ${attempt + 1} failed): $error',
          name: 'MatchEventQueue',
          level: AppLogLevel.warning,
        );
        await Future<void>.delayed(_retryDelays[attempt]);
      }
    }

    return false;
  }

  Future<bool> _undo(String matchId) async {
    try {
      await _repository.undoLastEvent(matchId);
      log(
        'Undid last event of match $matchId',
        name: 'MatchEventQueue',
        level: AppLogLevel.debug,
      );
      return true;
    } catch (error, stackTrace) {
      log(
        'Failed to undo last event of match $matchId',
        error: error,
        stackTrace: stackTrace,
        name: 'MatchEventQueue',
      );
      return false;
    }
  }

  /// Сетевые ошибки и 5xx/429 имеет смысл повторять. Остальные 4xx — нет:
  /// повторный запрос не станет валидным.
  bool _isRetryable(Object error) {
    if (error is! DioException) return true;

    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError ||
      DioExceptionType.unknown => true,
      DioExceptionType.badResponse =>
        error.response?.statusCode == 429 ||
            (error.response?.statusCode ?? 0) >= 500,
      DioExceptionType.cancel || DioExceptionType.badCertificate => false,
    };
  }
}
