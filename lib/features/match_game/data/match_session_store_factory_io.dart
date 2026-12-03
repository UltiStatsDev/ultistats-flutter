import 'dart:convert';
import 'dart:io';

import 'package:ultistats/core/logging/app_logger.dart';
import 'package:ultistats/features/match_game/data/match_session.dart';
import 'package:ultistats/features/match_game/data/match_session_codec.dart';

import 'match_session_store.dart';

MatchSessionStore createMatchSessionStore(String? supportDirectory) =>
    _FileMatchSessionStore(supportDirectory);

class _FileMatchSessionStore implements MatchSessionStore {
  _FileMatchSessionStore(this._supportDirectory);

  final String? _supportDirectory;

  /// Значения, уже прочитанные с диска или сохранённые в этой сессии.
  final Map<String, MatchSession?> _cache = {};

  /// Очередь записи на диск по матчам, чтобы записи не обгоняли друг друга.
  final Map<String, Future<void>> _writes = {};

  @override
  MatchSession? read(String matchId) {
    if (_cache.containsKey(matchId)) return _cache[matchId];

    final file = _file(matchId);
    MatchSession? session;
    if (file != null && file.existsSync()) {
      try {
        final json = jsonDecode(file.readAsStringSync());
        if (json is Map<String, dynamic>) {
          session = decodeMatchSession(json);
        }
      } catch (error, stackTrace) {
        log(
          'Failed to read match session $matchId',
          error: error,
          stackTrace: stackTrace,
          name: 'MatchSessionStore',
          level: AppLogLevel.warning,
        );
      }
    }

    _cache[matchId] = session;
    return session;
  }

  @override
  void save(String matchId, MatchSession session) {
    _cache[matchId] = session;
    _flush(matchId);
  }

  @override
  void delete(String matchId) {
    _cache[matchId] = null;
    _flush(matchId);
  }

  File? _file(String matchId) {
    final directory = _supportDirectory;
    if (directory == null || directory.isEmpty) return null;
    return File('$directory/match_sessions/$matchId.json');
  }

  void _flush(String matchId) {
    final file = _file(matchId);
    if (file == null) return;

    final session = _cache[matchId];
    final previous = _writes[matchId] ?? Future<void>.value();
    _writes[matchId] = previous.then((_) async {
      try {
        if (session == null) {
          if (file.existsSync()) file.deleteSync();
          return;
        }

        await file.parent.create(recursive: true);
        await file.writeAsString(jsonEncode(encodeMatchSession(session)));
      } catch (error, stackTrace) {
        log(
          'Failed to write match session $matchId',
          error: error,
          stackTrace: stackTrace,
          name: 'MatchSessionStore',
          level: AppLogLevel.warning,
        );
      }
    });
  }
}
