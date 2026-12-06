import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/catalog_repository.dart';
import '../../data/models/vehicle.dart';
import '../../data/models/catalog_vehicle_item.dart';
import '../../data/models/accessory.dart';
import '../../data/models/part.dart';
import '../../data/models/part_category.dart';
import '../../data/models/manufacturer.dart';
import '../../../../features/auth/presentation/providers/auth_provider.dart';
import '../../../../features/garage/data/garage_repository.dart';
import '../../../../features/garage/data/models/garage_compatibility.dart';
import '../../../../features/garage/data/models/owned_vehicle.dart';
import '../../../../shared/models/paged_state.dart';

// ════════════════════════════════════════════════════════════════
// FILTRES
// ════════════════════════════════════════════════════════════════

class VehicleFilter {
  final String? search;
  final String? availability; // null | 'sale' | 'rent'
  final String? condition;
  final String? assetKind; // null | 'road_vehicle' | 'equipment'
  final String? equipmentType;
  final String? vehicleType;  // null | 'passenger' | 'utility' | 'heavy'
  final String? bodyStyle;    // null | 'sedan' | 'suv' | 'pickup' | 'minibus' | 'bus' | …
  final int? yearMin;
  final int? yearMax;
  final double? priceMax;
  final String? city;
  final int? locationId;
  final bool? customsCleared; // true = uniquement les importés dédouanés
  final bool? deal;           // true = uniquement les véhicules mis en avant
  final bool? validatedByAutoParc;

  /// null | 'registered' | 'unregistered'
  ///
  /// Les deux critères que l'acheteur d'ici oppose d'abord : un véhicule déjà
  /// immatriculé se conduit le jour même ; un importé demande des démarches,
  /// et « dédouané » dit seulement que la première est faite. L'API savait
  /// filtrer là-dessus depuis le début — `registration_status` sur
  /// `/catalog/vehicles` — et l'application ne le demandait jamais.
  final String? registrationStatus;

  const VehicleFilter({
    this.search,
    this.availability,
    this.condition,
    this.assetKind,
    this.equipmentType,
    this.vehicleType,
    this.bodyStyle,
    this.yearMin,
    this.yearMax,
    this.priceMax,
    this.city,
    this.locationId,
    this.customsCleared,
    this.deal,
    this.validatedByAutoParc,
    this.registrationStatus,
  });

  VehicleFilter copyWith({
    String? search,
    String? availability,
    String? condition,
    String? assetKind,
    String? equipmentType,
    String? vehicleType,
    String? bodyStyle,
    int? yearMin,
    int? yearMax,
    double? priceMax,
    String? city,
    int? locationId,
    bool? customsCleared,
    bool? deal,
    bool? validatedByAutoParc,
    String? registrationStatus,
    bool clearSearch = false,
    bool clearAvailability = false,
    bool clearCondition = false,
    bool clearAssetKind = false,
    bool clearEquipmentType = false,
    bool clearVehicleType = false,
    bool clearBodyStyle = false,
    bool clearYearMin = false,
    bool clearYearMax = false,
    bool clearPriceMax = false,
    bool clearCity = false,
    bool clearLocation = false,
    bool clearCustomsCleared = false,
    bool clearDeal = false,
    bool clearValidatedByAutoParc = false,
    bool clearRegistrationStatus = false,
  }) =>
      VehicleFilter(
        search:         clearSearch         ? null : (search       ?? this.search),
        availability:   clearAvailability   ? null : (availability ?? this.availability),
        condition:      clearCondition      ? null : (condition    ?? this.condition),
        assetKind: clearAssetKind ? null : (assetKind ?? this.assetKind),
        equipmentType: clearEquipmentType
            ? null
            : (equipmentType ?? this.equipmentType),
        vehicleType:    clearVehicleType    ? null : (vehicleType  ?? this.vehicleType),
        bodyStyle:      clearBodyStyle      ? null : (bodyStyle    ?? this.bodyStyle),
        yearMin:        clearYearMin        ? null : (yearMin      ?? this.yearMin),
        yearMax:        clearYearMax        ? null : (yearMax      ?? this.yearMax),
        priceMax:       clearPriceMax       ? null : (priceMax     ?? this.priceMax),
        city:           clearCity           ? null : (city         ?? this.city),
        locationId:     clearLocation       ? null : (locationId   ?? this.locationId),
        customsCleared: clearCustomsCleared ? null : (customsCleared ?? this.customsCleared),
        deal:           clearDeal           ? null : (deal           ?? this.deal),
        validatedByAutoParc: clearValidatedByAutoParc ? null : (validatedByAutoParc ?? this.validatedByAutoParc),
        registrationStatus: clearRegistrationStatus
            ? null
            : (registrationStatus ?? this.registrationStatus),
      );
}

