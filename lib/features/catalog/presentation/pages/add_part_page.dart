import '../catalog_reference_labels.dart';

import 'package:flutter/material.dart';

import '../../../../l10n/app_localizations.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/catalog_repository.dart';
import '../../data/models/part.dart';
import '../../data/models/part_category.dart';
import '../../data/models/manufacturer.dart';
import '../providers/catalog_providers.dart';
import '../widgets/fitments_section.dart';
import '../../../vehicles/presentation/providers/vehicle_refs_provider.dart';
import '../../../../shared/presentation/pages/media_upload_page.dart';
import '../../../../shared/data/media_repository.dart';
import '../../../../core/api/api_exception.dart';

// ── Constantes métier ─────────────────────────────────────────────────

List<({String value, String label})> _conditions(AppLocalizations l10n) => [
  (value: 'new', label: l10n.catalogAdminConditionNew),
  (value: 'refurbished', label: l10n.catalogAdminConditionRefurbished),
  (value: 'used', label: l10n.catalogAdminConditionUsed),
];

// ════════════════════════════════════════════════════════════════════

class AddPartPage extends ConsumerStatefulWidget {
  final Part? existing; // null → création, non-null → édition
  const AddPartPage({super.key, this.existing});

  @override
  ConsumerState<AddPartPage> createState() => _AddPartPageState();
}

class _AddPartPageState extends ConsumerState<AddPartPage> {
  AppLocalizations get l10n => AppLocalizations.of(context);
  final _formKey = GlobalKey<FormState>();

  // Identification
  final _nameCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  String _condition = 'new';

  // Classification
  PartCategory? _category;
  Manufacturer? _manufacturer;

  /// Le code moteur est surtout utile pour un filtre à huile : deux références
  /// peuvent aller sur le même modèle selon le moteur. On le recommande alors,
  /// sans le rendre obligatoire.
  bool get _estFiltreAHuile {
    final nom = _category?.name.toLowerCase() ?? '';
    return nom.contains('filtre') && nom.contains('huile');
  }

  bool _dropdownsInitialized =
      false; // pré-remplissage dropdowns (mode édition)

  // Prix (sans TVA)
  final _priceCtrl = TextEditingController();
  final _costCtrl = TextEditingController();

  // Stock
  final _stockCtrl = TextEditingController(text: '0');
  final _alertCtrl = TextEditingController(text: '5');
  final _locationCtrl =
      TextEditingController(); // emplacement physique (étagère, tiroir)
  int? _selectedLocationId; // agence / showroom (FK)

  // Compatibilités véhicules.
  //
  // `null` signifie « pas encore connues », et c'est la distinction qui tient
  // tout l'écran. En modification, la pièce arrive de la liste, qui ne charge
  // pas cette relation : la liste était donc vide alors que la pièce en
  // portait cinq. Ajouter une ligne et enregistrer envoyait une liste d'un
  // seul élément, et le `PUT` remplaçant la liste entière, les quatre autres
  // disparaissaient sans un mot.
  List<FitmentEntry>? _fitments;

  /// Pourquoi les compatibilités n'ont pas pu être relues, le cas échéant.
  Object? _erreurFitments;

  bool _saving = false;
  bool _isActive = true;

  Part? get _existing => (widget as AddPartPage).existing;

  @override
  void initState() {
    super.initState();
    final e = _existing;
    if (e == null) {
      _fitments = [];
      return;
    }

    _nameCtrl.text = e.name;
    _skuCtrl.text = e.sku ?? '';
    _descriptionCtrl.text = e.description ?? '';
    _condition = e.condition;
    _isActive = e.isActive;
    if (_isActive || e.pricing.sellingPrice != 0) {
      _priceCtrl.text = e.pricing.sellingPrice.toStringAsFixed(0);
    }
    if (e.stock.quantity > 0) _stockCtrl.text = e.stock.quantity.toString();
    if (e.stock.alertThreshold > 0)
      _alertCtrl.text = e.stock.alertThreshold.toString();
    if (e.stock.location != null) _locationCtrl.text = e.stock.location!;

    _chargerCompatibilites(e);
  }

  /// Relit les compatibilités de la pièce avant de laisser y toucher.
  ///
  /// La fiche complète les porte, la liste non. Tant qu'elles ne sont pas
  /// connues, la section reste inaccessible : proposer un formulaire vide
  /// revenait à proposer d'effacer.
  Future<void> _chargerCompatibilites(Part e) async {
    if (e.fitments != null) {
      setState(() => _fitments = _versEntrees(e.fitments!));
      return;
    }

    try {
      final complete = await ref
          .read(catalogRepositoryProvider)
          .getPart(e.id, forStaff: true);
      if (!mounted) return;
      setState(() => _fitments = _versEntrees(complete.fitments ?? const []));
    } catch (erreur) {
      if (!mounted) return;
      setState(() => _erreurFitments = erreur);
    }
  }

