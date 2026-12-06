import 'package:equatable/equatable.dart';

/// Les quatre verdicts que le serveur rend pour une pièce et un véhicule.
///
/// Ils viennent de `PartCompatibilityAssessment` et ne se déduisent pas les
/// uns des autres :
///
///  - [confirmed] : une ligne déclarée ET documentée, dont tous les critères
///    exigés sont connus et satisfaits ;
///  - [candidate] : la pièce peut convenir, mais un critère du véhicule manque
///    ou la preuve ne suffit pas — jamais présenté comme certain ;
///  - [excluded] : chaque ligne du catalogue pour ce modèle est contredite par
///    un critère connu du véhicule ;
///  - [unknown] : le catalogue n'a aucune ligne pour ce modèle. Ce n'est pas
///    une incompatibilité.
///
/// ── POURQUOI CETTE CLASSE EXISTE ────────────────────────────────────────────
///
/// L'application ne lisait que `compatible` et `compatibility_ready`, qui ne
/// valent vrai que pour « confirmed ». Les trois autres verdicts tombaient donc
/// dans la même case, « non déterminé — renseignez la motorisation », même
/// quand la motorisation était déjà saisie et que ce qui manquait était une
/// source du constructeur. Le propriétaire se voyait réclamer un champ qu'il ne
/// pouvait pas remplir davantage.
enum VerdictStatus { confirmed, candidate, excluded, unknown }

class CompatibilityVerdict extends Equatable {
  final VerdictStatus status;

  /// Ce qui manque pour trancher : des critères du véhicule (`engine_code`,
  /// `trim_id`…) et/ou `evidence`, la preuve que seul le catalogue peut
  /// apporter.
  final List<String> missingCriteria;

  /// Les critères connus du véhicule qui contredisent le catalogue.
  final List<String> excludedCriteria;

  final String? reason;

  const CompatibilityVerdict({
    required this.status,
    this.missingCriteria = const [],
    this.excludedCriteria = const [],
    this.reason,
  });

  /// La clé de la preuve, dans `missing_criteria`.
  static const evidence = 'evidence';

  /// Les critères qu'un propriétaire peut renseigner sur son véhicule.
  static const vehicleCriteria = {
    'year',
    'trim_id',
    'engine_type_id',
    'drivetrain_id',
    'engine_code',
    'chassis_code',
    'specification_market',
    'manufacturing_month',
  };

  /// Nul quand la réponse ne porte pas de verdict lisible : un serveur plus
  /// ancien, ou un statut que cette version ne connaît pas. L'appelant retombe
  /// alors sur les anciens booléens, sans rien inventer.
  static CompatibilityVerdict? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;

    final status = switch (json['status']) {
      'confirmed' => VerdictStatus.confirmed,
      'candidate' => VerdictStatus.candidate,
      'excluded' => VerdictStatus.excluded,
      'unknown' => VerdictStatus.unknown,
      _ => null,
    };
    if (status == null) return null;

    List<String> liste(Object? brut) => (brut is List ? brut : const [])
        .whereType<String>()
        .toList(growable: false);

    return CompatibilityVerdict(
      status: status,
      missingCriteria: liste(json['missing_criteria']),
      excludedCriteria: liste(json['excluded_criteria']),
      reason: json['reason'] as String?,
    );
  }

  /// Les critères du véhicule à renseigner, sans la preuve.
  List<String> get missingVehicleCriteria =>
      missingCriteria.where(vehicleCriteria.contains).toList(growable: false);

  /// Vrai quand il manque la preuve, ce que le propriétaire ne peut pas
  /// apporter en complétant son véhicule.
  bool get needsEvidence => missingCriteria.contains(evidence);

  /// Un critère touche-t-il au moteur ? Il mène alors à l'édition du moteur
  /// plutôt qu'à la fiche entière.
  bool get needsEngineInfo =>
      missingCriteria.contains('engine_code') ||
      missingCriteria.contains('engine_type_id');

  @override
  List<Object?> get props => [
    status,
    missingCriteria,
    excludedCriteria,
    reason,
  ];
}