final vehicleFilterProvider =
    StateProvider<VehicleFilter>((ref) => const VehicleFilter());

// ─────────────────────────────────────────────────────────────────

class AccessoryFilter {
  final String? search;
  final String? category;
  final double? priceMax;
  final String? city;
  final int?    locationId;
  final bool inactiveOnly;
  final bool withoutFitments;

  const AccessoryFilter({
    this.search,
    this.category,
    this.priceMax,
    this.city,
    this.locationId,
    this.inactiveOnly = false,
    this.withoutFitments = false,
  });

  AccessoryFilter copyWith({
    String? search,
    String? category,
    double? priceMax,
    String? city,
    int?    locationId,
    bool? inactiveOnly,
    bool? withoutFitments,
    bool clearSearch   = false,
    bool clearCategory = false,
    bool clearCity     = false,
    bool clearLocation = false,
  }) =>
      AccessoryFilter(
        search:     clearSearch   ? null : (search     ?? this.search),
        category:   clearCategory ? null : (category   ?? this.category),
        priceMax:   priceMax      ?? this.priceMax,
        city:       clearCity     ? null : (city       ?? this.city),
        locationId: clearLocation ? null : (locationId ?? this.locationId),
        inactiveOnly: inactiveOnly ?? this.inactiveOnly,
        withoutFitments: withoutFitments ?? this.withoutFitments,
      );
}

final accessoryFilterProvider =
    StateProvider<AccessoryFilter>((ref) => const AccessoryFilter());

// ─────────────────────────────────────────────────────────────────

class PartFilter {
  final String? search;
  final String? oem;
  final int? categoryId;
  final bool inStockOnly;
  final int? vehicleModelId;

  /// Le véhicule du garage derrière [vehicleModelId], quand le filtre
  /// « compatible » vient de lui. Ses critères (année, finition, moteur…)
  /// accompagnent la recherche : sans eux, le serveur ne retient que les
  /// compatibilités valables pour TOUTES les années et TOUS les moteurs, et il
  /// n'en reste presque aucune.
  final OwnedVehicle? garageVehicle;
  final String? city;
  final int? locationId;
  final bool inactiveOnly;
  final bool withoutFitments;

  const PartFilter({
    this.search,
    this.oem,
    this.categoryId,
    this.inStockOnly = false,
    this.vehicleModelId,
    this.garageVehicle,
    this.city,
    this.locationId,
    this.inactiveOnly = false,
    this.withoutFitments = false,
  });

