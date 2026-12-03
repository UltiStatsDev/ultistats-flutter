import 'package:ultistats/features/match_game/data/match_session.dart';
import 'package:ultistats/features/match_game/domain/match_game_state.dart';
import 'package:ultistats/features/matches/data/models/match_detail_model.dart';
import 'package:ultistats/features/matches/domain/entities/event.dart';
import 'package:ultistats/features/matches/domain/entities/match_detail.dart';
import 'package:ultistats/features/matches/domain/entities/match_participant.dart';
import 'package:ultistats/features/matches/domain/entities/match_team.dart';

const _version = 1;

Map<String, dynamic> encodeMatchSession(MatchSession session) {
  return {
    'version': _version,
    if (session.state != null) 'state': _encodeState(session.state!),
    if (session.undoState != null)
      'undoState': _encodeState(session.undoState!),
    if (session.undoTargetOpId != null)
      'undoTargetOpId': session.undoTargetOpId,
    'ops': session.ops.map(_encodeOp).toList(),
  };
}

MatchSession? decodeMatchSession(Map<String, dynamic> json) {
  if (json['version'] != _version) return null;

  try {
    final stateJson = json['state'];
    final undoJson = json['undoState'];
    final opsJson = json['ops'];

    return MatchSession(
      state: stateJson is Map<String, dynamic> ? _decodeState(stateJson) : null,
      undoState: undoJson is Map<String, dynamic>
          ? _decodeState(undoJson)
          : null,
      undoTargetOpId: json['undoTargetOpId'] as String?,
      ops: opsJson is List
          ? opsJson.whereType<Map<String, dynamic>>().map(_decodeOp).toList()
          : const [],
    );
  } catch (_) {
    // Битый или устаревший снимок не должен мешать начать матч заново.
    return null;
  }
}

Map<String, dynamic> _encodeState(MatchGameState state) {
  return switch (state) {
    GameStateError() => throw UnsupportedError(
      'GameStateError cannot be persisted',
    ),
    GameStateFinished() => {
      'kind': 'finished',
      'match': _encodeMatch(state.match),
      'isSyncing': state.isSyncing,
    },
    GameStateLineupSelection() => {
      'kind': 'lineup',
      'match': _encodeMatch(state.match),
      'team1SelectedIds': state.team1SelectedIds.toList(),
      'team2SelectedIds': state.team2SelectedIds.toList(),
      if (state.pullingTeamId != null) 'pullingTeamId': state.pullingTeamId,
    },
    GameStatePullerSelection() => {'kind': 'puller', ..._encodeLineup(state)},
    GameStateTakerSelection() => {
      'kind': 'taker',
      ..._encodeLineup(state),
      if (state.pullPuller != null)
        'pullPullerId': state.pullPuller!.participantId,
    },
    GameStatePlaying() => {
      'kind': 'playing',
      ..._encodeLineup(state),
      'currentThrowerId': state.currentThrower.participantId,
    },
    GameStateWithLineup() => throw UnsupportedError(
      'Unknown lineup state: ${state.runtimeType}',
    ),
    GameStateTimeout() => {
      'kind': 'timeout',
      'match': _encodeMatch(state.match),
      'startedAt': state.startedAt.toIso8601String(),
      'resumeState': _encodeState(state.resumeState),
    },
    GameStateHalftime() => {
      'kind': 'halftime',
      'match': _encodeMatch(state.match),
      'startedAt': state.startedAt.toIso8601String(),
      'resumeState': _encodeState(state.resumeState),
    },
  };
}

Map<String, dynamic> _encodeLineup(GameStateWithLineup state) {
  return {
    'match': _encodeMatch(state.match),
    'activeTeamId': state.activeTeam.id,
    'activeLineupIds': state.activeTeamLineup
        .map((p) => p.participantId)
        .toList(),
    'opponentTeamId': state.opponentTeam.id,
    'opponentLineupIds': state.opponentTeamLineup
        .map((p) => p.participantId)
        .toList(),
  };
}

Map<String, dynamic> _encodeMatch(MatchDetail match) =>
    MatchDetailModel.fromEntity(match).toJson();

