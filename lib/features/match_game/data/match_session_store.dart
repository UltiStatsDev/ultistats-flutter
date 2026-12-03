import 'package:ultistats/features/match_game/data/match_session.dart';

/// Хранилище снимков игровых сессий.
///
/// Работает синхронно: экран матча восстанавливает состояние прямо в `build`,
/// не показывая промежуточный экран загрузки. Запись на диск выполняется в
/// фоне, а источником истины остаётся память.
abstract class MatchSessionStore {
  /// Снимок матча или `null`, если сессии нет.
  MatchSession? read(String matchId);

  /// Сохраняет снимок. Последующие чтения сразу видят новое значение.
  void save(String matchId, MatchSession session);

  /// Удаляет снимок матча.
  void delete(String matchId);
}