  PartFilter copyWith({
    String? search,
    String? oem,
    int? categoryId,
    bool? inStockOnly,
    int? vehicleModelId,
    OwnedVehicle? garageVehicle,
    String? city,
    int? locationId,
    bool? inactiveOnly,
    bool? withoutFitments,
    bool clearCity = false,
    bool clearLocation = false,
    bool clearVehicleModel = false,
    bool clearCategory = false,
    // `clearSearch` ET `clearOem` MANQUAIENT, et leur absence rendait ces deux
    // filtres INEFFACABLES. Dans ce `copyWith`, `null` veut dire « ne change
    // pas » : `copyWith(search: null)` — ce que faisait le bouton « ✕ » de la
    // liste des pieces — ne faisait donc RIEN. Une fois une recherche saisie,
    // la liste restait filtree pour de bon, au clavier comme au bouton.
    //
    // VehicleFilter et AccessoryFilter portaient deja `clearSearch` ; seul
    // celui-ci ne l'avait pas, et c'est pourquoi le defaut y etait total
    // plutot que partiel.
    bool clearSearch = false,
    bool clearOem = false,
  }) =>
      PartFilter(
        search:        clearSearch   ? null : (search     ?? this.search),
        oem:           clearOem      ? null : (oem        ?? this.oem),
        categoryId:    clearCategory ? null : (categoryId ?? this.categoryId),
        inStockOnly:   inStockOnly   ?? this.inStockOnly,
        vehicleModelId:clearVehicleModel ? null : (vehicleModelId ?? this.vehicleModelId),
        garageVehicle: clearVehicleModel ? null : (garageVehicle ?? this.garageVehicle),
        city:          clearCity     ? null : (city       ?? this.city),
        locationId:    clearLocation ? null : (locationId ?? this.locationId),
        inactiveOnly:  inactiveOnly  ?? this.inactiveOnly,
        withoutFitments: withoutFitments ?? this.withoutFitments,
      );
}

final partFilterProvider = StateProvider<PartFilter>((ref) => const PartFilter());

// ════════════════════════════════════════════════════════════════
// NOTIFIERS PAGINÉS
// ════════════════════════════════════════════════════════════════

// ── Véhicules ────────────────────────────────────────────────────

final vehicleListProvider =
    AutoDisposeNotifierProvider<VehicleListNotifier, PagedState<CatalogVehicleItem>>(
  VehicleListNotifier.new,
);

class VehicleListNotifier extends AutoDisposeNotifier<PagedState<CatalogVehicleItem>> {
  static const _perPage = 20;
  int _page = 0;
  bool _fetching = false;

  @override
  PagedState<CatalogVehicleItem> build() {
    // Se reconstruit (reset) à chaque changement de filtre
    ref.watch(vehicleFilterProvider);
    _page = 0;
    _fetching = false;
    Future.microtask(_fetchNext);
    return const PagedState.loading();
  }

  Future<void> _fetchNext() async {
    if (_fetching) return;
    _fetching = true;
    final nextPage = _page + 1;
    final isFirst  = nextPage == 1;

    state = state.copyWith(
      isLoading:     isFirst,
      isLoadingMore: !isFirst,
      clearError:    true,
    );

    try {
      final filter = ref.read(vehicleFilterProvider);
      final resp   = await ref.read(catalogRepositoryProvider).getVehicleListings(
        page:         nextPage,
        perPage:      _perPage,
        search:       filter.search,
        availability: filter.availability,
        condition:    filter.condition,
        assetKind:    filter.assetKind,
        equipmentType: filter.equipmentType,
        vehicleType:  filter.vehicleType,
        bodyStyle:    filter.bodyStyle,
        yearMin:      filter.yearMin,
        yearMax:      filter.yearMax,
        priceMax:     filter.priceMax,
        city:         filter.city,
        locationId:   filter.locationId,
        customsCleared: filter.customsCleared,
        registrationStatus: filter.registrationStatus,
        deal:           filter.deal,
        validatedByAutoParc: filter.validatedByAutoParc,
      );
      _page = nextPage;
      // Offset pages can overlap when a new listing enters the feed. Keep
      // each source/id once, preserving its position and taking its newest payload.
      final itemsByKey = <String, CatalogVehicleItem>{
        if (!isFirst) for (final item in state.items) item.key: item,
        for (final item in resp.data) item.key: item,
      };
      state = state.copyWith(
        items:         itemsByKey.values.toList(growable: false),
        total:         resp.total,
        hasMore:       resp.hasNextPage,
        isLoading:     false,
        isLoadingMore: false,
        clearError:    true,
      );
    } catch (e) {
      state = state.copyWith(
        isLoading:     false,
        isLoadingMore: false,
        error:         e,
      );
    } finally {
      _fetching = false;
    }
  }

