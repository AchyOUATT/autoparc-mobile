import '../widgets/engine_details.dart';
import '../../../../core/l10n/reference_labels.dart';
import '../garage_labels.dart';
import '../../../../l10n/app_localizations.dart';

import 'package:flutter/material.dart';

import '../../../../core/api/api_exception.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:go_router/go_router.dart';

import '../../data/engine_data.dart';
import '../../data/models/owned_vehicle.dart';
import '../providers/garage_provider.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../providers/vin_decode_provider.dart';
import '../../data/models/vin_decode_result.dart';
import '../../../vehicles/data/models/catalog_refs.dart';
import '../../../vehicles/presentation/widgets/two_wheeler_configuration.dart';
import '../../../vehicles/data/models/vehicle_classification_selection.dart';
import '../../../vehicles/presentation/providers/vehicle_refs_provider.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Page
// ─────────────────────────────────────────────────────────────────────────────

class AddVehicleToGaragePage extends ConsumerStatefulWidget {
  const AddVehicleToGaragePage({super.key, this.existing});

  final OwnedVehicle? existing;

  @override
  ConsumerState<AddVehicleToGaragePage> createState() =>
      _AddVehicleToGaragePageState();
}

class _AddVehicleToGaragePageState
    extends ConsumerState<AddVehicleToGaragePage> {
  final _formKey = GlobalKey<FormState>();
  late final EngineDetailsController _engineDetails;
  bool _refsBound = false;
  bool _submitting = false;

  // Champs de formulaire
  final _classification = VehicleClassificationSelection();
  BrandRef? get _brand => _classification.brand;
  ModelRef? get _model => _classification.model;
  TrimRef? get _trim => _classification.trim;
  set _trim(TrimRef? value) => _classification.trim = value;
  EngineTypeRef? get _engineType => _classification.engineType;
  set _engineType(EngineTypeRef? value) => _classification.engineType = value;
  ColorRef? _color;

  /// Manufacturer engine code only; a VIN descriptor is not this code.
  String? get _engineCode => _classification.engineCode;
  set _engineCode(String? value) {
    _classification.engineCode = value;
    _engineDetails.code.text = value ?? '';
  }

  /// Le modèle est tapé à la main, faute de le trouver dans la liste.
  ///
  /// Le référentiel est bâti sur les flux d'occasion européens ; le parc vient
  /// aussi des États-Unis, du Golfe et du Japon. Il manquera toujours des
  /// modèles — un CX-9, jamais vendu en Europe, rendait l'enregistrement
  /// impossible : le champ était obligatoire, et aucune autre voie n'existait.
  bool _modeleHorsListe = false;
  String _vehicleType = 'passenger';
  final _twoWheelerConfiguration = TwoWheelerConfigurationController();

  final _yearCtrl = TextEditingController();
  final _modelLibreCtrl = TextEditingController();
  final _nicknameCtrl = TextEditingController();
  final _plateCtrl = TextEditingController();
  final _mileageCtrl = TextEditingController();
  final _vinCtrl = TextEditingController();

  // Suivi des champs pré-remplis par le décodage VIN (pour le style visuel)
  final _prefilledFields = <String>{};

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _engineDetails = EngineDetailsController(vehicle: existing);
    if (existing == null) return;
    _vehicleType = existing.vehicleType ?? 'passenger';
    _twoWheelerConfiguration.load(existing.twoWheelerConfiguration);
    _yearCtrl.text = '${existing.year}';
    _nicknameCtrl.text = existing.nickname ?? '';
    _plateCtrl.text = existing.plateNumber ?? '';
    _mileageCtrl.text = existing.mileageKm?.toString() ?? '';
    _vinCtrl.text = existing.vin ?? '';
    _modelLibreCtrl.text = existing.modelLibre ?? '';
    _modeleHorsListe =
        existing.vehicleModelId == null &&
        (existing.modelLibre?.isNotEmpty ?? false);
  }

  void _bindExisting(CatalogRefs refs) {
    final existing = widget.existing;
    if (existing == null || _refsBound) return;
    _refsBound = true;
    final bound = VehicleClassificationSelection.fromIds(
      refs,
      brandId: existing.brandId,
      modelId: existing.vehicleModelId,
      trimId: existing.trimId,
      engineTypeId: existing.engineTypeId,
      drivetrainId: existing.drivetrainId,
      engineCode: existing.engineCode,
    );
    _classification.brand = bound.brand;
    _classification.model = bound.model;
    _classification.trim = bound.trim;
    _classification.engineType = bound.engineType;
    _classification.drivetrain = bound.drivetrain;
    _classification.engineCode = bound.engineCode;
    _engineDetails.code.text = existing.engineCode ?? _engineDetails.code.text;
    if (existing.colorId != null) {
      _color = refs.colors.where((c) => c.id == existing.colorId).firstOrNull;
    }
    // An older vehicle may have no stored type. Infer it from the known model
    // so the filtered menu still contains that model and a save cannot
    // reclassify a van or truck as a passenger car.
    if ((existing.vehicleType == null || existing.vehicleType!.isEmpty) &&
        bound.model?.resolvedVehicleType != null) {
      _vehicleType = bound.model!.resolvedVehicleType!;
    }
  }

  @override
  void dispose() {
    _engineDetails.dispose();
    _twoWheelerConfiguration.dispose();
    for (final c in [
      _yearCtrl,
      _modelLibreCtrl,
      _nicknameCtrl,
      _plateCtrl,
      _mileageCtrl,
      _vinCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // ── Décodage VIN ──────────────────────────────────────────────────

  void _onVinChanged(String value, CatalogRefs refs) {
    if (value.trim().length == 17) {
      ref.read(vinDecodeProvider.notifier).decode(value);
    } else if (value.trim().isEmpty) {
      ref.read(vinDecodeProvider.notifier).reset();
    }
  }

  /// Applique les résultats du décodage aux champs du formulaire.
  void _applyVinResult(VinDecodeResult result, CatalogRefs refs) {
    _prefilledFields.clear();
    _classification.selectModel(null);
    _engineDetails.code.text = _engineCode ?? '';
    _classification.clearModelDetails();
    _engineDetails.code.text = _engineCode ?? '';
    _modelLibreCtrl.clear();
    _modeleHorsListe = false;

    // Année
    if (result.bestYear != null) {
      _yearCtrl.text = result.bestYear.toString();
      _prefilledFields.add('year');
    }

    // Marque → lookup dans CatalogRefs par id
    if (result.brand != null) {
      final brand = refs.brands
          .where((b) => b.id == result.brand!.id && b.isActive)
          .firstOrNull;
      if (brand != null) {
        _classification.selectBrand(brand);
        _engineDetails.code.text = _engineCode ?? '';
        _prefilledFields.add('brand');
      }
    }

    // Modèle → lookup dans CatalogRefs par id (après avoir fixé la marque)
    if (result.vehicleModel != null && _brand != null) {
      final model = refs
          .modelsForBrand(_brand!.id, vehicleType: _vehicleType)
          .where((m) => m.id == result.vehicleModel!.id)
          .firstOrNull;
      if (model != null) {
        _classification.selectModel(model);
        _engineDetails.code.text = _engineCode ?? '';
        _prefilledFields.add('model');
      }
    }

    // Motorisation
    if (result.engineType != null) {
      final eng = refs.engineTypes
          .where((e) => e.id == result.engineType!.id)
          .firstOrNull;
      if (eng != null) {
        _engineType = eng;
        _prefilledFields.add('engine');
      }
    }

    // Only the manufacturer code belongs in engine_code. The VIN's eighth
    // character describes a different identifier and must not be copied here.
    final nhtsaCode = result.nhtsa?.engineCodeNhtsa;
    _engineCode = nhtsaCode?.isNotEmpty == true ? nhtsaCode : null;

    setState(() {});
  }

  /// Vrai si la génération choisie n'était pas produite l'année saisie.
  ///
  /// Muet tant que les deux champs ne sont pas remplis, et muet aussi quand la
  /// base ignore les années de production du modèle : on n'accuse pas sur la
  /// foi d'une donnée absente.
  bool get _generationIncoherente {
    final modele = _model;
    final annee = int.tryParse(_yearCtrl.text);

    if (modele == null || annee == null) return false;

    return !modele.couvreAnnee(annee);
  }

  /// Vrai si le serveur pourra calculer la compatibilité de ce véhicule.
  ///
  /// Un modèle hors référentiel l'empêche à lui seul : les compatibilités sont
  /// déclarées par modèle. Annoncer le contraire parce que la motorisation est
  /// connue promettrait un filtre qui ne rendra jamais rien.
  bool get _motorisationConnue =>
      _model != null &&
      motorisationResolue(
        engineType: _engineType,
        trim: _trim,
        engineCode: _engineCode,
      );

  // ── Soumission du formulaire ───────────────────────────────────────

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_brand == null) {
      _snack(AppLocalizations.of(context).garageBrandRequiredMessage);
      return;
    }

    // Le modèle vient de la liste ou de la saisie libre, et plus rien n'exige
    // le premier : c'était l'impasse du formulaire — qui ne trouvait pas son
    // modèle ne pouvait ni enregistrer, ni signaler le manque.
    final modeleLibre = _modelLibreCtrl.text.trim();

    if (_model == null && modeleLibre.isEmpty) {
      _snack(AppLocalizations.of(context).garageModelRequiredMessage);
      return;
    }

    // Le compte n'est demandé qu'ici, une fois la saisie faite. Le réclamer
    // d'entrée fait renoncer avant d'avoir rien montré ; le réclamer après
    // coup, sans rien conserver, fait perdre dix champs. La connexion s'ouvre
    // par-dessus ce formulaire, qui reste vivant en dessous : au retour, la
    // saisie est intacte et l'enregistrement reprend tout seul.
    if (!ref.read(authProvider).isClient) {
      final connecte = await _demanderConnexion();
      if (!connecte) return;
    }

    setState(() => _submitting = true);

    final twoWheelerConfiguration = _twoWheelerConfiguration.toValue();
    final payload = <String, dynamic>{
      ..._classification.toPayload(
        editing: widget.existing != null,
        allowFreeModel: true,
        modelLibre: modeleLibre,
      ),
      ..._engineDetails.toPayload(),
      'vehicle_type': _vehicleType,
      if (_vehicleType == 'two_wheeler')
        'two_wheeler_configuration': twoWheelerConfiguration.isEmpty
            ? null
            : twoWheelerConfiguration.toJson(),
      'manufacturing_year': int.parse(_yearCtrl.text),
      if (_color != null) 'color_id': _color!.id,
    };
    _writeOptionalText(payload, 'nickname', _nicknameCtrl.text);
    _writeOptionalText(
      payload,
      'plate_number',
      _plateCtrl.text,
      transform: (value) => value.toUpperCase(),
    );
    _writeOptionalText(
      payload,
      'vin',
      _vinCtrl.text,
      transform: (value) => value.toUpperCase(),
    );
    final mileage = _mileageCtrl.text.trim();
    if (mileage.isNotEmpty) {
      payload['mileage_km'] = int.parse(mileage);
    } else if (widget.existing != null) {
      payload['mileage_km'] = null;
    }

    final notifier = ref.read(garageProvider.notifier);
    final error = widget.existing == null
        ? await notifier.addVehicle(payload)
        : await notifier.updateVehicle(widget.existing!.id, payload);

    if (!mounted) return;
    setState(() => _submitting = false);

    if (error != null) {
      _snack(error, isError: true);
    } else {
      Navigator.of(context).pop();
    }
  }

  /// En édition, un champ explicitement vidé part comme `null` pour que
  /// l'API efface l'ancienne valeur. En création, un champ vide reste omis.
  void _writeOptionalText(
    Map<String, dynamic> payload,
    String key,
    String raw, {
    String Function(String value)? transform,
  }) {
    final value = raw.trim();
    if (value.isNotEmpty) {
      payload[key] = transform == null ? value : transform(value);
      return;
    }
    if (widget.existing != null) {
      payload[key] = null;
    }
  }

  /// Explique pourquoi un compte est nécessaire, puis ouvre la connexion.
  ///
  /// L'explication n'est pas de la politesse : arriver sur un écran de
  /// connexion sans savoir pourquoi donne l'impression d'un péage. Dire que
  /// les rappels ont besoin d'un destinataire, c'est rappeler ce qu'on vient
  /// justement de gagner en remplissant le formulaire.
  Future<bool> _demanderConnexion() async {
    final veutSeConnecter = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(AppLocalizations.of(context).garageSignInReminderTitle),
        content: Text(AppLocalizations.of(context).garageSignInReminderBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(AppLocalizations.of(context).garageSignInLater),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(AppLocalizations.of(context).garageSignInAction),
          ),
        ],
      ),
    );

    if (veutSeConnecter != true || !mounted) return false;

    // `push` : l'écran de connexion se pose au-dessus, ce formulaire reste
    // monté en dessous avec ses valeurs.
    await context.push('/login');

    if (!mounted) return false;

    final connecte = ref.read(authProvider).isClient;

    if (!connecte) {
      _snack(AppLocalizations.of(context).garageSignInCancelled);
    }

    return connecte;
  }

  void _snack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError
            ? Theme.of(context).colorScheme.error
            : Colors.green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final refsAsync = ref.watch(catalogRefsProvider);
    final vinState = ref.watch(vinDecodeProvider);

    // Quand un nouveau résultat arrive, on l'applique une fois
    ref.listen<VinDecodeState>(vinDecodeProvider, (prev, next) {
      final result = next.result.valueOrNull;
      if (result != null && result.valid) {
        final refs = refsAsync.valueOrNull;
        if (refs != null) _applyVinResult(result, refs);
      }
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.existing == null
              ? AppLocalizations.of(context).garageAddVehicleTitle
              : AppLocalizations.of(context).garageEditVehicleTitle,
        ),
        centerTitle: false,
      ),
      body: refsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48),
              const SizedBox(height: 12),
              Text(
                AppLocalizations.of(context).garageReferencesLoadError(
                  (messageFor(
                    e,
                    l10n: AppLocalizations.of(context),
                  )).toString(),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => ref.invalidate(catalogRefsProvider),
                child: Text(AppLocalizations.of(context).commonRetry),
              ),
            ],
          ),
        ),
        data: (refs) => _buildForm(refs, vinState),
      ),
    );
  }

  /// The current model stays in the menu even if it would be hidden by the
  /// selected type, so an older vehicle can still be saved without being
  /// reclassified or dropped from the dropdown.
  List<ModelRef> _modelsForForm(CatalogRefs refs) {
    if (_brand == null) return const [];
    final models = refs.modelsForBrand(_brand!.id, vehicleType: _vehicleType);
    final current = _model;
    if (current == null || models.any((model) => model.id == current.id)) {
      return models;
    }
    return [current, ...models];
  }

  Widget _buildForm(CatalogRefs refs, VinDecodeState vinState) {
    _bindExisting(refs);
    final models = _modelsForForm(refs);
    final trims = _model != null ? refs.trimsForModel(_model!.id) : <TrimRef>[];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
            children: [
              // ═══════════════════════════════════════════════════════
              // 1. Bloc VIN — scan automatique
              // ═══════════════════════════════════════════════════════
              _VinScanBlock(
                controller: _vinCtrl,
                vinState: vinState,
                isTwoWheeler: _vehicleType == 'two_wheeler',
                onChanged: (v) => _onVinChanged(v, refs),
                onDecodePressed: () =>
                    ref.read(vinDecodeProvider.notifier).decode(_vinCtrl.text),
              ),

              // Bandeau de confiance (visible seulement après décodage)
              if (vinState.hasResult) ...[
                const SizedBox(height: 12),
                _ConfidenceBanner(result: vinState.result.valueOrNull!),
              ],

              const SizedBox(height: 24),

              // ═══════════════════════════════════════════════════════
              // 2. Identification obligatoire
              // ═══════════════════════════════════════════════════════
              _SectionTitle(AppLocalizations.of(context).garageIdentitySection),
              const SizedBox(height: 16),

              Text(
                AppLocalizations.of(context).catalogFieldCategory,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in [
                    (
                      'passenger',
                      AppLocalizations.of(context).vehiclesTypePassenger,
                    ),
                    (
                      'utility',
                      AppLocalizations.of(context).vehiclesTypeUtility,
                    ),
                    ('heavy', AppLocalizations.of(context).vehiclesTypeHeavy),
                    (
                      'two_wheeler',
                      AppLocalizations.of(context).vehiclesTypeTwoWheeler,
                    ),
                  ])
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: _vehicleType == option.$1,
                      onSelected: (_) => setState(() {
                        if (_vehicleType == option.$1) return;
                        _vehicleType = option.$1;
                        final modelType = _model?.resolvedVehicleType;
                        if (modelType != null && modelType != _vehicleType) {
                          _classification.selectModel(null);
                        }
                        if (_vehicleType != 'two_wheeler') {
                          _twoWheelerConfiguration.clear();
                        }
                      }),
                    ),
                ],
              ),
              if (_vehicleType == 'two_wheeler') ...[
                const SizedBox(height: 16),
                TwoWheelerConfigurationFields(
                  controller: _twoWheelerConfiguration,
                ),
              ],
              const SizedBox(height: 16),

              // Marque
              _PrefilledDropdown<BrandRef>(
                prefilled: _prefilledFields.contains('brand'),
                child: DropdownButtonFormField<BrandRef>(
                  value: _brand,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(
                      context,
                    ).garageBrandRequiredLabel,
                  ),
                  isExpanded: true,
                  hint: Text(
                    AppLocalizations.of(context).garageSelectPlaceholder,
                  ),
                  items: refs.brands
                      .where((b) => b.isActive)
                      .map(
                        (b) => DropdownMenuItem(value: b, child: Text(b.name)),
                      )
                      .toList(),
                  onChanged: (b) => setState(() {
                    if (_brand?.id == b?.id) return;
                    _classification.selectBrand(b);
                    _engineDetails.code.text = _engineCode ?? '';
                    _modelLibreCtrl.clear();
                    _prefilledFields.remove('engine');
                    _prefilledFields.remove('brand');
                    _prefilledFields.remove('model');
                  }),
                  validator: (v) => v == null
                      ? AppLocalizations.of(context).garageBrandRequired
                      : null,
                ),
              ),
              const SizedBox(height: 12),

              // Modèle
              if (!_modeleHorsListe)
                _PrefilledDropdown<ModelRef>(
                  prefilled: _prefilledFields.contains('model'),
                  child: DropdownButtonFormField<ModelRef>(
                    value: _model,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.of(
                        context,
                      ).garageModelRequiredLabel,
                    ),
                    isExpanded: true,
                    hint: Text(
                      _brand == null
                          ? AppLocalizations.of(context).garageSelectBrandFirst
                          : AppLocalizations.of(
                              context,
                            ).garageSelectPlaceholder,
                    ),
                    items: models
                        .map(
                          (m) => DropdownMenuItem(
                            value: m,
                            child: Text(
                              garageModelDisplayName(
                                AppLocalizations.of(context),
                                m,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _brand == null
                        ? null
                        : (m) => setState(() {
                            _classification.selectModel(m);
                            _engineDetails.code.text = _engineCode ?? '';
                            _prefilledFields.remove('engine');
                            _prefilledFields.remove('model');
                          }),
                    validator: (v) => v == null
                        ? AppLocalizations.of(context).garageModelRequired
                        : null,
                  ),
                )
              else
                TextFormField(
                  controller: _modelLibreCtrl,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(
                      context,
                    ).garageModelRequiredLabel,
                    hintText: AppLocalizations.of(context).garageModelExample,
                    prefixIcon: Icon(Icons.edit_outlined),
                  ),
                  textCapitalization: TextCapitalization.words,
                  maxLength: 80,
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? AppLocalizations.of(context).garageEnterModel
                      : null,
                ),

              // La sortie de secours.
              //
              // Elle est discrète à dessein : la liste reste la bonne voie,
              // parce qu'elle seule rattache le véhicule aux compatibilités.
              // Mais elle existe toujours — l'absence d'un modèle ne doit plus
              // jamais empêcher un enregistrement.
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: Icon(
                    _modeleHorsListe ? Icons.list_alt : Icons.edit_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _modeleHorsListe
                        ? AppLocalizations.of(context).garageBackToModels
                        : AppLocalizations.of(context).garageModelNotListed,
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => setState(() {
                    _modeleHorsListe = !_modeleHorsListe;

                    // Un seul des deux champs vaut à la fois : garder l'autre
                    // enverrait au serveur un modèle que la personne vient
                    // justement d'abandonner.
                    if (_modeleHorsListe) {
                      _classification.selectModel(null);
                      _engineDetails.code.text = _engineCode ?? '';
                      _classification.clearModelDetails();
                      _engineDetails.code.text = _engineCode ?? '';
                      _prefilledFields.remove('engine');
                      _prefilledFields.remove('model');
                    } else {
                      _modelLibreCtrl.clear();
                    }
                  }),
                ),
              ),

              // Ce qu'un modèle hors liste coûte, dit avant l'enregistrement
              // et non après : la recherche de pièces s'appuie sur le modèle du
              // référentiel, et restera muette. Tout le reste du garage —
              // kilométrage, échéances, contrôles, rappels d'entretien —
              // fonctionne normalement.
              if (_modeleHorsListe) ...[
                const SizedBox(height: 4),
                const _ModeleLibreHint(),
              ],

              const SizedBox(height: 12),

              // Année
              _PrefilledField(
                prefilled: _prefilledFields.contains('year'),
                child: TextFormField(
                  controller: _yearCtrl,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(
                      context,
                    ).garageManufacturingYearLabel,
                    prefixIcon: Icon(Icons.calendar_today),
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  // setState : l'avertissement de generation depend de cette valeur.
                  onChanged: (_) =>
                      setState(() => _prefilledFields.remove('year')),
                  validator: (v) {
                    if (v == null || v.isEmpty)
                      return AppLocalizations.of(context).garageYearRequired;
                    final y = int.tryParse(v);
                    if (y == null || y < 1950 || y > DateTime.now().year + 1) {
                      return AppLocalizations.of(context).garageInvalidYear;
                    }
                    return null;
                  },
                ),
              ),

              // Avertissement si plusieurs années candidates
              if (vinState.hasResult &&
                  (vinState.result.valueOrNull?.yearCandidates.length ?? 0) > 1)
                _YearCandidatesHint(
                  candidates: vinState.result.valueOrNull!.yearCandidates,
                  onSelect: (y) {
                    setState(() {
                      _yearCtrl.text = y.toString();
                      _prefilledFields.add('year');
                    });
                  },
                ),

              // Génération incompatible avec l'année saisie.
              //
              // Le contrôle ne peut se faire qu'ici, les deux champs remplis :
              // le modèle se choisit avant l'année, et l'année peut changer
              // après coup. Il se contente d'avertir — la base ne couvre pas
              // toutes les générations, et bloquer sur une donnée incomplète
              // empêcherait d'enregistrer une voiture parfaitement réelle.
              if (_generationIncoherente)
                _GenerationHint(
                  modele: _model!,
                  annee: int.parse(_yearCtrl.text),
                  alternatives: refs.generationsPour(
                    _model!,
                    int.parse(_yearCtrl.text),
                  ),
                  onSelect: (m) => setState(() {
                    _classification.selectModel(m);
                    _engineDetails.code.text = _engineCode ?? '';
                    _prefilledFields.remove('engine');
                    _prefilledFields.remove('model');
                  }),
                ),

              const SizedBox(height: 24),

              // ═══════════════════════════════════════════════════════
              // 3. Motorisation
              // ═══════════════════════════════════════════════════════
              //
              // Sortie de « Détails (optionnels) », où elle était rangée sous
              // un titre qui invitait à la sauter. Elle reste facultative — on
              // n'a pas le droit de bloquer quelqu'un qui ignore sa
              // motorisation — mais elle n'est pas un détail : c'est elle qui
              // décide de la compatibilité des pièces, cote serveur, via
              // `effective_engine_type_id`.
              _SectionTitle(AppLocalizations.of(context).catalogFieldEngine),
              const SizedBox(height: 4),
              Text(
                AppLocalizations.of(
                  context,
                ).garageEngineCompatibilityExplanation,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),

              // Finition
              if (trims.isNotEmpty) ...[
                DropdownButtonFormField<TrimRef>(
                  value: _trim,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).catalogFieldTrim,
                  ),
                  isExpanded: true,
                  hint: Text(
                    AppLocalizations.of(context).garageSelectPlaceholder,
                  ),
                  items: trims
                      .map(
                        (t) => DropdownMenuItem(value: t, child: Text(t.name)),
                      )
                      .toList(),
                  onChanged: (t) => setState(() => _trim = t),
                ),
                const SizedBox(height: 12),
              ],

              // Motorisation
              _PrefilledDropdown<EngineTypeRef>(
                prefilled: _prefilledFields.contains('engine'),
                child: DropdownButtonFormField<EngineTypeRef>(
                  value: _engineType,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).garageFuelLabel,
                    suffixIcon: _engineType != null
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () => setState(() {
                              _engineType = null;
                              _prefilledFields.remove('engine');
                            }),
                          )
                        : null,
                  ),
                  isExpanded: true,
                  hint: Text(
                    AppLocalizations.of(context).garageSelectPlaceholder,
                  ),
                  items: refs.engineTypes
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(
                            referenceFuelLabel(
                              e.code,
                              e.label,
                              AppLocalizations.of(context),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (e) => setState(() {
                    _engineType = e;
                    _prefilledFields.remove('engine');
                  }),
                ),
              ),

              const SizedBox(height: 12),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                maintainState: true,
                // Ouvert d'emblée quand le véhicule n'a pas de code moteur
                // exploitable : c'est le champ que l'écran des pièces réclame,
                // et il restait dans un volet fermé sous un titre neutre.
                initiallyExpanded: codeMoteurAProposer(widget.existing),
                title: Text(
                  AppLocalizations.of(context).garageEngineDetailsTitle,
                ),
                children: [
                  EngineDetailsFields(
                    controller: _engineDetails,
                    onCodeChanged: (value) =>
                        setState(() => _classification.engineCode = value),
                  ),
                ],
              ),

              // Conséquence, dite ici et non à l'enregistrement : la personne
              // a encore le champ sous les yeux et peut y répondre. Une boîte
              // de dialogue au moment d'enregistrer arriverait après l'effort,
              // pour un reproche qu'on ne peut pas toujours satisfaire.
              const SizedBox(height: 8),
              _CompatibiliteHint(
                resolue: _motorisationConnue,
                modeleHorsReferentiel: _modeleHorsListe,
              ),

              const SizedBox(height: 24),

              // ═══════════════════════════════════════════════════════
              // 4. Détails optionnels
              // ═══════════════════════════════════════════════════════
              _SectionTitle(AppLocalizations.of(context).garageOptionalDetails),
              const SizedBox(height: 16),

              // Couleur
              DropdownButtonFormField<ColorRef>(
                value: _color,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).catalogFieldColour,
                ),
                isExpanded: true,
                hint: Text(
                  AppLocalizations.of(context).garageSelectPlaceholder,
                ),
                items: refs.colors
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text(
                          referenceColourLabel(
                            c.name,
                            AppLocalizations.of(context),
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (c) => setState(() => _color = c),
              ),
              const SizedBox(height: 12),

              // Surnom
              TextFormField(
                controller: _nicknameCtrl,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).garageNicknameLabel,
                  hintText: AppLocalizations.of(context).garageNicknameHint,
                  prefixIcon: Icon(Icons.label_outline),
                ),
                textCapitalization: TextCapitalization.sentences,
                maxLength: 80,
              ),
              const SizedBox(height: 4),

              // Plaque
              TextFormField(
                controller: _plateCtrl,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(
                    context,
                  ).garageRegistrationLabel,
                  hintText: AppLocalizations.of(context).garageRegistrationHint,
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
                textCapitalization: TextCapitalization.characters,
                maxLength: 30,
              ),
              const SizedBox(height: 4),

              // Kilométrage
              TextFormField(
                controller: _mileageCtrl,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).garageCurrentMileage,
                  suffixText: 'km',
                  prefixIcon: Icon(Icons.speed),
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              const SizedBox(height: 32),

              // ═══════════════════════════════════════════════════════
              // 4. Bouton Ajouter
              // ═══════════════════════════════════════════════════════
              FilledButton.icon(
                onPressed: _submitting ? null : _submit,
                icon: _submitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.garage_outlined),
                label: Text(
                  _submitting
                      ? AppLocalizations.of(context).garageSaving
                      : (widget.existing == null
                            ? AppLocalizations.of(context).garageAddVehicleTitle
                            : AppLocalizations.of(
                                context,
                              ).garageEditVehicleTitle),
                ),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Widgets utilitaires
