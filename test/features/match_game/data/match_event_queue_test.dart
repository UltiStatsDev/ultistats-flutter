import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultistats/features/match_game/data/match_event_queue.dart';
import 'package:ultistats/features/match_game/data/match_session.dart';
import 'package:ultistats/features/match_game/data/match_session_store_factory.dart';
import 'package:ultistats/features/matches/domain/entities/event.dart';
import 'package:ultistats/features/matches/domain/params/create_event_params.dart';
import 'package:ultistats/features/matches/domain/params/update_event_params.dart';
import 'package:ultistats/features/matches/domain/repositories/match_events_repository.dart';

void main() {
  group('MatchEventQueue', () {
    MatchEventQueue createQueue(
      _FakeEventsRepository repository, {
      List<Duration> retryDelays = const [
        Duration(milliseconds: 300),
        Duration(seconds: 1),
        Duration(seconds: 3),
      ],
    }) {
      return MatchEventQueue(
        repository,
        createMatchSessionStore(null),
        retryDelays: retryDelays,
      );
    }

    test('отправляет события одного матча строго по порядку', () async {
      final started = <Event>[];
      final firstSend = Completer<void>();
      final repository = _FakeEventsRepository(
        onAdd: (params) async {
          started.add(params.event);
          if (started.length == 1) {
            await firstSend.future;
          }
        },
      );
      final queue = createQueue(repository);

      final first = Event1.pickup(participantId: 'p-1');
      final second = Event1.pickup(participantId: 'p-2');

      queue.enqueue('match-1', first);
      queue.enqueue('match-1', second);

      await Future<void>.delayed(Duration.zero);
      expect(started, [first]);
      expect(repository.added, isEmpty);

      firstSend.complete();
      await queue.drain('match-1');

      expect(started, [first, second]);
      expect(repository.added.map((params) => params.event), [first, second]);
    });

    test('разные матчи не блокируют друг друга', () async {
      final blockedSend = Completer<void>();
      final started = <String>[];
      final repository = _FakeEventsRepository(
        onAdd: (params) async {
          started.add(params.matchId);
          if (params.matchId == 'match-1') {
            await blockedSend.future;
          }
        },
      );
      final queue = createQueue(repository);

      queue.enqueue('match-1', Event1.pickup(participantId: 'p-1'));
      queue.enqueue('match-2', Event1.pickup(participantId: 'p-2'));

      await Future<void>.delayed(Duration.zero);
      expect(started, ['match-1', 'match-2']);

      blockedSend.complete();
      await queue.drain('match-1');
      await queue.drain('match-2');

      expect(repository.added.length, 2);
    });

    test('повторяет запрос при сетевой ошибке', () async {
      var attempts = 0;
      final repository = _FakeEventsRepository(
        onAdd: (_) async {
          attempts++;
          if (attempts == 1) {
            throw _networkError();
          }
        },
      );
      final queue = createQueue(repository, retryDelays: const [Duration.zero]);

      final event = Event1.pickup(participantId: 'p-1');
      queue.enqueue('match-1', event);
      await queue.drain('match-1');

      expect(attempts, 2);
      expect(repository.added.single.event, event);
    });

    test('повторяет запрос при 5xx', () async {
      var attempts = 0;
      final repository = _FakeEventsRepository(
        onAdd: (_) async {
          attempts++;
          if (attempts == 1) {
            throw _badResponse(500);
          }
        },
      );
      final queue = createQueue(repository, retryDelays: const [Duration.zero]);

      queue.enqueue('match-1', Event1.pickup(participantId: 'p-1'));
      await queue.drain('match-1');

      expect(attempts, 2);
    });

    test('не повторяет запрос при 4xx', () async {
      var attempts = 0;
      final repository = _FakeEventsRepository(
        onAdd: (_) async {
          attempts++;
          throw _badResponse(400);
        },
      );
      final queue = createQueue(repository, retryDelays: const [Duration.zero]);

      queue.enqueue('match-1', Event1.pickup(participantId: 'p-1'));
      await queue.drain('match-1');

      expect(attempts, 1);
      expect(repository.added, isEmpty);
    });

    test('drain на пустой очереди завершается сразу', () async {
      final queue = createQueue(_FakeEventsRepository());

      await expectLater(queue.drain('match-1'), completes);
    });

    test('отмена уходит после всех поставленных событий', () async {
      final calls = <String>[];
      final firstSend = Completer<void>();
      final repository = _FakeEventsRepository(
        onAdd: (params) async {
          calls.add('event:${params.event.type.name}');
          if (calls.length == 1) {
            await firstSend.future;
          }
        },
        onUndo: (matchId) async => calls.add('undo:$matchId'),
      );
      final queue = createQueue(repository);

      final first = queue.enqueue(
        'match-1',
        Event1.pickup(participantId: 'p-1'),
      );
      final undo = queue.enqueueUndo('match-1', first.opId);

      await Future<void>.delayed(Duration.zero);
      expect(calls, ['event:PICKUP']);

      firstSend.complete();
      expect(await first.sent, isTrue);
      expect(await undo, isTrue);
      expect(calls, ['event:PICKUP', 'undo:match-1']);
    });

    test('отмена не повторяется при ошибке', () async {
      var attempts = 0;
      final repository = _FakeEventsRepository(
        onAdd: (_) async {},
        onUndo: (_) async {
          attempts++;
          throw _networkError();
        },
      );
      final queue = createQueue(repository, retryDelays: const [Duration.zero]);

      final sent = queue.enqueue(
        'match-1',
        Event1.pickup(participantId: 'p-1'),
      );
      await queue.drain('match-1');

      expect(await queue.enqueueUndo('match-1', sent.opId), isFalse);
      expect(attempts, 1);
    });

    test('отмена удаляет событие после его отправки', () async {
      final calls = <String>[];
      final repository = _FakeEventsRepository(
        onAdd: (params) async => calls.add('event:${params.event.type.name}'),
        onUndo: (matchId) async => calls.add('undo:$matchId'),
      );
      final queue = createQueue(repository);

      final sent = queue.enqueue(
        'match-1',
        Event1.pickup(participantId: 'p-1'),
      );
      final undo = queue.enqueueUndo('match-1', sent.opId);

      expect(await undo, isTrue);
      expect(calls, ['event:PICKUP', 'undo:match-1']);
    });

    test('отмена пропускается, если событие не отправилось', () async {
      var undoAttempts = 0;
      final repository = _FakeEventsRepository(
        onAdd: (_) async => throw _networkError(),
        onUndo: (_) async => undoAttempts++,
      );
      final queue = createQueue(
        repository,
        retryDelays: const [Duration.zero, Duration.zero],
      );

      final sent = queue.enqueue(
        'match-1',
        Event1.pickup(participantId: 'p-1'),
      );
      final undo = queue.enqueueUndo('match-1', sent.opId);

      expect(await sent.sent, isFalse);
      expect(await undo, isFalse);
      expect(undoAttempts, 0);
    });

    test('restore досылает события и отмены после перезапуска', () async {
      final calls = <String>[];
      final repository = _FakeEventsRepository(
        onAdd: (params) async => calls.add('event:${params.event.type.name}'),
        onUndo: (matchId) async => calls.add('undo:$matchId'),
      );
      final store = createMatchSessionStore(null);

      store.save(
        'match-1',
        MatchSession(
          ops: [
            SendEventOp(
              id: 'op-1',
              event: Event1.pickup(participantId: 'p-1'),
            ),
            const UndoEventOp(id: 'op-2', targetId: 'op-1'),
          ],
        ),
      );

      final queue = MatchEventQueue(repository, store);
      await queue.restore('match-1');

      expect(calls, ['event:PICKUP', 'undo:match-1']);
      expect(store.read('match-1')!.ops, isEmpty);
    });

    test('restore не отправляет подтверждённые события повторно', () async {
      final repository = _FakeEventsRepository();
      final store = createMatchSessionStore(null);

      store.save(
        'match-1',
        MatchSession(
          ops: [
            SendEventOp(
              id: 'op-1',
              event: Event1.pickup(participantId: 'p-1'),
              sent: true,
            ),
          ],
        ),
      );

      final queue = MatchEventQueue(repository, store);
      await queue.restore('match-1');

      expect(repository.added, isEmpty);
    });

    test('restore пропускает отмену, если событие не отправилось', () async {
      var undoAttempts = 0;
      final repository = _FakeEventsRepository(
        onUndo: (_) async => undoAttempts++,
      );
      final store = createMatchSessionStore(null);

      store.save(
        'match-1',
        MatchSession(
          ops: [
            SendEventOp(
              id: 'op-1',
              event: Event1.pickup(participantId: 'p-1'),
              failed: true,
            ),
            const UndoEventOp(id: 'op-2', targetId: 'op-1'),
          ],
        ),
      );

      final queue = MatchEventQueue(repository, store);
      await queue.restore('match-1');

      expect(undoAttempts, 0);
      expect(store.read('match-1')!.ops, isEmpty);
    });
  });
}

class _FakeEventsRepository implements MatchEventsRepository {
  _FakeEventsRepository({this.onAdd, this.onUndo});

  final Future<void> Function(CreateEventParams params)? onAdd;
  final Future<void> Function(String matchId)? onUndo;
  final List<CreateEventParams> added = [];

  @override
  Future<void> addEvent(CreateEventParams params) async {
    await onAdd?.call(params);
    added.add(params);
  }

  @override
  Future<List<Event>> getEvents(String matchId) async => const [];

  @override
  Future<Event> undoLastEvent(String matchId) async {
    await onUndo?.call(matchId);
    return MatchEvent.halftimeStart();
  }

  @override
  Future<void> updateEvent(UpdateEventParams params) async {}

  @override
  Future<void> deleteEvent(String matchId, String eventId) async {}
}

DioException _networkError() => DioException(
  requestOptions: RequestOptions(path: '/matches/match-1/events'),
  type: DioExceptionType.connectionError,
);

DioException _badResponse(int statusCode) {
  final options = RequestOptions(path: '/matches/match-1/events');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<void>(requestOptions: options, statusCode: statusCode),
  );
}
