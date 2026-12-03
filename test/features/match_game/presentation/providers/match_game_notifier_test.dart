import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ultistats/core/di.dart';
import 'package:ultistats/core/domain/entities/page.dart';
import 'package:ultistats/features/matches/domain/entities/event.dart';
import 'package:ultistats/features/matches/domain/entities/match_detail.dart';
import 'package:ultistats/features/matches/domain/entities/match_list_item.dart';
import 'package:ultistats/features/matches/domain/entities/match_participant.dart';
import 'package:ultistats/features/matches/domain/entities/match_team.dart';
import 'package:ultistats/features/matches/domain/params/create_event_params.dart';
import 'package:ultistats/features/matches/domain/params/create_match_params.dart';
import 'package:ultistats/features/matches/domain/params/match_filter_params.dart';
import 'package:ultistats/features/matches/domain/params/update_event_params.dart';
import 'package:ultistats/features/matches/domain/params/update_match_params.dart';
import 'package:ultistats/features/matches/domain/repositories/match_events_repository.dart';
import 'package:ultistats/features/matches/domain/repositories/matches_repository.dart';
import 'package:ultistats/features/match_game/presentation/providers/match_game_notifier.dart';
import 'package:ultistats/features/match_game/data/match_session.dart';
import 'package:ultistats/features/match_game/data/match_session_store.dart';
import 'package:ultistats/features/match_game/data/match_session_store_factory.dart';
import 'package:ultistats/features/match_game/domain/match_game_state.dart';
import 'package:ultistats/features/match_game/domain/match_action.dart';
import 'package:ultistats/features/match_game/presentation/providers/match_timer_notifier.dart';

class FakeMatchEventsRepository implements MatchEventsRepository {
  final List<CreateEventParams> addedEvents = [];
  final List<String> undoRequests = [];
  Completer<void>? addEventGate;
  Object? undoError;

  @override
  Future<List<Event>> getEvents(String matchId) async => const [];

  @override
  Future<void> addEvent(CreateEventParams params) async {
    await addEventGate?.future;
    addedEvents.add(params);
  }

  @override
  Future<Event> undoLastEvent(String matchId) async {
    undoRequests.add(matchId);
    final error = undoError;
    if (error != null) throw error;
    return MatchEvent.halftimeStart();
  }

  @override
  Future<void> updateEvent(UpdateEventParams params) async {}

  @override
  Future<void> deleteEvent(String matchId, String eventId) async {}
}

class FakeMatchTimer extends MatchTimer {
  @override
  void start({Duration? initialDuration}) {}
}

class FakeMatchesRepository implements MatchesRepository {
  FakeMatchesRepository({this.endMatchResult});

  final Future<MatchDetail>? endMatchResult;
  Object? endMatchError;
  String? endMatchId;
  DateTime? endMatchDate;

  @override
  Future<Page<MatchListItem>> getList(MatchFilterParams params) async {
    throw UnimplementedError();
  }

  @override
  Future<void> createMatch(CreateMatchParams params) async {}

  @override
  Future<MatchDetail> getById(String matchId) async {
    throw UnimplementedError();
  }

  @override
  Future<void> updateById(UpdateMatchParams params) async {}

  @override
  Future<void> deleteById(String matchId) async {}

  @override
  Future<MatchDetail> startMatch(String matchId, DateTime date) async {
    throw UnimplementedError();
  }

  @override
  Future<MatchDetail> endMatch(String matchId, DateTime date) async {
    endMatchId = matchId;
    endMatchDate = date;
    if (endMatchError != null) {
      throw endMatchError!;
    }
    final result = endMatchResult!;
    return result;
  }
}