// ─────────────────────────────────────────────────────────────────────────────

/// Titre de section.
/// Dit, sous le champ, ce que son absence coûtera.
///
/// Deux états et non un seul : confirmer que c'est bon vaut autant qu'avertir
/// que ça ne l'est pas — sans le retour vert, on ne sait pas si choisir une
/// finition a suffi, et on croit le champ toujours vide.
class _CompatibiliteHint extends StatelessWidget {
  const _CompatibiliteHint({
    required this.resolue,
    this.modeleHorsReferentiel = false,
  });

  final bool resolue;

  /// Le modèle a été tapé à la main : c'est lui, et non la motorisation, qui
  /// empêche le calcul. Le dire évite de promettre qu'un carburant renseigné
  /// débloquera un filtre qui ne rendra rien.
  final bool modeleHorsReferentiel;

  @override
  Widget build(BuildContext context) {
    final couleur = resolue ? const Color(0xFF2E7D32) : const Color(0xFF8A5A00);

    final message = resolue
        ? AppLocalizations.of(context).garageCompatibilityAvailable
        : modeleHorsReferentiel
        ? AppLocalizations.of(context).garageUnlistedModelCompatibility
        : AppLocalizations.of(context).garageMissingEngineCompatibility;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          resolue ? Icons.check_circle_outline : Icons.info_outline,
          size: 16,
          color: couleur,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: couleur),
          ),
        ),
      ],
    );
  }
}

