import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/garage_repository.dart';
import '../../data/models/compatibility_verdict.dart';
import '../../data/models/owned_vehicle.dart';
import '../compatibility_verdict_text.dart';
import '../providers/garage_provider.dart';
import '../widgets/engine_details.dart';
import '../../../../features/catalog/data/models/part.dart';
import '../../../../core/utils/currency_format.dart';
import '../../../../core/api/api_exception.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../needs/presentation/need_draft.dart';
import '../../../needs/presentation/widgets/catalog_need_cta.dart';

// ── Provider family ──────────────────────────────────────────────────

/// La clé porte le véhicule ET la catégorie : ouvrir « Pneus » après un contrôle
/// ne doit pas resservir la liste complète mise en cache pour ce véhicule.
typedef _Demande = ({int ownedVehicleId, int? categoryId});

/// Les pièces du véhicule, verdict à l'appui.
///
/// ── LA LISTE DEMANDE LES PIÈCES « À CONFIRMER » ─────────────────────────────
///
/// Le serveur ne rend par défaut que les pièces CONFIRMÉES : une ligne
/// déclarée, documentée, dont tous les critères du véhicule sont connus. Dès que
/// la source manque — c'est le cas de toutes les pièces de rechange du
/// catalogue —, la liste revenait vide et l'écran concluait « aucune pièce »,
/// ou réclamait la motorisation. `include_candidates` ajoute les pièces que le
/// catalogue rattache au modèle ; chacune porte son verdict, affiché sur sa
/// ligne. Rien n'est présenté comme confirmé qui ne le soit.
///
/// Une pièce que le serveur juge exclue n'a rien à faire dans une liste de
/// pièces pour ce véhicule : on l'écarte si le serveur la rend quand même.
final _compatiblePartsProvider = FutureProvider.autoDispose
    .family<List<Part>, _Demande>((ref, demande) async {
      final parts = await ref
          .read(garageRepositoryProvider)
          .compatibleParts(
            demande.ownedVehicleId,
            categoryId: demande.categoryId,
            includeCandidates: true,
          );

      return parts
          .where(
            (p) =>
                p.verdict == null ||
                p.verdict!.status == VerdictStatus.confirmed ||
                p.verdict!.status == VerdictStatus.candidate,
          )
          .toList(growable: false);
    });

// ── Page ─────────────────────────────────────────────────────────────

class CompatiblePartsPage extends ConsumerWidget {
  final int ownedVehicleId;
  final OwnedVehicle? vehicle;

  /// Catégorie à laquelle se limiter, et son nom pour le titre.
  ///
  /// Renseignées quand on arrive depuis un contrôle avant voyage : un pneu usé
  /// mène au rayon des pneus, pas à cinq cents pièces parmi lesquelles il
  /// faudrait retrouver celle dont on vient de parler.
  final int? categoryId;
  final String? categoryLabel;

  const CompatiblePartsPage({
    super.key,
    required this.ownedVehicleId,
    this.vehicle,
    this.categoryId,
    this.categoryLabel,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final demande = (ownedVehicleId: ownedVehicleId, categoryId: categoryId);
    final partsAsync = ref.watch(_compatiblePartsProvider(demande));

    // Le véhicule le plus récent du garage : la fiche reçue par la route date
    // du moment où on a ouvert l'écran, et le code moteur saisi depuis le
    // bandeau doit le faire disparaître sans quitter la page.
    final vehicle =
        ref
            .watch(garageProvider)
            .valueOrNull
            ?.where((v) => v.id == ownedVehicleId)
            .firstOrNull ??
        this.vehicle;

    final title = categoryLabel != null
        ? '$categoryLabel — ${vehicle?.displayName ?? AppLocalizations.of(context).garageMyVehicle}'
        : vehicle != null
        ? AppLocalizations.of(context)
              .garageMatchingPartsForVehicle((vehicle.displayName).toString())
        : AppLocalizations.of(context).garageMatchingPartsTitle;

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        centerTitle: false,
        bottom: vehicle != null && vehicle.compatibilityReady == false
            ? PreferredSize(
                preferredSize: const Size.fromHeight(36),
                // Le bandeau ouvre la saisie du code moteur : le demander sans
                // dire où le saisir laissait le propriétaire chercher le champ.
                child: InkWell(
                  key: const Key('compatible-parts-engine-banner'),
                  onTap: () async {
                    final saved = await showEngineDetailsDialog(
                      context,
                      vehicle,
                    );
                    if (saved) ref.invalidate(_compatiblePartsProvider(demande));
                  },
                  child: Container(
                    width: double.infinity,
                    color: Colors.orange.shade700,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.info_outline,
                          color: Colors.white,
                          size: 16,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            AppLocalizations.of(
                              context,
                            ).garageMatchingPartsLimitedCode,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : null,
      ),
      body: partsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off, size: 48),
              const SizedBox(height: 12),
              Text(
                messageFor(e, l10n: AppLocalizations.of(context)),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => ref.invalidate(_compatiblePartsProvider(demande)),
                child: Text(AppLocalizations.of(context).commonRetry),
              ),
            ],
          ),
        ),
        data: (parts) => parts.isEmpty
            ? _EmptyParts(vehicle: vehicle, categoryId: categoryId)
            : _PartsList(
                parts: parts,
                vehicle: vehicle,
                categoryId: categoryId,
              ),
      ),
    );
  }
}

// ── Liste ─────────────────────────────────────────────────────────────