  /// Charge la page suivante (appelé quand l'utilisateur approche du bas).
  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoadingMore || state.isLoading) return;
    await _fetchNext();
  }

  /// Recharge depuis la page 1.
  Future<void> refresh() async {
    _page = 0;
    _fetching = false;
    state = const PagedState.loading();
    await _fetchNext();
  }
}

// ── Accessoires ──────────────────────────────────────────────────

final accessoryListProvider =
    AutoDisposeNotifierProvider<AccessoryListNotifier, PagedState<Accessory>>(
  AccessoryListNotifier.new,
);

class AccessoryListNotifier extends AutoDisposeNotifier<PagedState<Accessory>> {
  static const _perPage = 20;
  int _page = 0;
  bool _fetching = false;
  int _generation = 0;

  @override
  PagedState<Accessory> build() {
    ref.watch(accessoryFilterProvider);
    ref.watch(authProvider.select((auth) => auth.isStaff));
    final generation = ++_generation;
    ref.onDispose(() => _generation++);
    _page = 0;
    _fetching = false;
    Future.microtask(() {
      if (generation == _generation) _fetchNext();
    });
    return const PagedState.loading();
  }

  Future<void> _fetchNext() async {
    if (_fetching) return;
    _fetching = true;
    final generation = _generation;
    final forStaff = ref.read(authProvider).isStaff;
    final nextPage = _page + 1;
    final isFirst = nextPage == 1;

    state = state.copyWith(
      isLoading: isFirst,
      isLoadingMore: !isFirst,
      clearError: true,
    );

    try {
      final filter = ref.read(accessoryFilterProvider);
      final resp = await ref
          .read(catalogRepositoryProvider)
          .getAccessories(
            forStaff: forStaff,
            page: nextPage,
            perPage: _perPage,
            search: filter.search,
            category: filter.category,
            priceMax: filter.priceMax,
            city: filter.city,
            locationId: filter.locationId,
            inactiveOnly: filter.inactiveOnly,
            withoutFitments: filter.withoutFitments,
          );
      // Une déconnexion, un filtre ou un rafraîchissement a pu remplacer
      // cette liste pendant l’appel : sa réponse ne doit plus être affichée.
      if (generation != _generation) return;
      _page = nextPage;
      var articles = filter.inactiveOnly
          ? resp.data.where((article) => !article.isActive).toList()
          : resp.data;
      // Repli si un serveur encore ancien ignore without_fitments=1.
      if (filter.withoutFitments) {
        articles = articles
            .where((article) => article.compatibiliteARenseigner)
            .toList();
      }
      state = state.copyWith(
        items: isFirst ? articles : [...state.items, ...articles],
        total: resp.total,
        hasMore: resp.hasNextPage,
        isLoading: false,
        isLoadingMore: false,
        clearError: true,
      );
    } catch (e) {
      if (generation != _generation) return;
      state = state.copyWith(isLoading: false, isLoadingMore: false, error: e);
    } finally {
      if (generation == _generation) _fetching = false;
    }
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoadingMore || state.isLoading) return;
    await _fetchNext();
  }

  Future<void> refresh() async {
    _generation++;
    _page = 0;
    _fetching = false;
    state = const PagedState.loading();
    await _fetchNext();
  }
}

// ── Pièces détachées ─────────────────────────────────────────────

final partListProvider =
    AutoDisposeNotifierProvider<PartListNotifier, PagedState<Part>>(
  PartListNotifier.new,
);

class PartListNotifier extends AutoDisposeNotifier<PagedState<Part>> {
  static const _perPage = 20;
  int _page = 0;
  bool _fetching = false;
  int _generation = 0;