/// Ce qu'un modèle tapé à la main coûte, et ce qu'il ne coûte pas.
///
/// Dit ici, au moment du choix, et non à l'enregistrement : la personne a
/// encore la liste sous les yeux et peut y revenir. Et dit entièrement — ne
/// mentionner que la perte ferait renoncer à un enregistrement parfaitement
/// utile, alors que l'essentiel du garage continue de fonctionner.
class _ModeleLibreHint extends StatelessWidget {
  const _ModeleLibreHint();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              AppLocalizations.of(context).garageUnlistedModelServices,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;
  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
  );
}

/// Entoure un champ texte d'une bordure verte subtile s'il a été pré-rempli.
class _PrefilledField extends StatelessWidget {
  final bool prefilled;
  final Widget child;
  const _PrefilledField({required this.prefilled, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!prefilled) return child;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.green.withValues(alpha: 0.5),
          width: 1.5,
        ),
      ),
      child: child,
    );
  }
}

/// Idem pour les Dropdown.
class _PrefilledDropdown<T> extends StatelessWidget {
  final bool prefilled;
  final Widget child;
  const _PrefilledDropdown({required this.prefilled, required this.child});

  @override
  Widget build(BuildContext context) =>
      _PrefilledField(prefilled: prefilled, child: child);
}

