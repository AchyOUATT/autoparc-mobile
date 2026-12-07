import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/api_exception.dart';
import '../../../core/api/endpoints.dart';
import '../../../core/local/catalog_local_cache.dart';
import '../../../shared/models/paginated_response.dart';
import 'models/vehicle.dart';
import 'models/catalog_vehicle_item.dart';
import '../../private_sales/data/private_listing_repository.dart';
import 'models/accessory.dart';
import 'models/part.dart';
import 'models/part_category.dart';
import 'models/manufacturer.dart';

final catalogRepositoryProvider = Provider<CatalogRepository>(
  (ref) => CatalogRepository(
    ref.read(apiClientProvider),
    ref.read(catalogLocalCacheProvider),
  ),
);

/// Accès aux données du catalogue public (pas d'auth requise).
class CatalogRepository {
  final ApiClient _client;
  final CatalogLocalCache _cache;

  const CatalogRepository(this._client, this._cache);

  // ── Véhicules ────────────────────────────────────────────────────

  /// Public feed with one server-side pagination across stock and private
  /// listings. A server without this route still serves the legacy stock
  /// catalogue; other failures remain visible instead of hiding announcements.
  Future<PaginatedResponse<CatalogVehicleItem>> getVehicleListings({
    int page = 1,
    int perPage = 20,
    String? search,
    String? availability,
    String? assetKind,
    String? equipmentType,
    String? vehicleType,
    String? bodyStyle,
    String? brandId,
    int? yearMin,
    int? yearMax,
    double? priceMax,
    String? condition,
    String? originCountryId,
    String? city,
    int? locationId,
    bool? customsCleared,
    bool? deal,
    bool? validatedByAutoParc,
    String? registrationStatus,
    bool includePrivate = privateSalesEnabled,
  }) async {
    final params = _vehicleParams(
      page: page,
      perPage: perPage,
      search: search,
      availability: availability,
      assetKind: assetKind,
      equipmentType: equipmentType,
      vehicleType: vehicleType,
      bodyStyle: bodyStyle,
      brandId: brandId,
      yearMin: yearMin,
      yearMax: yearMax,
      priceMax: priceMax,
      condition: condition,
      originCountryId: originCountryId,
      city: city,
      locationId: locationId,
      customsCleared: customsCleared,
      deal: deal,
      validatedByAutoParc: validatedByAutoParc,
      registrationStatus: registrationStatus,
    )..['include_private'] = includePrivate ? '1' : '0';

    try {
      final json = await _client.get(
        Endpoints.catalogVehicleListings,
        params: params,
      );
      return PaginatedResponse.fromJson(json, CatalogVehicleItem.fromJson);
    } on ApiException catch (error) {
      if (!error.isNotFound || validatedByAutoParc == true) rethrow;
      final legacy = await getVehicles(
        page: page,
        perPage: perPage,
        search: search,
        availability: availability,
        assetKind: assetKind,
        equipmentType: equipmentType,
        vehicleType: vehicleType,
        bodyStyle: bodyStyle,
        brandId: brandId,
        yearMin: yearMin,
        yearMax: yearMax,
        priceMax: priceMax,
        condition: condition,
        originCountryId: originCountryId,
        city: city,
        locationId: locationId,
        customsCleared: customsCleared,
        deal: deal,
        validatedByAutoParc: validatedByAutoParc,
        registrationStatus: registrationStatus,
      );
      return PaginatedResponse(
        data: legacy.data
            .map(CatalogVehicleItem.vehicle)
            .toList(growable: false),
        currentPage: legacy.currentPage,
        lastPage: legacy.lastPage,
        total: legacy.total,
        perPage: legacy.perPage,
        nextUrl: legacy.nextUrl,
      );
    }
  }