class _PartsList extends StatelessWidget {
  final List<Part> parts;
  final OwnedVehicle? vehicle;
  final int? categoryId;
  const _PartsList({required this.parts, this.vehicle, this.categoryId});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          sliver: SliverToBoxAdapter(
            child: Text(
              l10n.garageMatchingPartsCount(parts.length),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        // Aucune pièce confirmée : on le dit une fois, en tête, plutôt que de
        // laisser croire à une liste de pièces garanties.
        if (parts.every((p) => p.verdict?.status != VerdictStatus.confirmed))
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            sliver: SliverToBoxAdapter(
              child: Text(
                l10n.garagePartsCandidatesNotice,
                key: const Key('compatible-parts-candidates-notice'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        SliverList.separated(
          itemCount: parts.length,
          separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
          itemBuilder: (_, i) => _PartTile(part: parts[i]),
        ),
        SliverToBoxAdapter(
          child: CatalogNeedEndOfListCard(
            onEmit: () => openNeedForm(
              context,
              NeedDraft.fromCompatibleParts(
                l10n,
                vehicle: vehicle,
                categoryId: categoryId,
              ),
            ),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

class _PartTile extends StatelessWidget {
  final Part part;
  const _PartTile({required this.part});

  static const _typeColors = {
    'oem': Colors.blue,
    'oes': Colors.teal,
    'aftermarket': Colors.orange,
    'salvage': Colors.grey,
  };

  /// La référence, et sous elle le verdict de la pièce pour CE véhicule.
  Widget? _subtitle(BuildContext context, ColorScheme cs) {
    final verdict = part.verdict;
    final presentation = verdict == null
        ? null
        : presentVerdict(AppLocalizations.of(context), verdict);

    if (part.sku == null && presentation == null) return null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (part.sku != null)
          Text(
            part.sku!,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontFamily: 'monospace', color: cs.outline),
          ),
        if (presentation != null)
          Row(
            key: Key('part-verdict-${part.id}'),
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(presentation.icon, size: 12, color: presentation.color),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  presentation.label,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: presentation.color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = _typeColors[part.type] ?? Colors.grey;

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.15),
        child: part.type == null || part.type!.isEmpty
            ? Icon(Icons.settings_outlined, color: color, size: 20)
            : Text(
                part.type!.substring(0, 1).toUpperCase(),
                style: TextStyle(color: color, fontWeight: FontWeight.bold),
              ),
      ),
      title: Text(part.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: _subtitle(context, cs),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            formatXofShort(part.pricing.sellingPrice),
            style: TextStyle(fontWeight: FontWeight.w700, color: cs.primary),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                part.isAvailableForSale ? Icons.check_circle : Icons.cancel,
                size: 12,
                color: part.isAvailableForSale ? Colors.green : Colors.red,
              ),
              const SizedBox(width: 3),
              Text(
                part.seller != null && !part.stock.hasQuantity
                    ? (part.stock.isAvailable
                          ? AppLocalizations.of(context).catalogStockIn
                          : AppLocalizations.of(context).catalogStockOut)
                    : '${part.stock.quantity}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ],
      ),
      onTap: () => context.push('/parts/${part.id}', extra: part),
    );
  }
}

// ── Vide ──────────────────────────────────────────────────────────────

/// Aucun résultat — et l'écran doit dire lequel des deux vides c'est.
///
/// « Aucune pièce compatible trouvée » laissait deviner : le catalogue est-il
/// vide pour ce modèle, ou manque-t-il une information sur le véhicule ? Les
/// deux causes appellent des gestes opposés, et l'une des deux se répare en
/// trente secondes.
///
/// Dans tous les cas on propose une sortie : parcourir le catalogue entier, ou
/// déposer un besoin — ce qui transforme une impasse en signal pour l'équipe,
/// puisque chaque besoin notifie le personnel.
class _EmptyParts extends StatelessWidget {
  final OwnedVehicle? vehicle;
  final int? categoryId;
  const _EmptyParts({this.vehicle, this.categoryId});

  bool get _motorisationManquante => vehicle?.hasMotorisationData == false;

  String _titre(BuildContext context) => _motorisationManquante
      ? AppLocalizations.of(context).garageUnknownEngineTitle
      : AppLocalizations.of(context).garageNoMatchingPartsTitle;

  String _explication(BuildContext context) {
    if (_motorisationManquante) {
      return AppLocalizations.of(context).garageUnknownEngineBody;
    }

    final modele = vehicle?.identity.model;

    return modele == null
        ? AppLocalizations.of(context).garageNoVehiclePartsBody
        : AppLocalizations.of(context)
              .garageNoModelPartsBody((modele).toString());
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _motorisationManquante
                  ? Icons.help_outline
                  : Icons.settings_outlined,
              size: 56,
              color: cs.outline,
            ),
            const SizedBox(height: 14),
            Text(
              _titre(context),
              style: Theme.of(context).textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              _explication(context),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 24),

            if (_motorisationManquante)
              FilledButton.icon(
                // La fiche du véhicule concerné, pas la liste du garage : le
                // bouton disait « Compléter mon véhicule » et menait à un écran
                // où il fallait encore retrouver lequel.
                onPressed: () => vehicle == null
                    ? context.push('/garage')
                    : context.push('/garage/${vehicle!.id}/edit', extra: vehicle),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(
                  AppLocalizations.of(context).garageCompleteVehicleAction,
                ),
              ),

            // Le besoin n'est pas un lot de consolation : c'est le seul canal
            // qui prévienne l'équipe qu'une demande existe sans réponse.
            CatalogNeedEmptyPrompt(
              onEmit: () => openNeedForm(
                context,
                NeedDraft.fromCompatibleParts(
                  AppLocalizations.of(context),
                  vehicle: vehicle,
                  categoryId: categoryId,
                ),
              ),
            ),
            TextButton(
              onPressed: () => context.go('/parts'),
              child: Text(
                AppLocalizations.of(context).garageBrowseAllPartsAction,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