// ─────────────────────────────────────────────────────────────────────────────
// Bloc saisie VIN
// ─────────────────────────────────────────────────────────────────────────────

class _VinScanBlock extends StatelessWidget {
  final TextEditingController controller;
  final VinDecodeState vinState;
  final ValueChanged<String> onChanged;
  final VoidCallback onDecodePressed;
  final bool isTwoWheeler;

  const _VinScanBlock({
    required this.controller,
    required this.vinState,
    required this.onChanged,
    required this.onDecodePressed,
    this.isTwoWheeler = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Titre avec badge "Nouveau"
        Row(
          children: [
            const Icon(Icons.qr_code_2, size: 20),
            const SizedBox(width: 8),
            // Flexible, et non brut : un Text dans un Row réclame toute sa
            // largeur naturelle. Sur un téléphone de 320 points, ou avec les
            // caractères grossis au deuxième cran, ce titre poussait la ligne
            // hors de l'écran — Flutter peignait alors sa bande rayée par
            // dessus le bloc VIN tout entier.
            Flexible(
              child: Text(
                AppLocalizations.of(context).garageVinAutomaticTitle,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'BETA',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          AppLocalizations.of(context).garageVinAutomaticExplanation,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),

        // Champ VIN + bouton décoder
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: controller,
                decoration: InputDecoration(
                  labelText: isTwoWheeler
                      ? AppLocalizations.of(context).vehiclesFrameNumberLabel
                      : AppLocalizations.of(context).garageVinLabel,
                  hintText: isTwoWheeler
                      ? 'YAMAHAFRAME01'
                      : 'JTDBE30K453012345',
                  prefixIcon: const Icon(Icons.numbers),
                  // Icône d'état à droite
                  suffixIcon: _VinStatusIcon(vinState: vinState),
                  helperText: controller.text.isNotEmpty
                      ? (isTwoWheeler
                            ? AppLocalizations.of(
                                context,
                              ).vehiclesFrameNumberHelper
                            : AppLocalizations.of(context).garageVinLength(
                                (controller.text.trim().length).toString(),
                              ))
                      : null,
                ),
                textCapitalization: TextCapitalization.characters,
                maxLength: isTwoWheeler ? 32 : 17,
                buildCounter:
                    (
                      _, {
                      required currentLength,
                      required isFocused,
                      maxLength,
                    }) => null, // on gère le compteur via helperText
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    isTwoWheeler
                        ? RegExp(r'[A-Za-z0-9-]')
                        : RegExp(r'[A-HJ-NPR-Z0-9a-hj-npr-z]'),
                  ),
                  LengthLimitingTextInputFormatter(isTwoWheeler ? 32 : 17),
                  _UpperCaseFormatter(),
                ],
                onChanged: onChanged,
                validator: (v) {
                  if (v == null || v.isEmpty) return null;
                  if (isTwoWheeler) {
                    if (v.length < 5 || v.length > 32) {
                      return AppLocalizations.of(
                        context,
                      ).vehiclesFrameNumberInvalid;
                    }
                    return null;
                  }
                  if (v.length != 17) {
                    return AppLocalizations.of(context).garageVinInvalidLength;
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: FilledButton.tonal(
                onPressed: vinState.isLoading ? null : onDecodePressed,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(72, 56),
                  padding: EdgeInsets.zero,
                ),
                child: vinState.isLoading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.search, size: 20),
                          Text(
                            AppLocalizations.of(context).garageVinDecodeAction,
                            style: TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Icône d'état dans le champ VIN (spinner / check / erreur).
class _VinStatusIcon extends StatelessWidget {
  final VinDecodeState vinState;
  const _VinStatusIcon({required this.vinState});

  @override
  Widget build(BuildContext context) {
    if (vinState.isLoading) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    final result = vinState.result.valueOrNull;
    if (result == null) return const SizedBox.shrink();

    if (!result.valid) {
      return const Icon(Icons.error_outline, color: Colors.red);
    }

    return Icon(
      Icons.check_circle_outline,
      color: result.hasMatches ? Colors.green : Colors.orange,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Bandeau de confiance
// ─────────────────────────────────────────────────────────────────────────────

class _ConfidenceBanner extends StatelessWidget {
  final VinDecodeResult result;
  const _ConfidenceBanner({required this.result});

  @override
  Widget build(BuildContext context) {
    if (!result.valid) {
      return _Banner(
        icon: Icons.error_outline,
        color: Colors.red,
        title: AppLocalizations.of(context).garageVinInvalidTitle,
        subtitle: result.warnings.isNotEmpty ? result.warnings.first : null,
      );
    }

    final (icon, color, title, subtitle) = switch (result.confidence) {
      'high' => (
        Icons.verified_outlined,
        Colors.green,
        AppLocalizations.of(context).garageVinCompletedTitle,
        AppLocalizations.of(context).garageVinCompletedBody,
      ),
      'medium' => (
        Icons.info_outline,
        Colors.orange,
        AppLocalizations.of(context).garageVinPartialTitle,
        AppLocalizations.of(context).garageVinPartialBody,
      ),
      'low' => (
        Icons.warning_amber_outlined,
        Colors.amber.shade700,
        AppLocalizations.of(context).garageVinLimitedTitle,
        result.nhtsa == null
            ? AppLocalizations.of(context).garageVinOfflineYearOnly
            : AppLocalizations.of(context).garageVinUnknownModel,
      ),
      _ => (
        Icons.help_outline,
        Colors.grey,
        AppLocalizations.of(context).garageVinNoMatchTitle,
        AppLocalizations.of(context).garageVinNoMatchBody,
      ),
    };

    final warnings = result.warnings
        .where((w) => !w.contains('inaccessible')) // déjà dans subtitle si low
        .toList();

    return Column(
      children: [
        _Banner(icon: icon, color: color, title: title, subtitle: subtitle),
        for (final w in warnings)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _Banner(
              icon: Icons.info_outline,
              color: Colors.blueGrey,
              title: w,
            ),
          ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;

  const _Banner({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: 12,
                      color: color.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Hint années candidates
// ─────────────────────────────────────────────────────────────────────────────

/// Affiché quand le VIN a 2 années candidates (cycles 30 ans) :
/// chips cliquables pour choisir rapidement.
class _YearCandidatesHint extends StatelessWidget {
  final List<int> candidates;
  final ValueChanged<int> onSelect;

  const _YearCandidatesHint({required this.candidates, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 8,
        children: [
          Text(
            AppLocalizations.of(context).garageVinTwoYears,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ...candidates.map(
            (y) => ActionChip(
              label: Text('$y'),
              onPressed: () => onSelect(y),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
            ),
          ),
        ],
      ),
    );
  }
}

/// Signale une génération qui n'existait pas l'année du véhicule.
///
/// Le cas se produit parce qu'un « modèle » est ici une génération : trois
/// Corolla coexistent, et la première de la liste est la plus récente. Choisir
/// la mauvaise ne se voyait nulle part, et privait ensuite le véhicule des
/// pièces qui lui correspondent vraiment — celles d'une E210 ne vont pas sur
/// une E180.
///
/// L'avertissement propose la bonne génération plutôt que de se contenter de
/// constater l'erreur : sans cela, il faudrait rouvrir la liste et deviner à
/// nouveau. Quand plusieurs générations couvrent l'année — elles se
/// chevauchent sur leur millésime de transition — on les propose toutes au
/// lieu d'en imposer une.
class _GenerationHint extends StatelessWidget {
  const _GenerationHint({
    required this.modele,
    required this.annee,
    required this.alternatives,
    required this.onSelect,
  });

  final ModelRef modele;
  final int annee;
  final List<ModelRef> alternatives;
  final ValueChanged<ModelRef> onSelect;

  @override
  Widget build(BuildContext context) {
    const couleur = Color(0xFF8A5A00);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAEEDA),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline, size: 18, color: couleur),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  garageModelYears(AppLocalizations.of(context), modele) == null
                      ? AppLocalizations.of(context).garageGenerationMismatch(
                          referenceModelDisplayName(
                            modele,
                            AppLocalizations.of(context),
                          ),
                          (annee).toString(),
                        )
                      : AppLocalizations.of(
                          context,
                        ).garageGenerationYearMismatch(
                          (modele.generation ?? modele.name).toString(),
                          (garageModelYears(
                            AppLocalizations.of(context),
                            modele,
                          )).toString(),
                          (annee).toString(),
                        ),
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: couleur),
                ),
              ),
            ],
          ),
          if (alternatives.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              alternatives.length == 1
                  ? AppLocalizations.of(
                      context,
                    ).garageGenerationAlternativeQuestion
                  : AppLocalizations.of(
                      context,
                    ).garageGenerationAlternatives((annee).toString()),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: couleur,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final m in alternatives)
                  ActionChip(
                    label: Text(
                      garageModelDisplayName(AppLocalizations.of(context), m),
                    ),
                    onPressed: () => onSelect(m),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ] else
            // Le cas du Mazda3 de 2014 : la seule generation en base commence
            // en 2018. Rien a proposer, et le dire vaut mieux que se taire —
            // la personne saurait sinon que quelque chose cloche sans savoir
            // qu'aucun choix correct n'existe.
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                AppLocalizations.of(
                  context,
                ).garageGenerationNoAlternative(modele.commercialName),
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: couleur),
              ),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Formatter
// ─────────────────────────────────────────────────────────────────────────────

/// Convertit la saisie en majuscules à la volée.
class _UpperCaseFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}