  Future<PaginatedResponse<Vehicle>> getVehicles({
    int page = 1,
    int perPage = 20,
    String? search,
    String? availability, // 'sale' | 'rent' | null (tous)
    String? assetKind, // 'road_vehicle' | 'equipment' | null (tous)
    String? equipmentType,
    String? vehicleType, // 'passenger' | 'utility' | 'heavy' | null (tous)
    String?
    bodyStyle, // 'sedan' | 'suv' | 'pickup' | 'minibus' | 'bus' | … | null
    String? brandId,
    int? yearMin,
    int? yearMax,
    double? priceMax,
    String? condition, // 'new' | 'used' | 'damaged'
    String? originCountryId,
    String? city, // filtre par ville
    int? locationId, // filtre par agence précise
    bool? customsCleared, // true = uniquement les importés dédouanés
    bool? deal, // true = uniquement les véhicules mis en avant
    bool? validatedByAutoParc,
    String? registrationStatus, // null | 'registered' | 'unregistered'
  }) async {
    final params = _vehicleParams(
      page: page,
      perPage: perPage,
      search: search,
      availability: availability,
      assetKind: assetKind,
      equipmentType: equipmentType,
      vehicleType: vehicleType,
      bodyStyle: bodyStyle,
      brandId: brandId,
      yearMin: yearMin,
      yearMax: yearMax,
      priceMax: priceMax,
      condition: condition,
      originCountryId: originCountryId,
      city: city,
      locationId: locationId,
      customsCleared: customsCleared,
      deal: deal,
      validatedByAutoParc: validatedByAutoParc,
      registrationStatus: registrationStatus,
    );

    final json = await _client.get(Endpoints.catalogVehicles, params: params);
    return PaginatedResponse.fromJson(json, Vehicle.fromJson);
  }

  Map<String, dynamic> _vehicleParams({
    required int page,
    required int perPage,
    required String? search,
    required String? availability,
    required String? assetKind,
    required String? equipmentType,
    required String? vehicleType,
    required String? bodyStyle,
    required String? brandId,
    required int? yearMin,
    required int? yearMax,
    required double? priceMax,
    required String? condition,
    required String? originCountryId,
    required String? city,
    required int? locationId,
    required bool? customsCleared,
    required bool? deal,
    required bool? validatedByAutoParc,
    required String? registrationStatus,
  }) => <String, dynamic>{
    'page': page,
    'per_page': perPage,
    if (search != null && search.isNotEmpty) 'q': search,
    if (assetKind != null) 'asset_kind': assetKind,
    if (equipmentType != null) 'equipment_type': equipmentType,
    if (vehicleType != null) 'vehicle_type': vehicleType,
    if (bodyStyle != null) 'body_style': bodyStyle,
    if (brandId != null) 'brand_id': brandId,
    if (yearMin != null) 'year_min': yearMin,
    if (yearMax != null) 'year_max': yearMax,
    if (priceMax != null) 'price_max': priceMax.toInt(),
    if (condition != null) 'condition': condition,
    if (validatedByAutoParc == true) 'validated_by_autoparc': '1',
    if (originCountryId != null) 'origin_country_id': originCountryId,
    if (city != null) 'city': city,
    if (locationId != null) 'location_id': locationId,
    // L'API n'applique ce filtre que lorsqu'il est vrai (request->boolean),
    // d'où l'absence de cas « non dédouané ».
    if (customsCleared == true) 'customs_cleared': '1',
    if (deal == true) 'deal': '1',
    // Celui-ci a deux valeurs utiles, contrairement au dédouanement :
    // l'API filtre sur `filled()`, donc 'unregistered' est un filtre à part
    // entière et pas seulement l'absence de 'registered'.
    if (registrationStatus != null) 'registration_status': registrationStatus,
    // 'availability' n'est pas un filtre direct dans l'API — on utilise available_for_rent
    if (availability == 'rent') 'available_for_rent': '1',
    if (availability == 'sale') 'availability': 'sale',
  };

  Future<Vehicle> getVehicle(int id) async {
    final json = await _client.get('${Endpoints.catalogVehicles}/$id');
    return Vehicle.fromJson(json['data'] as Map<String, dynamic>);
  }

  // ── Accessoires ──────────────────────────────────────────────────

  Future<PaginatedResponse<Accessory>> getAccessories({
    bool forStaff = false,
    int page = 1,
    int perPage = 20,
    String? search,
    String?
    category, // 'esthetique' | 'confort' | 'securite' | 'multimedia' | 'utilitaire'
    String? manufacturerId,
    double? priceMax,
    int? vehicleModelId, // filtre compatibilité
    String? city,
    int? locationId,
    bool inactiveOnly = false,
    bool withoutFitments = false,
  }) async {
    final params = <String, dynamic>{
      'page': page,
      'per_page': perPage,
      if (search != null && search.isNotEmpty) 'q': search,
      if (category != null) 'category': category,
      if (manufacturerId != null) 'manufacturer_id': manufacturerId,
      if (priceMax != null) 'price_max': priceMax.toInt(),
      if (vehicleModelId != null) 'vehicle_model_id': vehicleModelId,
      if (city != null) 'city': city,
      if (locationId != null) 'location_id': locationId,
      // `inactive_only` n'est honore que par la route du personnel.
      // `active_only=0` evite qu'un serveur encore ancien ne les masque
      // par defaut ; le filtre `isActive` cote liste reste une securite.
      if (inactiveOnly) 'active_only': 0,
      if (inactiveOnly) 'inactive_only': 1,
      if (forStaff && withoutFitments) 'without_fitments': 1,
    };

    // Le catalogue public masque les indisponibles ; le personnel doit
    // pouvoir les retrouver pour les remettre en vente. L’API protège
    // cette route avec auth:sanctum et le rôle staff.
    final json = await _client.get(
      forStaff ? Endpoints.staffAccessories : Endpoints.catalogAccessories,
      params: params,
    );
    return PaginatedResponse.fromJson(json, Accessory.fromJson);
  }

