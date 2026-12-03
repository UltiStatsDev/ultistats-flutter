import 'package:json_annotation/json_annotation.dart';
import 'package:ultistats/features/matches/domain/entities/match_participant.dart';

part 'match_participant_model.g.dart';

@JsonSerializable()
class MatchParticipantModel {
  final String participantId;
  final String kind;
  final String? firstName;
  final String? lastName;
  final String displayName;
  final String? photoUrl;
  final int? number;

  const MatchParticipantModel({
    required this.participantId,
    required this.kind,
    required this.firstName,
    required this.lastName,
    required this.displayName,
    required this.number,
    required this.photoUrl,
  });

  factory MatchParticipantModel.fromJson(Map<String, dynamic> json) =>
      _$MatchParticipantModelFromJson(json);

  /// Снимок участника для локального восстановления сессии.
  factory MatchParticipantModel.fromEntity(MatchParticipant participant) {
    return MatchParticipantModel(
      participantId: participant.participantId,
      kind: switch (participant.kind) {
        ParticipantKind.player => 'PLAYER',
        ParticipantKind.unknown => 'UNKNOWN',
      },
      firstName: participant.firstName,
      lastName: participant.lastName,
      displayName: participant.displayName,
      photoUrl: participant.photoUrl,
      number: participant.number,
    );
  }

  Map<String, dynamic> toJson() => _$MatchParticipantModelToJson(this);

  MatchParticipant toEntity() {
    return MatchParticipant(
      participantId: participantId,
      kind: ParticipantKind.parse(kind),
      firstName: firstName,
      lastName: lastName,
      displayName: displayName,
      number: number,
      photoUrl: photoUrl,
    );
  }
}