MatchGameState _decodeState(Map<String, dynamic> json) {
  final match = MatchDetailModel.fromJson(
    json['match'] as Map<String, dynamic>,
  ).toEntity();

  return switch (json['kind']) {
    'finished' => GameStateFinished(
      match: match,
      isSyncing: json['isSyncing'] as bool? ?? false,
    ),
    'lineup' => GameStateLineupSelection(
      match: match,
      team1SelectedIds: _decodeIds(json['team1SelectedIds']),
      team2SelectedIds: _decodeIds(json['team2SelectedIds']),
      pullingTeamId: json['pullingTeamId'] as String?,
    ),
    'puller' => GameStatePullerSelection(
      match: match,
      activeTeam: _team(match, json['activeTeamId'] as String),
      activeTeamLineup: _lineup(match, json['activeLineupIds']),
      opponentTeam: _team(match, json['opponentTeamId'] as String),
      opponentTeamLineup: _lineup(match, json['opponentLineupIds']),
    ),
    'taker' => GameStateTakerSelection(
      match: match,
      activeTeam: _team(match, json['activeTeamId'] as String),
      activeTeamLineup: _lineup(match, json['activeLineupIds']),
      opponentTeam: _team(match, json['opponentTeamId'] as String),
      opponentTeamLineup: _lineup(match, json['opponentLineupIds']),
      pullPuller: _participantOrNull(match, json['pullPullerId'] as String?),
    ),
    'playing' => GameStatePlaying(
      match: match,
      activeTeam: _team(match, json['activeTeamId'] as String),
      activeTeamLineup: _lineup(match, json['activeLineupIds']),
      opponentTeam: _team(match, json['opponentTeamId'] as String),
      opponentTeamLineup: _lineup(match, json['opponentLineupIds']),
      currentThrower: _participant(match, json['currentThrowerId'] as String),
    ),
    'timeout' => GameStateTimeout(
      resumeState:
          _decodeState(json['resumeState'] as Map<String, dynamic>)
              as GameStatePlaying,
      startedAt: DateTime.parse(json['startedAt'] as String),
    ),
    'halftime' => GameStateHalftime(
      resumeState:
          _decodeState(json['resumeState'] as Map<String, dynamic>)
              as GameStateLineupSelection,
      startedAt: DateTime.parse(json['startedAt'] as String),
    ),
    final kind => throw FormatException('Unknown game state kind: $kind'),
  };
}

Set<String> _decodeIds(Object? value) {
  if (value is! List) return const {};
  return value.whereType<String>().toSet();
}

MatchTeam _team(MatchDetail match, String teamId) {
  return match.teams.firstWhere(
    (team) => team.id == teamId,
    orElse: () => throw FormatException('Unknown team: $teamId'),
  );
}

List<MatchParticipant> _lineup(MatchDetail match, Object? value) {
  final ids = _decodeIds(value);
  final byId = {
    for (final team in match.teams)
      for (final participant in team.participants)
        participant.participantId: participant,
  };

  return ids
      .map(
        (id) => byId[id] ?? (throw FormatException('Unknown participant: $id')),
      )
      .toList();
}

MatchParticipant _participant(MatchDetail match, String id) =>
    _participantOrNull(match, id) ??
    (throw FormatException('Unknown participant: $id'));

MatchParticipant? _participantOrNull(MatchDetail match, String? id) {
  if (id == null) return null;
  for (final team in match.teams) {
    for (final participant in team.participants) {
      if (participant.participantId == id) return participant;
    }
  }
  return null;
}

Map<String, dynamic> _encodeOp(MatchSessionOp op) {
  return switch (op) {
    SendEventOp() => {
      'kind': 'send',
      'id': op.id,
      'event': _encodeEvent(op.event),
      'sent': op.sent,
      'failed': op.failed,
    },
    UndoEventOp() => {'kind': 'undo', 'id': op.id, 'targetId': op.targetId},
  };
}

MatchSessionOp _decodeOp(Map<String, dynamic> json) {
  return switch (json['kind']) {
    'send' => SendEventOp(
      id: json['id'] as String,
      event: _decodeEvent(json['event'] as Map<String, dynamic>),
      sent: json['sent'] as bool? ?? false,
      failed: json['failed'] as bool? ?? false,
    ),
    'undo' => UndoEventOp(
      id: json['id'] as String,
      targetId: json['targetId'] as String,
    ),
    final kind => throw FormatException('Unknown session op kind: $kind'),
  };
}

Map<String, dynamic> _encodeEvent(Event event) {
  return {
    'type': event.type.name,
    'occurredAt': event.occurredAt.toIso8601String(),
    if (event is TeamEvent) 'teamId': event.teamId,
    if (event is Event1) 'participantId': event.participantId,
    if (event is Event2) 'toParticipantId': event.toParticipantId,
  };
}

Event _decodeEvent(Map<String, dynamic> json) {
  final type = EventType.values.byName(json['type'] as String);
  final occurredAt = DateTime.parse(json['occurredAt'] as String);
  final teamId = json['teamId'] as String?;
  final participantId = json['participantId'] as String?;
  final toParticipantId = json['toParticipantId'] as String?;

  if (teamId != null) {
    return TeamEvent(occurredAt: occurredAt, type: type, teamId: teamId);
  }
  if (toParticipantId != null) {
    return Event2(
      occurredAt: occurredAt,
      type: type,
      participantId: participantId!,
      toParticipantId: toParticipantId,
    );
  }
  if (participantId != null) {
    return Event1(
      occurredAt: occurredAt,
      type: type,
      participantId: participantId,
    );
  }
  return MatchEvent(occurredAt: occurredAt, type: type);
}