  List<FitmentEntry> _versEntrees(List<Map<String, dynamic>> brutes) {
    final refs = ref.read(catalogRefsProvider).valueOrNull;
    return brutes.map((j) => FitmentEntry.depuisJson(j, refs: refs)).toList();
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _skuCtrl,
      _descriptionCtrl,
      _priceCtrl,
      _costCtrl,
      _stockCtrl,
      _alertCtrl,
      _locationCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_category == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l10n.catalogAdminSelectCategory)));
      return;
    }

    // Les compatibilités ne partent que si elles sont connues.
    //
    // Envoyer une liste qu'on n'a pas relue l'effacerait, le `PUT` remplaçant
    // la liste entière. Mais refuser tout l'enregistrement ferait de l'écran
    // un cul-de-sac dès que le réseau flanche : plus moyen de corriger un
    // prix. L'API ne touche aux compatibilités que si la clé est présente —
    // l'omettre les laisse donc intactes et libère le reste de la fiche.
    final compatibilites = _fitments;

    setState(() => _saving = true);

    final description = _descriptionCtrl.text.trim();
    final prix = _priceCtrl.text.replaceAll(' ', '');
    final payload = <String, dynamic>{
      'name': _nameCtrl.text.trim(),
      if (_skuCtrl.text.isNotEmpty) 'sku': _skuCtrl.text.trim(),
      // Toujours envoyée, y compris nulle : l'omettre conserverait une
      // ancienne valeur, et vider le champ doit pouvoir l'effacer.
      'description': description.isEmpty ? null : description,
      'condition': _condition,
      'part_category_id': _category!.id,
      if (_manufacturer != null) 'manufacturer_id': _manufacturer!.id,
      'selling_price': prix.isEmpty && !_isActive ? 0 : double.parse(prix),
      if (_costCtrl.text.isNotEmpty)
        'cost_price': double.parse(_costCtrl.text.replaceAll(' ', '')),
      if (_stockCtrl.text.isNotEmpty)
        'stock_quantity': int.parse(_stockCtrl.text),
      if (_alertCtrl.text.isNotEmpty)
        'stock_alert_threshold': int.parse(_alertCtrl.text),
      if (_locationCtrl.text.isNotEmpty)
        'storage_location': _locationCtrl.text.trim(),
      if (_selectedLocationId != null) 'location_id': _selectedLocationId,
      'is_active': _isActive,
      // Envoyée même vide quand elle est connue : c'est la liste complète et
      // voulue. L'omettre dans ce cas empêcherait de retirer la dernière
      // compatibilité d'une pièce.
      if (compatibilites != null)
        'fitments': compatibilites.map((f) => f.toJson()).toList(),
    };

    try {
      final repo = ref.read(catalogRepositoryProvider);
      final existing = _existing;
      final Part part;
      if (existing != null) {
        part = await repo.updatePart(existing.id, payload);
      } else {
        part = await repo.createPart(payload);
      }
      if (mounted) {
        ref.invalidate(partListProvider);
        ref.invalidate(partDetailProvider(part.id));
        // La première pièce d'une catégorie doit y faire apparaître une
        // pastille tout de suite. L'écran des pièces vit derrière ce
        // formulaire : sans cette invalidation, il garderait l'occupation
        // telle qu'elle était avant l'enregistrement.
        ref.invalidate(categoriesAvecPiecesProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              existing != null
                  ? l10n.catalogAdminPartUpdated
                  : l10n.catalogAdminPartCreated,
            ),
            backgroundColor: Colors.green,
          ),
        );
        if (existing != null) {
          context.pop();
        } else {
          context.pushReplacement(
            '/media-upload',
            extra: MediaUploadConfig(
              type: MediaOwnerType.part,
              id: part.id,
              title: part.name,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(messageFor(e, l10n: l10n)),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final categoriesAsync = ref.watch(partCategoriesProvider);
    final manufacturersAsync = ref.watch(manufacturersProvider);
    final refsAsync = ref.watch(catalogRefsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _existing != null
              ? l10n.catalogAdminEditPart
              : l10n.catalogAdminNewPart,
        ),
        centerTitle: false,
        actions: [
          // En modification seulement : a la creation, la piece n'a pas encore
          // d'identifiant auquel rattacher une photo — l'ecran s'ouvre juste
          // apres l'enregistrement.
          if (_existing != null)
            IconButton(
              icon: const Icon(Icons.add_a_photo_outlined),
              tooltip: l10n.catalogPhotosTooltip,
              onPressed: () => context.push(
                '/media-upload',
                extra: MediaUploadConfig(
                  type: MediaOwnerType.part,
                  id: _existing!.id,
                  title: _existing!.name,
                ),
              ),
            ),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : Text(l10n.catalogFeaturesSave),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SwitchListTile(
              key: const ValueKey('part-draft-switch'),
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.catalogBadgeInactive),
              secondary: const Icon(Icons.visibility_off_outlined),
              value: !_isActive,
              onChanged: _saving
                  ? null
                  : (inactive) => setState(() => _isActive = !inactive),
            ),
            // ── Identification ──────────────────────────────────────
            _SectionTitle(l10n.catalogAdminIdentification),
            _Field(
              ctrl: _nameCtrl,
              label: l10n.catalogAdminNameLabel,
              icon: Icons.label_outline,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? l10n.catalogAdminRequired
                  : null,
            ),
            _Field(
              ctrl: _skuCtrl,
              label: l10n.catalogAdminSkuLabel,
              icon: Icons.qr_code,
              hint: l10n.catalogAdminPartSkuHint,
            ),
            _Field(
              ctrl: _descriptionCtrl,
              label: l10n.catalogSectionDescription,
              icon: Icons.notes_outlined,
              keyboard: TextInputType.multiline,
              maxLines: 4,
            ),

            // L'origine (OEM, OES…) n'est plus saisie : seul l'état compte.
            // En édition, l'origine déjà enregistrée n'est pas renvoyée et le
            // serveur la conserve.
            const SizedBox(height: 14),
            Text(
              l10n.catalogAdminConditionLabel,
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: _conditions(l10n)
                  .map(
                    (c) => ChoiceChip(
                      label: Text(c.label),
                      selected: _condition == c.value,
                      onSelected: (_) => setState(() => _condition = c.value),
                    ),
                  )
                  .toList(),
            ),

            const SizedBox(height: 24),

            // ── Classification ──────────────────────────────────────
            _SectionTitle(l10n.catalogAdminClassification),
            categoriesAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text(
                messageFor(e, l10n: l10n),
                style: const TextStyle(color: Colors.red),
              ),
              data: (cats) {
                // Pré-sélection en mode édition (une seule fois)
                if (!_dropdownsInitialized && _existing?.categoryId != null) {
                  final match = cats
                      .where((c) => c.id == _existing!.categoryId)
                      .cast<PartCategory?>()
                      .firstOrNull;
                  if (match != null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() => _category = match);
                    });
                  }
                }
                return _Dropdown<PartCategory>(
                  label: l10n.catalogAdminCategoryLabel,
                  icon: Icons.category_outlined,
                  value: _category,
                  items: cats,
                  onChanged: (v) => setState(() => _category = v),
                  itemLabel: (c) => catalogPartCategoryLabel(c.name, l10n),
                );
              },
            ),
            const SizedBox(height: 10),
            manufacturersAsync.when(
              loading: () => const SizedBox(),
              error: (_, __) => const SizedBox(),
              data: (mfgs) {
                // Pré-sélection en mode édition (une seule fois)
                if (!_dropdownsInitialized &&
                    _existing?.manufacturerId != null) {
                  final match = mfgs
                      .where((m) => m.id == _existing!.manufacturerId)
                      .cast<Manufacturer?>()
                      .firstOrNull;
                  if (match != null) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted)
                        setState(() {
                          _manufacturer = match;
                          _dropdownsInitialized = true;
                        });
                    });
                  } else {
                    _dropdownsInitialized = true;
                  }
                }
                return _Dropdown<Manufacturer>(
                  label: l10n.catalogAdminManufacturerLabel,
                  icon: Icons.factory_outlined,
                  value: _manufacturer,
                  items: mfgs,
                  onChanged: (v) => setState(() => _manufacturer = v),
                  itemLabel: (m) => m.name,
                  nullable: true,
                );
              },
            ),

            const SizedBox(height: 24),

            // ── Tarification ────────────────────────────────────────
            _SectionTitle(l10n.catalogAdminPricing),
            Row(
              children: [
                Expanded(
                  child: _Field(
                    ctrl: _priceCtrl,
                    label: l10n.catalogAdminSalePrice,
                    icon: Icons.sell_outlined,
                    keyboard: TextInputType.number,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) {
                        return _isActive ? l10n.catalogAdminRequired : null;
                      }
                      if (double.tryParse(v.replaceAll(' ', '')) == null)
                        return l10n.catalogAdminInvalidNumber;
                      return null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Field(
                    ctrl: _costCtrl,
                    label: l10n.catalogAdminPurchasePrice,
                    icon: Icons.shopping_bag_outlined,
                    keyboard: TextInputType.number,
                    hint: l10n.catalogAdminOptional,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 24),

            // ── Stock ───────────────────────────────────────────────
            _SectionTitle(l10n.catalogAdminStock),
            Row(
              children: [
                Expanded(
                  child: _Field(
                    ctrl: _stockCtrl,
                    label: l10n.catalogAdminInitialQuantity,
                    icon: Icons.inventory_2_outlined,
                    keyboard: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Field(
                    ctrl: _alertCtrl,
                    label: l10n.catalogAdminAlertThreshold,
                    icon: Icons.warning_amber_outlined,
                    keyboard: TextInputType.number,
                  ),
                ),
              ],
            ),
            _Field(
              ctrl: _locationCtrl,
              label: l10n.catalogAdminPhysicalLocation,
              icon: Icons.place_outlined,
              hint: l10n.catalogAdminLocationHint,
            ),
            // Agence / showroom (location structurée)
            refsAsync.when(
              loading: () => const SizedBox(),
              error: (_, __) => const SizedBox(),
              data: (refs) => refs.locations.isEmpty
                  ? const SizedBox()
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: DropdownButtonFormField<int?>(
                        value: _selectedLocationId,
                        decoration: InputDecoration(
                          labelText: l10n.catalogAdminBranch,
                          prefixIcon: Icon(Icons.store_outlined),
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        isExpanded: true,
                        items: [
                          DropdownMenuItem(
                            value: null,
                            child: Text(l10n.catalogAdminAllBranches),
                          ),
                          ...refs.locations.map(
                            (l) => DropdownMenuItem(
                              value: l.id,
                              child: Text(
                                l.displayLabel,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) =>
                            setState(() => _selectedLocationId = v),
                      ),
                    ),
            ),

            const SizedBox(height: 24),

            // ── Compatibilités véhicules ────────────────────────────
            _SectionTitle(l10n.catalogAdminFitments),
            Text(
              l10n.catalogAdminFitmentsHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_erreurFitments != null)
              CompatibilitesIllisibles(erreur: _erreurFitments!)
            else if (_fitments == null)
              const LinearProgressIndicator()
            else
              refsAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text(
                  l10n.catalogAdminModelsLoadError(messageFor(e, l10n: l10n)),
                  style: const TextStyle(color: Colors.red),
                ),
                data: (refs) => FitmentsSection(
                  refs: refs,
                  showPosition: true,
                  recommanderCodeMoteur: _estFiltreAHuile,
                  initiales: _fitments!,
                  onChanged: (list) => setState(() => _fitments = list),
                ),
              ),

            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

// ── Widgets réutilisables ─────────────────────────────────────────────

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          text,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: Theme.of(context).colorScheme.primary,
            fontWeight: FontWeight.bold,
          ),
        ),
        const Divider(height: 8),
      ],
    ),
  );
}

class _Field extends StatelessWidget {
  final TextEditingController ctrl;
  final String label;
  final IconData icon;
  final String? hint;
  final TextInputType keyboard;
  final int maxLines;
  final String? Function(String?)? validator;

  const _Field({
    required this.ctrl,
    required this.label,
    required this.icon,
    this.hint,
    this.keyboard = TextInputType.text,
    this.maxLines = 1,
    this.validator,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(
      controller: ctrl,
      keyboardType: keyboard,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon),
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      validator: validator,
    ),
  );
}

class _Dropdown<T> extends StatelessWidget {
  final String label;
  final IconData icon;
  final T? value;
  final List<T> items;
  final void Function(T?) onChanged;
  final String Function(T) itemLabel;
  final bool nullable;

  const _Dropdown({
    required this.label,
    required this.icon,
    required this.value,
    required this.items,
    required this.onChanged,
    required this.itemLabel,
    this.nullable = false,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<T>(
        value: value,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        isExpanded: true,
        items: [
          if (nullable)
            DropdownMenuItem(value: null, child: Text(l10n.catalogAdminNone)),
          ...items.map(
            (item) => DropdownMenuItem(
              value: item,
              child: Text(itemLabel(item), overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}
