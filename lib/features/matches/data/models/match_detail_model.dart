import 'package:json_annotation/json_annotation.dart';
import 'package:ultistats/features/matches/data/models/match_team_model.dart';
import 'package:ultistats/features/matches/domain/entities/match_detail.dart';

part 'match_detail_model.g.dart';

@JsonSerializable(explicitToJson: true)
class MatchDetailModel {
  final String id;
  final List<MatchTeamModel> teams;
  final int eventCount;
  final int playersPerTeam;
  final DateTime? plannedStartTimestamp;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final String status;

  const MatchDetailModel({
    required this.id,
    required this.teams,
    required this.eventCount,
    required this.playersPerTeam,
    required this.status,
    this.plannedStartTimestamp,
    this.startedAt,
    this.endedAt,
  });

  factory MatchDetailModel.fromJson(Map<String, dynamic> json) =>
      _$MatchDetailModelFromJson(json);

  /// Снимок матча для локального восстановления сессии.
  factory MatchDetailModel.fromEntity(MatchDetail match) {
    return MatchDetailModel(
      id: match.id,
      teams: match.teams.map(MatchTeamModel.fromEntity).toList(),
      eventCount: match.eventCount,
      playersPerTeam: match.playersPerTeam,
      plannedStartTimestamp: match.plannedStartTimestamp,
      startedAt: match.startedAt,
      endedAt: match.endedAt,
      status: switch (match.status) {
        MatchStatus.planned => 'PLANNED',
        MatchStatus.inProgress => 'IN_PROGRESS',
        MatchStatus.finished => 'FINISHED',
      },
    );
  }

  Map<String, dynamic> toJson() => _$MatchDetailModelToJson(this);

  MatchDetail toEntity() {
    return MatchDetail(
      id: id,
      teams: teams.map((t) => t.toEntity()).toList(),
      eventCount: eventCount,
      playersPerTeam: playersPerTeam,
      plannedStartTimestamp: plannedStartTimestamp,
      startedAt: startedAt,
      endedAt: endedAt,
      status: MatchStatus.parse(status),
    );
  }
}
