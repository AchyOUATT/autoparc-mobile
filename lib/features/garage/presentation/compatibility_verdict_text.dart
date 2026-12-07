import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../data/models/compatibility_verdict.dart';

/// Le libellé d'un critère de compatibilité, avec son article : « le code
/// moteur », « l'année ». Nul pour une clé que cette version ne connaît pas —
/// on n'invente pas de libellé, on l'omet.
String? criterionLabel(AppLocalizations l10n, String key) => switch (key) {
  'year' => l10n.garageCriterionYear,
  'trim_id' => l10n.garageCriterionTrim,
  'engine_type_id' => l10n.garageCriterionEngineType,
  'drivetrain_id' => l10n.garageCriterionDrivetrain,
  'engine_code' => l10n.garageCriterionEngineCode,
  'chassis_code' => l10n.garageCriterionChassis,
  'specification_market' => l10n.garageCriterionMarket,
  'manufacturing_month' => l10n.garageCriterionMonth,
  _ => null,
};

String _liste(AppLocalizations l10n, Iterable<String> cles) =>
    cles.map((cle) => criterionLabel(l10n, cle)).whereType<String>().join(', ');

/// Ce que l'écran dit d'un verdict : une icône, un libellé, et — quand il y a
/// quelque chose à faire ou à savoir — une explication.
///
/// L'explication DÉSIGNE la vraie cause. « Renseignez la motorisation » n'est
/// dit que si un critère du véhicule manque. Quand c'est la preuve qui manque,
/// le propriétaire n'a rien à saisir de plus : on le dit, et on lui demande de
/// vérifier la référence, pas de compléter un champ qui ne changerait rien.
typedef VerdictPresentation = ({
  IconData icon,
  Color color,
  String label,
  String? detail,
});

VerdictPresentation presentVerdict(
  AppLocalizations l10n,
  CompatibilityVerdict verdict,
) {
  switch (verdict.status) {
    case VerdictStatus.confirmed:
      return (
        icon: Icons.check_circle,
        color: Colors.green,
        label: l10n.catalogFitmentYes,
        detail: null,
      );
    case VerdictStatus.candidate:
      final manquants = _liste(l10n, verdict.missingVehicleCriteria);
      final phrases = [
        if (manquants.isNotEmpty)
          l10n.catalogFitmentCandidateMissingDetail(manquants),
        if (verdict.needsEvidence) l10n.catalogFitmentCandidateEvidenceDetail,
      ];
      return (
        icon: Icons.help_outline,
        color: Colors.amber.shade700,
        label: l10n.catalogFitmentUnsure,
        detail: phrases.isEmpty ? null : phrases.join(' '),
      );
    case VerdictStatus.excluded:
      final criteres = _liste(l10n, verdict.excludedCriteria);
      return (
        icon: Icons.cancel,
        color: Colors.red,
        label: l10n.catalogFitmentNo,
        detail: criteres.isEmpty
            ? null
            : l10n.catalogFitmentExcludedDetail(criteres),
      );
    case VerdictStatus.unknown:
      return (
        icon: Icons.help_outline,
        color: Colors.grey,
        label: l10n.catalogFitmentUnknown,
        detail: l10n.catalogFitmentNoDataDetail,
      );
  }
}