  Future<Accessory> getAccessory(int id, {bool forStaff = false}) async {
    final json = await _client.get(
      forStaff
          ? Endpoints.staffAccessoryDetail(id)
          : Endpoints.accessoryDetail(id),
    );
    return Accessory.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<Part> getPart(int id, {bool forStaff = false}) async {
    final json = await _client.get(
      forStaff ? Endpoints.staffPartDetail(id) : Endpoints.partDetail(id),
    );
    return Part.fromJson(json['data'] as Map<String, dynamic>);
  }

  // ── Référentiels (pour les formulaires staff) ─────────────────────

  /// Arbre des catégories de pièces.
  /// Priorité : cache SQLite local (TTL 24 h) → appel API si expiré.
  ///
  /// La barre de filtres de la page « Pièces » en dépend : sans cache, l'arbre
  /// complet (89 lignes, 4,5 Ko) était rappelé à chaque ouverture de la page.
  Future<List<PartCategory>> getPartCategories() async {
    final cached = await _cache.loadRawPartCategories();
    if (cached != null) return _parseCategories(cached);

    final list = await _client.getList(Endpoints.catalogPartCategories);
    await _cache.savePartCategories(list);

    return _parseCategories(list);
  }

  /// Les seules catégories qui mènent à une pièce, et leurs ancêtres.
  ///
  /// Délibérément hors cache, contrairement à l'arbre complet. L'arbre ne
  /// change pratiquement jamais et se garde 24 h sans dommage ; l'occupation,
  /// elle, suit le stock. Mise en cache, elle mentirait une journée entière :
  /// une catégorie fraîchement remplie n'aurait pas de pastille, et la pastille
  /// d'une catégorie vidée resterait proposée. Le cache ne se vide qu'à la main,
  /// par « Rafraîchir le catalogue », et seul le personnel y a accès.
  ///
  /// Le coût est négligeable : l'arbre élagué du catalogue actuel tient en
  /// trois lignes.
  Future<List<PartCategory>> getPartCategoriesNonVides() async {
    final list = await _client.getList(
      Endpoints.catalogPartCategories,
      params: const {'non_empty': 1},
    );

    return _parseCategories(list);
  }

  /// Les valeurs de catégorie d'accessoire qui portent au moins un article.
  ///
  /// Le serveur ne rend que des valeurs : libellés et icônes restent côté
  /// application, qui les a en dur et que l'API ne peut pas fournir.
  Future<Set<String>> getAccessoryCategoriesOccupees() async {
    final list = await _client.getList(Endpoints.catalogAccessoryCategories);

    return list.map((e) => e as String).toSet();
  }

  List<PartCategory> _parseCategories(List<dynamic> list) => list
      .map((e) => PartCategory.fromJson(e as Map<String, dynamic>))
      .toList();

  Future<List<Manufacturer>> getManufacturers() async {
    final list = await _client.getList(Endpoints.catalogManufacturers);
    return list
        .map((e) => Manufacturer.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  // ── Création (staff) ─────────────────────────────────────────────

  Future<Part> createPart(Map<String, dynamic> data) async {
    final json = await _client.post(Endpoints.staffParts, data: data);
    return Part.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<Part> updatePart(int id, Map<String, dynamic> data) async {
    final json = await _client.put(Endpoints.staffPartDetail(id), data: data);
    return Part.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<void> deletePart(int id) async {
    await _client.delete(Endpoints.staffPartDetail(id));
  }

  Future<Accessory> createAccessory(Map<String, dynamic> data) async {
    final json = await _client.post(Endpoints.staffAccessories, data: data);
    return Accessory.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<Accessory> updateAccessory(int id, Map<String, dynamic> data) async {
    final json = await _client.put(
      Endpoints.staffAccessoryDetail(id),
      data: data,
    );
    return Accessory.fromJson(json['data'] as Map<String, dynamic>);
  }

  Future<void> deleteAccessory(int id) async {
    await _client.delete(Endpoints.staffAccessoryDetail(id));
  }

  /// Bascule la disponibilité d'une pièce (staff).
  Future<bool> togglePartAvailability(int id) async {
    final json = await _client.patch(Endpoints.partAvailability(id));
    return json['is_available'] as bool;
  }

  /// Bascule la disponibilité d'un accessoire (staff).
  Future<bool> toggleAccessoryAvailability(int id) async {
    final json = await _client.patch(Endpoints.accessoryAvailability(id));
    return json['is_available'] as bool;
  }

  // ── Pièces détachées ─────────────────────────────────────────────

  Future<PaginatedResponse<Part>> getParts({
    bool forStaff = false,
    int page = 1,
    int perPage = 20,
    String? search,
    String? oem,
    int? categoryId,
    String? type,
    String? condition,
    bool inStockOnly = false,
    double? priceMax,
    // Recherche par critères véhicule
    int? vehicleModelId,
    int? year,
    String? city, // filtre par ville
    int? locationId, // filtre par agence précise
    bool inactiveOnly = false,
    bool withoutFitments = false,
  }) async {
    final params = <String, dynamic>{
      'page': page,
      'per_page': perPage,
      if (search != null && search.isNotEmpty) 'q': search,
      if (oem != null) 'oem': oem,
      if (categoryId != null) 'category_id': categoryId,
      if (type != null) 'type': type,
      if (condition != null) 'condition': condition,
      if (inStockOnly) 'in_stock': '1',
      if (priceMax != null) 'price_max': priceMax.toInt(),
      if (vehicleModelId != null) 'vehicle_model_id': vehicleModelId,
      if (year != null) 'year': year,
      if (city != null) 'city': city,
      if (locationId != null) 'location_id': locationId,
      // Voir getAccessories : inactive_only est reserve au personnel, et
      // active_only=0 evite qu'un serveur encore ancien ne masque la fiche.
      if (inactiveOnly) 'active_only': 0,
      if (inactiveOnly) 'inactive_only': 1,
      if (forStaff && withoutFitments) 'without_fitments': 1,
    };

    // Si on cherche par critères véhicule, on utilise la route compatible-parts.
    // Le personnel passe par /parts, authentifiee, pour voir les inactives.
    final path = vehicleModelId != null
        ? Endpoints.compatibleParts
        : (forStaff ? Endpoints.staffParts : Endpoints.catalogParts);

    final json = await _client.get(path, params: params);
    return PaginatedResponse.fromJson(json, Part.fromJson);
  }

  /// Les pièces du catalogue pour UN véhicule du garage, verdict à l'appui.
  ///
  /// Même route que la recherche par modèle, mais avec tous les critères du
  /// véhicule ([vehicleCriteria] : année, finition, moteur, code moteur…) et
  /// `include_candidates=1`. Sans eux, le serveur ne retient que les
  /// compatibilités CONFIRMÉES et valables pour toutes les années et tous les
  /// moteurs du modèle : il n'en reste presque aucune, et la liste filtrée
  /// « compatible avec mon véhicule » est vide.
  ///
  /// Chaque pièce porte son verdict (`Part.verdict`) : une pièce « à confirmer »
  /// n'est jamais présentée comme confirmée.
  Future<PaginatedResponse<Part>> getPartsForGarageVehicle({
    required int vehicleModelId,
    required Map<String, dynamic> vehicleCriteria,
    int page = 1,
    int perPage = 20,
    String? search,
    String? oem,
    int? categoryId,
    bool inStockOnly = false,
    String? city,
    int? locationId,
  }) async {
    final json = await _client.get(
      Endpoints.compatibleParts,
      params: {
        'page': page,
        'per_page': perPage,
        if (search != null && search.isNotEmpty) 'q': search,
        if (oem != null) 'oem': oem,
        if (categoryId != null) 'category_id': categoryId,
        if (inStockOnly) 'in_stock': '1',
        if (city != null) 'city': city,
        if (locationId != null) 'location_id': locationId,
        ...vehicleCriteria,
        'vehicle_model_id': vehicleModelId,
        'include_candidates': 1,
      },
    );
    return PaginatedResponse.fromJson(json, Part.fromJson);
  }
}