  @override
  PagedState<Part> build() {
    ref.watch(partFilterProvider);
    ref.watch(authProvider.select((auth) => auth.isStaff));
    final generation = ++_generation;
    ref.onDispose(() => _generation++);
    _page = 0;
    _fetching = false;
    Future.microtask(() {
      if (generation == _generation) _fetchNext();
    });
    return const PagedState.loading();
  }

  Future<void> _fetchNext() async {
    if (_fetching) return;
    _fetching = true;
    final generation = _generation;
    final forStaff = ref.read(authProvider).isStaff;
    final nextPage = _page + 1;
    final isFirst  = nextPage == 1;

    state = state.copyWith(
      isLoading:     isFirst,
      isLoadingMore: !isFirst,
      clearError:    true,
    );

    try {
      final filter = ref.read(partFilterProvider);
      final catalogue = ref.read(catalogRepositoryProvider);
      final vehicule  = filter.garageVehicle;
      final modele    = filter.vehicleModelId;
      // Le filtre « compatible » d'un véhicule du garage porte tous ses
      // critères et ouvre aux pièces « à confirmer » : le serveur ne rend sinon
      // que les pièces CONFIRMÉES, et la liste reste vide tant que la preuve
      // manque. Le verdict de chaque pièce voyage avec elle.
      final resp = vehicule != null && modele != null
          ? await catalogue.getPartsForGarageVehicle(
              page:            nextPage,
              perPage:         _perPage,
              search:          filter.search,
              oem:             filter.oem,
              categoryId:      filter.categoryId,
              inStockOnly:     filter.inStockOnly,
              city:            filter.city,
              locationId:      filter.locationId,
              vehicleModelId:  modele,
              vehicleCriteria: vehicule.fitmentCriteria,
            )
          : await catalogue.getParts(
        forStaff:      forStaff,
        page:          nextPage,
        perPage:       _perPage,
        search:        filter.search,
        oem:           filter.oem,
        categoryId:    filter.categoryId,
        inStockOnly:   filter.inStockOnly,
        vehicleModelId:filter.vehicleModelId,
        city:          filter.city,
        locationId:    filter.locationId,
        inactiveOnly:  filter.inactiveOnly,
        withoutFitments: filter.withoutFitments,
      );
      // Une déconnexion, un filtre ou un rafraîchissement a pu remplacer
      // cette liste pendant l'appel : sa réponse ne doit plus être affichée.
      if (generation != _generation) return;
      _page = nextPage;
      var pieces = filter.inactiveOnly
          ? resp.data.where((piece) => !piece.isActive).toList()
          : resp.data;
      // Repli si un serveur encore ancien ignore without_fitments=1.
      if (filter.withoutFitments) {
        pieces = pieces.where((piece) => piece.compatibiliteARenseigner).toList();
      }
      state = state.copyWith(
        items:         isFirst ? pieces : [...state.items, ...pieces],
        total:         resp.total,
        hasMore:       resp.hasNextPage,
        isLoading:     false,
        isLoadingMore: false,
        clearError:    true,
      );
    } catch (e) {
      if (generation != _generation) return;
      state = state.copyWith(
        isLoading:     false,
        isLoadingMore: false,
        error:         e,
      );
    } finally {
      if (generation == _generation) _fetching = false;
    }
  }

  Future<void> loadMore() async {
    if (!state.hasMore || state.isLoadingMore || state.isLoading) return;
    await _fetchNext();
  }

  Future<void> refresh() async {
    _generation++;
    _page = 0;
    _fetching = false;
    state = const PagedState.loading();
    await _fetchNext();
  }
}

// ════════════════════════════════════════════════════════════════
// PROVIDERS DÉTAIL (inchangés)
// ════════════════════════════════════════════════════════════════

final vehicleDetailProvider =
    FutureProvider.autoDispose.family<Vehicle, int>((ref, id) async {
  return ref.read(catalogRepositoryProvider).getVehicle(id);
});

