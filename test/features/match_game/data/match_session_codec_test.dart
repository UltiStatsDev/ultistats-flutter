import 'package:flutter_test/flutter_test.dart';
import 'package:ultistats/features/match_game/data/match_session.dart';
import 'package:ultistats/features/match_game/data/match_session_codec.dart';
import 'package:ultistats/features/match_game/domain/match_game_state.dart';
import 'package:ultistats/features/matches/domain/entities/event.dart';
import 'package:ultistats/features/matches/domain/entities/match_detail.dart';
import 'package:ultistats/features/matches/domain/entities/match_participant.dart';
import 'package:ultistats/features/matches/domain/entities/match_team.dart';

MatchParticipant _player(String id) => MatchParticipant(
  participantId: id,
  kind: ParticipantKind.player,
  firstName: null,
  lastName: null,
  displayName: id,
  number: null,
  photoUrl: null,
);

final _match = MatchDetail(
  id: 'match-1',
  teams: [
    MatchTeam(
      id: 'team-1',
      name: 'Team One',
      score: 2,
      participants: [_player('p-1'), _player('p-2')],
      city: null,
      photoUrl: null,
    ),
    MatchTeam(
      id: 'team-2',
      name: 'Team Two',
      score: 1,
      participants: [_player('p-3'), _player('p-4')],
      city: null,
      photoUrl: null,
    ),
  ],
  eventCount: 12,
  playersPerTeam: 2,
  status: MatchStatus.inProgress,
);

void main() {
  group('match session codec', () {
    test('восстанавливает выбор состава', () {
      final session = MatchSession(
        state: GameStateLineupSelection(
          match: _match,
          team1SelectedIds: const {'p-1', 'p-2'},
          team2SelectedIds: const {'p-3', 'p-4'},
          pullingTeamId: 'team-1',
        ),
      );

      final restored = decodeMatchSession(encodeMatchSession(session))!;
      final state = restored.state! as GameStateLineupSelection;

      expect(state.match.id, 'match-1');
      expect(state.match.teams[0].score, 2);
      expect(state.match.teams[1].score, 1);
      expect(state.team1SelectedIds, {'p-1', 'p-2'});
      expect(state.team2SelectedIds, {'p-3', 'p-4'});
      expect(state.pullingTeamId, 'team-1');
    });

    test('восстанавливает состояние игры и состав на поле', () {
      final activeTeam = _match.teams[0];
      final opponentTeam = _match.teams[1];
      final state = GameStatePlaying(
        match: _match,
        activeTeam: activeTeam,
        activeTeamLineup: [activeTeam.participants[0]],
        opponentTeam: opponentTeam,
        opponentTeamLineup: [opponentTeam.participants[1]],
        currentThrower: activeTeam.participants[0],
      );

      final restored =
          decodeMatchSession(
                encodeMatchSession(MatchSession(state: state)),
              )!.state!
              as GameStatePlaying;

      expect(restored.activeTeam.id, 'team-1');
      expect(restored.opponentTeam.id, 'team-2');
      expect(restored.activeTeamLineup.single.participantId, 'p-1');
      expect(restored.opponentTeamLineup.single.participantId, 'p-4');
      expect(restored.currentThrower.participantId, 'p-1');
    });

    test('восстанавливает таймаут и точку отмены', () {
      final playing = GameStatePlaying(
        match: _match,
        activeTeam: _match.teams[0],
        activeTeamLineup: [_match.teams[0].participants[0]],
        opponentTeam: _match.teams[1],
        opponentTeamLineup: [_match.teams[1].participants[0]],
        currentThrower: _match.teams[0].participants[0],
      );
      final startedAt = DateTime(2026, 1, 2, 3, 4, 5);
      final session = MatchSession(
        state: GameStateTimeout(resumeState: playing, startedAt: startedAt),
        undoState: playing,
        undoTargetOpId: 'op-1',
      );

      final restored = decodeMatchSession(encodeMatchSession(session))!;
      final timeout = restored.state! as GameStateTimeout;

      expect(timeout.startedAt, startedAt);
      expect(timeout.resumeState.currentThrower.participantId, 'p-1');
      expect(restored.undoState, isA<GameStatePlaying>());
      expect(restored.undoTargetOpId, 'op-1');
    });

    test('восстанавливает очередь событий', () {
      final occurredAt = DateTime(2026, 1, 2, 3, 4, 5);
      final session = MatchSession(
        ops: [
          SendEventOp(
            id: 'op-1',
            event: Event2.goal(
              occurredAt: occurredAt,
              participantId: 'p-1',
              toParticipantId: 'p-2',
            ),
            sent: true,
          ),
          const UndoEventOp(id: 'op-2', targetId: 'op-1'),
        ],
      );

      final restored = decodeMatchSession(encodeMatchSession(session))!;
      final send = restored.ops[0] as SendEventOp;
      final undo = restored.ops[1] as UndoEventOp;
      final event = send.event as Event2;

      expect(send.id, 'op-1');
      expect(send.sent, isTrue);
      expect(event.type, EventType.GOAL);
      expect(event.participantId, 'p-1');
      expect(event.toParticipantId, 'p-2');
      expect(event.occurredAt, occurredAt);
      expect(undo.targetId, 'op-1');
    });

    test('игнорирует снимок другой версии', () {
      expect(decodeMatchSession({'version': 999, 'ops': []}), isNull);
    });
  });
}