void main() {
  final match = MatchDetail(
    id: 'match-1',
    teams: [
      MatchTeam(
        id: 'team-1',
        name: 'Team One',
        score: 0,
        participants: [
          MatchParticipant(
            participantId: 'p-1',
            kind: ParticipantKind.player,
            firstName: 'Ivan',
            lastName: 'Ivanov',
            displayName: 'Ivan Ivanov',
            number: 7,
            photoUrl: null,
          ),
          MatchParticipant(
            participantId: 'p-2',
            kind: ParticipantKind.player,
            firstName: 'Petr',
            lastName: 'Petrov',
            displayName: 'Petr Petrov',
            number: 8,
            photoUrl: null,
          ),
        ],
        city: 'Moscow',
        photoUrl: null,
      ),
      MatchTeam(
        id: 'team-2',
        name: 'Team Two',
        score: 0,
        participants: [
          MatchParticipant(
            participantId: 'p-3',
            kind: ParticipantKind.player,
            firstName: 'Sasha',
            lastName: 'Sashirov',
            displayName: 'Sasha Sashirov',
            number: 9,
            photoUrl: null,
          ),
          MatchParticipant(
            participantId: 'p-4',
            kind: ParticipantKind.player,
            firstName: 'Kolya',
            lastName: 'Kolyaev',
            displayName: 'Kolya Kolyaev',
            number: 10,
            photoUrl: null,
          ),
        ],
        city: null,
        photoUrl: null,
      ),
    ],
    eventCount: 0,
    playersPerTeam: 2,
    status: MatchStatus.planned,
  );

  late FakeMatchEventsRepository eventsRepository;
  late FakeMatchesRepository matchesRepository;

  setUp(() {
    eventsRepository = FakeMatchEventsRepository();
    matchesRepository = FakeMatchesRepository(
      endMatchResult: Future.value(match),
    );
  });

  ProviderContainer createContainer({MatchSessionStore? sessionStore}) {
    final container = ProviderContainer(
      overrides: [
        matchTimerProvider.overrideWith2((matchId) => FakeMatchTimer()),
        matchEventsRepositoryProvider.overrideWithValue(eventsRepository),
        matchesRepositoryProvider.overrideWithValue(matchesRepository),
        if (sessionStore != null)
          matchSessionStoreProvider.overrideWithValue(sessionStore),
      ],
    );
    addTearDown(container.dispose);
    container.listen(matchGameProvider(match), (_, _) {});
    return container;
  }

  GameStateTakerSelection prepareTakerSelection(
    ProviderContainer container,
    MatchGameNotifier notifier,
  ) {
    notifier.dispatch(TogglePlayerAction(participantId: 'p-1', teamIndex: 0));
    notifier.dispatch(TogglePlayerAction(participantId: 'p-2', teamIndex: 0));
    notifier.dispatch(TogglePlayerAction(participantId: 'p-3', teamIndex: 1));
    notifier.dispatch(TogglePlayerAction(participantId: 'p-4', teamIndex: 1));
    notifier.dispatch(ConfirmLineupAction(pullingTeamId: 'team-1'));

    final pullerState =
        container.read<MatchGameState>(matchGameProvider(match))
            as GameStatePullerSelection;
    notifier.dispatch(SelectPullerAction(pullerState.activeTeamLineup[0]));

    return container.read<MatchGameState>(matchGameProvider(match))
        as GameStateTakerSelection;
  }

  Future<void> drainEvents(ProviderContainer container) =>
      container.read(matchEventQueueProvider).drain('match-1');

  group('MatchGameNotifier', () {
    test('game starts in lineup selection state', () {
      final container = createContainer();
      final state = container.read<MatchGameState>(matchGameProvider(match));

      expect(state, isA<GameStateLineupSelection>());
      final lineup = state as GameStateLineupSelection;
      expect(lineup.match.id, 'match-1');
      expect(lineup.team1SelectedIds, isEmpty);
      expect(lineup.team2SelectedIds, isEmpty);
    });

    test(
      'full game flow: lineup -> puller -> taker -> playing -> goal',
      () async {
        final container = createContainer();
        final notifier = container.read(matchGameProvider(match).notifier);

        final state = container.read<MatchGameState>(matchGameProvider(match));
        expect(state, isA<GameStateLineupSelection>());

        notifier.dispatch(
          TogglePlayerAction(participantId: 'p-1', teamIndex: 0),
        );
        notifier.dispatch(
          TogglePlayerAction(participantId: 'p-2', teamIndex: 0),
        );
        notifier.dispatch(
          TogglePlayerAction(participantId: 'p-3', teamIndex: 1),
        );
        notifier.dispatch(
          TogglePlayerAction(participantId: 'p-4', teamIndex: 1),
        );

        final fullLineup =
            container.read<MatchGameState>(matchGameProvider(match))
                as GameStateLineupSelection;
        expect(fullLineup.team1SelectedIds.length, 2);
        expect(fullLineup.team2SelectedIds.length, 2);

        notifier.dispatch(ConfirmLineupAction(pullingTeamId: 'team-1'));
        final pullerState =
            container.read<MatchGameState>(matchGameProvider(match))
                as GameStatePullerSelection;
        expect(pullerState.activeTeam.id, 'team-1');

        notifier.dispatch(SelectPullerAction(pullerState.activeTeamLineup[0]));
        final takerState =
            container.read<MatchGameState>(matchGameProvider(match))
                as GameStateTakerSelection;
        expect(takerState.activeTeam.id, 'team-2');

        notifier.dispatch(SelectTakerAction(takerState.activeTeamLineup[0]));
        final playingState =
            container.read<MatchGameState>(matchGameProvider(match))
                as GameStatePlaying;
        expect(
          playingState.currentThrower.participantId,
          takerState.activeTeamLineup[0].participantId,
        );

        notifier.dispatch(ScoreGoalAction(playingState.activeTeamLineup[1]));
        final afterGoal =
            container.read<MatchGameState>(matchGameProvider(match))
                as GameStateLineupSelection;
        expect(afterGoal.match.teams[0].score, 0);
        expect(afterGoal.match.teams[1].score, 1);
      },
    );

    test(
      'undo reverts state immediately and removes the event in background',
      () async {
        final container = createContainer();
        final notifier = container.read(matchGameProvider(match).notifier);

        final takerState = prepareTakerSelection(container, notifier);
        notifier.dispatch(SelectTakerAction(takerState.activeTeamLineup[0]));

        expect(notifier.canUndo, isTrue);

        final success = notifier.undo();

        expect(success, isTrue);
        // Состояние уже откатилось, хотя запрос к серверу ещё в очереди.
        expect(
          container.read<MatchGameState>(matchGameProvider(match)),
          same(takerState),
        );
        expect(notifier.canUndo, isFalse);

        await drainEvents(container);
        expect(eventsRepository.undoRequests, ['match-1']);

        final secondUndo = notifier.undo();
        expect(secondUndo, isFalse);
        expect(eventsRepository.undoRequests, hasLength(1));
      },
    );

    test('undo does not wait for the last event before reverting', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);
      eventsRepository.addEventGate = Completer<void>();

      final takerState = prepareTakerSelection(container, notifier);
      notifier.dispatch(SelectTakerAction(takerState.activeTeamLineup[0]));

      expect(notifier.undo(), isTrue);
      expect(
        container.read<MatchGameState>(matchGameProvider(match)),
        same(takerState),
      );
      expect(eventsRepository.undoRequests, isEmpty);

      eventsRepository.addEventGate!.complete();
      await drainEvents(container);
      expect(eventsRepository.undoRequests, ['match-1']);
    });

    test('server undo failure keeps the optimistic local state', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);
      eventsRepository.undoError = Exception('server error');

      final takerState = prepareTakerSelection(container, notifier);
      notifier.dispatch(SelectTakerAction(takerState.activeTeamLineup[0]));

      expect(notifier.undo(), isTrue);

      await drainEvents(container);
      expect(eventsRepository.undoRequests, ['match-1']);
      expect(
        container.read<MatchGameState>(matchGameProvider(match)),
        same(takerState),
      );
      expect(notifier.canUndo, isFalse);
    });

    test('lineup toggles are not undoable', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);

      for (final id in ['p-1', 'p-2', 'p-3', 'p-4']) {
        final teamIndex = id == 'p-1' || id == 'p-2' ? 0 : 1;
        notifier.dispatch(
          TogglePlayerAction(participantId: id, teamIndex: teamIndex),
        );
        expect(notifier.canUndo, isFalse);
      }

      expect(notifier.undo(), isFalse);
      expect(eventsRepository.undoRequests, isEmpty);
      expect(
        container.read<MatchGameState>(matchGameProvider(match)),
        isA<GameStateLineupSelection>(),
      );
    });

    test('confirm lineup is undone locally', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);

      notifier.dispatch(TogglePlayerAction(participantId: 'p-1', teamIndex: 0));
      notifier.dispatch(TogglePlayerAction(participantId: 'p-2', teamIndex: 0));
      notifier.dispatch(TogglePlayerAction(participantId: 'p-3', teamIndex: 1));
      notifier.dispatch(TogglePlayerAction(participantId: 'p-4', teamIndex: 1));
      final lineupState = container.read<MatchGameState>(
        matchGameProvider(match),
      );

      notifier.dispatch(ConfirmLineupAction(pullingTeamId: 'team-1'));
      expect(
        container.read<MatchGameState>(matchGameProvider(match)),
        isA<GameStatePullerSelection>(),
      );
      expect(notifier.canUndo, isTrue);

      expect(notifier.undo(), isTrue);

      expect(
        container.read<MatchGameState>(matchGameProvider(match)),
        same(lineupState),
      );
      expect(eventsRepository.undoRequests, isEmpty);
      expect(notifier.canUndo, isFalse);
    });

    test('pull is undone and removes the PULL event', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);

      final takerState = prepareTakerSelection(container, notifier);
      expect(takerState, isA<GameStateTakerSelection>());
      expect(notifier.canUndo, isTrue);

      expect(notifier.undo(), isTrue);

      expect(
        container.read<MatchGameState>(matchGameProvider(match)),
        isA<GameStatePullerSelection>(),
      );
      await drainEvents(container);
      expect(eventsRepository.undoRequests, ['match-1']);
      expect(notifier.canUndo, isFalse);
    });

    test('lineup change after a goal keeps the goal undoable', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);

      final takerState = prepareTakerSelection(container, notifier);
      notifier.dispatch(SelectTakerAction(takerState.activeTeamLineup[0]));
      final playingState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStatePlaying;
      notifier.dispatch(ScoreGoalAction(playingState.activeTeamLineup[1]));

      expect(notifier.canUndo, isTrue);

      notifier.dispatch(TogglePlayerAction(participantId: 'p-1', teamIndex: 0));

      expect(notifier.canUndo, isTrue);

      expect(notifier.undo(), isTrue);

      final afterUndo =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStatePlaying;
      expect(afterUndo.match.teams[1].score, 0);
      await drainEvents(container);
      expect(eventsRepository.undoRequests, ['match-1']);
      expect(notifier.canUndo, isFalse);
    });

    test('undo goal restores score and previous playing state', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);

      final takerState = prepareTakerSelection(container, notifier);
      notifier.dispatch(SelectTakerAction(takerState.activeTeamLineup[0]));
      final playingState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStatePlaying;

      notifier.dispatch(ScoreGoalAction(playingState.activeTeamLineup[1]));
      final afterGoal =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStateLineupSelection;
      expect(afterGoal.match.teams[1].score, 1);

      final success = notifier.undo();

      expect(success, isTrue);
      final afterUndo =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStatePlaying;
      expect(afterUndo.match.teams[1].score, 0);
      expect(
        afterUndo.currentThrower.participantId,
        playingState.currentThrower.participantId,
      );
      await drainEvents(container);
      expect(eventsRepository.undoRequests, ['match-1']);
      expect(notifier.canUndo, isFalse);
    });

    test('finish match ends it and transitions to finished state', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);

      final state = container.read<MatchGameState>(matchGameProvider(match));
      expect(state, isA<GameStateLineupSelection>());

      notifier.dispatch(TogglePlayerAction(participantId: 'p-1', teamIndex: 0));
      notifier.dispatch(TogglePlayerAction(participantId: 'p-2', teamIndex: 0));
      notifier.dispatch(TogglePlayerAction(participantId: 'p-3', teamIndex: 1));
      notifier.dispatch(TogglePlayerAction(participantId: 'p-4', teamIndex: 1));

      var lineupState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStateLineupSelection;
      notifier.dispatch(ConfirmLineupAction(pullingTeamId: 'team-1'));
      var pullerState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStatePullerSelection;
      notifier.dispatch(SelectPullerAction(pullerState.activeTeamLineup[0]));
      var takerState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStateTakerSelection;
      notifier.dispatch(SelectTakerAction(takerState.activeTeamLineup[0]));
      var playingState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStatePlaying;
      notifier.dispatch(ScoreGoalAction(playingState.activeTeamLineup[1]));
      lineupState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStateLineupSelection;

      expect(lineupState.team1SelectedIds.length, 2);
      expect(lineupState.team2SelectedIds.length, 2);

      await notifier.finishMatch();
      await Future<void>.delayed(Duration.zero);

      expect(matchesRepository.endMatchId, 'match-1');
      final finishedState = container.read<MatchGameState>(
        matchGameProvider(match),
      );
      expect(finishedState, isA<GameStateFinished>());
      expect(finishedState.match.id, 'match-1');
      expect((finishedState as GameStateFinished).isSyncing, isFalse);
    });

    test('finish match waits for queued events before ending it', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);

      eventsRepository.addEventGate = Completer<void>();
      container
          .read(matchEventQueueProvider)
          .enqueue('match-1', MatchEvent.halftimeStart());

      final finishing = notifier.finishMatch();

      final syncingState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStateFinished;
      expect(syncingState.isSyncing, isTrue);
      expect(matchesRepository.endMatchId, isNull);

      eventsRepository.addEventGate!.complete();
      await finishing;

      expect(eventsRepository.addedEvents, hasLength(1));
      expect(matchesRepository.endMatchId, 'match-1');
      final finishedState =
          container.read<MatchGameState>(matchGameProvider(match))
              as GameStateFinished;
      expect(finishedState.isSyncing, isFalse);
    });

    test('finish match returns to lineup state when endMatch fails', () async {
      final container = createContainer();
      final notifier = container.read(matchGameProvider(match).notifier);
      final before = container.read<MatchGameState>(matchGameProvider(match));

      matchesRepository.endMatchError = Exception('network');

      await notifier.finishMatch();

      expect(
        container.read<MatchGameState>(matchGameProvider(match)),
        same(before),
      );
    });

    test('restores state and undo point after reopening the match', () async {
      final store = createMatchSessionStore(null);
      final first = createContainer(sessionStore: store);
      final notifier = first.read(matchGameProvider(match).notifier);

      final takerState = prepareTakerSelection(first, notifier);
      notifier.dispatch(SelectTakerAction(takerState.activeTeamLineup[0]));
      await drainEvents(first);

      final second = createContainer(sessionStore: store);
      final restored = second.read<MatchGameState>(matchGameProvider(match));

      expect(restored, isA<GameStatePlaying>());
      expect(
        (restored as GameStatePlaying).currentThrower.participantId,
        takerState.activeTeamLineup[0].participantId,
      );

      final restoredNotifier = second.read(matchGameProvider(match).notifier);
      expect(restoredNotifier.canUndo, isTrue);
      expect(restoredNotifier.undo(), isTrue);
      expect(
        second.read<MatchGameState>(matchGameProvider(match)),
        isA<GameStateTakerSelection>(),
      );
    });

    test('resends pending events restored from the saved session', () async {
      final store = createMatchSessionStore(null);
      store.save(
        match.id,
        MatchSession(
          state: GameStateLineupSelection(match: match),
          ops: [
            SendEventOp(
              id: 'op-pending',
              event: Event1.pickup(participantId: 'p-3'),
            ),
          ],
        ),
      );

      final container = createContainer(sessionStore: store);
      expect(
        container.read<MatchGameState>(matchGameProvider(match)),
        isA<GameStateLineupSelection>(),
      );

      await drainEvents(container);

      expect(eventsRepository.addedEvents.map((params) => params.event.type), [
        EventType.PICKUP,
      ]);
    });
  });
}
