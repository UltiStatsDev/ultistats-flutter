import 'package:ultistats/features/match_game/data/match_session.dart';

import 'match_session_store.dart';

/// На web файловой системы нет, поэтому снимок живёт только в памяти.
MatchSessionStore createMatchSessionStore(String? supportDirectory) =>
    _MemoryMatchSessionStore();

class _MemoryMatchSessionStore implements MatchSessionStore {
  final Map<String, MatchSession> _sessions = {};

  @override
  MatchSession? read(String matchId) => _sessions[matchId];

  @override
  void save(String matchId, MatchSession session) {
    _sessions[matchId] = session;
  }

  @override
  void delete(String matchId) {
    _sessions.remove(matchId);
  }
}