/// Nombre de véhicules mis en avant (bonne affaire, vente flash, déstockage).
///
/// Sert uniquement à savoir s'il faut signaler la puce « Bonne affaire » :
/// on demande donc une seule ligne et on ne lit que le total, plutôt que de
/// rapatrier des véhicules dont on n'affiche rien.
final dealCountProvider = FutureProvider<int>((ref) async {
  final resp = await ref.read(catalogRepositoryProvider).getVehicles(
    deal: true,
    perPage: 1,
  );
  return resp.total;
});

final accessoryDetailProvider =
    FutureProvider.autoDispose.family<Accessory, int>((ref, id) async {
  final forStaff = ref.watch(authProvider.select((auth) => auth.isStaff));
  return ref.read(catalogRepositoryProvider).getAccessory(id, forStaff: forStaff);
});

final partDetailProvider =
    FutureProvider.autoDispose.family<Part, int>((ref, id) async {
  final forStaff = ref.watch(authProvider.select((auth) => auth.isStaff));
  return ref.read(catalogRepositoryProvider).getPart(id, forStaff: forStaff);
});

/// Catégories de pièces — chargées une fois.
///
/// L'arbre complet, et c'est voulu : ce provider alimente les menus où l'on
/// CHOISIT une catégorie — ajout et modification d'une pièce, « Exprimer un
/// besoin ». Y retirer les catégories vides interdirait de classer la première
/// pièce d'une catégorie, et viderait le champ d'une pièce déjà rangée dans
/// une catégorie devenue absente de la liste. Les pastilles de filtre, elles,
/// lisent [categoriesAvecPiecesProvider].
final partCategoriesProvider =
    FutureProvider<List<PartCategory>>((ref) async {
  return ref.read(catalogRepositoryProvider).getPartCategories();
});

/// Les catégories qui mènent à une pièce — pour les pastilles de filtre.
///
/// `autoDispose` à dessein : l'occupation suit le stock, et la liste est donc
/// redemandée à chaque ouverture de l'écran plutôt que conservée pour la
/// session. Elle n'est pas non plus mise en cache sur le disque, pour la même
/// raison.
final categoriesAvecPiecesProvider =
    FutureProvider.autoDispose<List<PartCategory>>((ref) async {
  return ref.read(catalogRepositoryProvider).getPartCategoriesNonVides();
});

/// Les catégories d'accessoires qui portent au moins un article en vente.
final categoriesAccessoiresOccupeesProvider =
    FutureProvider.autoDispose<Set<String>>((ref) async {
  return ref.read(catalogRepositoryProvider).getAccessoryCategoriesOccupees();
});

/// Fabricants — chargés une fois.
final manufacturersProvider =
    FutureProvider<List<Manufacturer>>((ref) async {
  return ref.read(catalogRepositoryProvider).getManufacturers();
});

/// IDs des pièces compatibles avec un véhicule du garage — chargés une seule
/// fois et partagés par toutes les tuiles de la liste grâce au cache family.
///
/// Passer [vehicleId] = -1 court-circuite l'appel API et retourne un ensemble vide
/// (évite le watch conditionnel dans les tuiles).
final compatiblePartIdsProvider = FutureProvider.autoDispose
    .family<Set<int>, int>((ref, vehicleId) async {
  if (vehicleId == -1) return const <int>{};
  return ref.read(garageRepositoryProvider).compatiblePartIds(vehicleId);
});

/// Compatibilité d'une pièce avec les véhicules du garage du client connecté.
///
/// Auto-dispose : recalculé à chaque ouverture de la fiche pièce.
/// Erreur silencieuse pour les utilisateurs non connectés (Firebase 401).
final garageCompatibilityProvider = FutureProvider.autoDispose
    .family<List<GarageCompatibility>, int>((ref, partId) async {
  return ref.read(garageRepositoryProvider).checkPartCompatibility(partId);
});
