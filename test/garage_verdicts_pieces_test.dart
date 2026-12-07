import 'package:auto/core/api/api_client.dart';
import 'package:auto/core/local/catalog_local_cache.dart';
import 'package:auto/features/auth/presentation/providers/auth_provider.dart';
import 'package:auto/features/catalog/data/catalog_repository.dart';
import 'package:auto/features/catalog/data/models/part.dart';
import 'package:auto/features/catalog/presentation/providers/catalog_providers.dart';
import 'package:auto/features/catalog/presentation/pages/part_detail_page.dart';
import 'package:auto/features/garage/data/garage_repository.dart';
import 'package:auto/features/garage/data/models/compatibility_verdict.dart';
import 'package:auto/features/garage/data/models/garage_compatibility.dart';
import 'package:auto/features/garage/data/models/owned_vehicle.dart';
import 'package:auto/features/garage/presentation/pages/compatible_parts_page.dart';
import 'package:auto/features/garage/presentation/widgets/engine_details.dart';
import 'package:auto/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/langues.dart';

/// Pourquoi les pièces ne s'affichaient pas pour un véhicule du garage, et
/// pourquoi l'application réclamait une motorisation déjà saisie.
///
/// ── LE CONSTAT, MESURÉ SUR UNE COPIE DE LA PRODUCTION ──────────────────────
///
/// Les sept véhicules du garage ont un type de moteur (essence). Pourtant la
/// liste « pièces compatibles » revenait VIDE pour les sept :
///
///  - le serveur ne rend par défaut que les pièces CONFIRMÉES (ligne déclarée,
///    documentée, tous les critères connus) ; toutes les pièces de rechange du
///    catalogue sont « à confirmer », faute de source du constructeur ;
///  - l'application n'envoyait jamais `include_candidates=1` ;
///  - elle ne lisait que `compatible` et `compatibility_ready`, vrais pour
///    « confirmé » seulement : « à confirmer », « exclu » et « inconnu »
///    tombaient dans la même case, « Renseignez la motorisation ».
///
/// Pour une Mazda3 BM 2014, la raison réelle était `missing_criteria:
/// ['evidence']` : aucun champ à saisir, une source à trouver côté catalogue.

Map<String, dynamic> _verdict(
  String status, {
  List<String> manque = const [],
  List<String> exclus = const [],
}) => {
  'status': status,
  'compatible': status == 'confirmed',
  'compatibility_ready': status == 'confirmed',
  'missing_criteria': manque,
  'excluded_criteria': exclus,
  'reason': 'x',
};

Map<String, dynamic> _pieceJson(int id, {Map<String, dynamic>? verdict}) => {
  'id': id,
  'sku': 'REF-$id',
  'name': 'Pièce $id',
  'condition': 'new',
  'type': 'aftermarket',
  'pricing': {
    'selling_price': '1000.00',
    'currency': 'XOF',
    'vat_rate': '0.00',
    'price_including_vat': '1000.00',
  },
  'stock': {'is_available': true, 'quantity': 3},
  'is_active': true,
  if (verdict != null) 'compatibility_assessment': verdict,
};

const _mazda = OwnedVehicle(
  id: 3,
  designation: 'Mazda Mazda 3',
  brandId: 1,
  vehicleModelId: 1570,
  engineTypeId: 1,
  year: 2014,
  identity: OwnedVehicleIdentity(brand: 'Mazda', model: 'Mazda 3'),
  compatibilityReady: false,
  engineDataProvided: true,
);

class _Auth extends StateNotifier<AuthState> implements AuthNotifier {
  _Auth(super.state);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DepotGarage extends GarageRepository {
  _DepotGarage(this.pieces) : super(ApiClient());
  final List<Part> pieces;
  final demandes = <({int id, bool candidats})>[];

  @override
  Future<List<OwnedVehicle>> getVehicles() async => [_mazda];

  @override
  Future<List<Part>> compatibleParts(
    int ownedVehicleId, {
    int? categoryId,
    bool includeCandidates = false,
  }) async {
    demandes.add((id: ownedVehicleId, candidats: includeCandidates));
    // Comme le serveur : sans `include_candidates`, seules les confirmées.
    return includeCandidates
        ? pieces
        : pieces
              .where((p) => p.verdict?.status == VerdictStatus.confirmed)
              .toList();
  }
}

class _ClientEspion extends ApiClient {
  final appels = <({String chemin, Map<String, dynamic>? params})>[];

  @override
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? params,
  }) async {
    appels.add((chemin: path, params: params));
    return const {
      'data': [],
      'meta': {'current_page': 1, 'last_page': 1, 'total': 0, 'per_page': 20},
      'links': {'next': null},
    };
  }
}

void main() {
  group('Le verdict du serveur est lu', () {
    test('les quatre statuts, et ce qui manque', () {
      final v = CompatibilityVerdict.fromJson(
        _verdict('candidate', manque: ['engine_code', 'evidence']),
      )!;

      expect(v.status, VerdictStatus.candidate);
      expect(v.missingVehicleCriteria, ['engine_code']);
      expect(v.needsEvidence, isTrue);
      expect(v.needsEngineInfo, isTrue);

      expect(
        CompatibilityVerdict.fromJson(
          _verdict('excluded', exclus: ['year']),
        )!.excludedCriteria,
        ['year'],
      );
      expect(
        CompatibilityVerdict.fromJson(_verdict('unknown'))!.status,
        VerdictStatus.unknown,
      );
    });

    test('un statut inconnu ou absent ne donne aucun verdict', () {
      // L'appelant retombe alors sur les anciens booléens : on n'invente pas.
      expect(CompatibilityVerdict.fromJson(null), isNull);
      expect(CompatibilityVerdict.fromJson({'status': 'autre'}), isNull);
      expect(CompatibilityVerdict.fromJson({'compatible': true}), isNull);
    });

    test('la preuve seule ne demande rien au propriétaire', () {
      final v = CompatibilityVerdict.fromJson(
        _verdict('candidate', manque: ['evidence']),
      )!;

      expect(v.missingVehicleCriteria, isEmpty);
      expect(v.needsEngineInfo, isFalse);
    });

    test('une pièce porte son verdict, et sans clé il reste nul', () {
      final avec = Part.fromJson(_pieceJson(1, verdict: _verdict('candidate')));
      final sans = Part.fromJson(_pieceJson(2));

      expect(avec.verdict?.status, VerdictStatus.candidate);
      expect(sans.verdict, isNull);
    });

    test('la compatibilité d\'une pièce avec un véhicule porte le verdict', () {
      final c = GarageCompatibility.fromJson({
        'vehicle_id': 3,
        'display_name': 'Mazda 3',
        'year': 2014,
        ..._verdict('candidate', manque: ['evidence']),
      });

      expect(c.verdict?.needsEvidence, isTrue);
      expect(c.compatible, isFalse);
      expect(c.compatibilityReady, isFalse);
    });
  });

  group('La fiche d\'une pièce nomme la vraie cause', () {
    Future<void> afficher(
      WidgetTester tester,
      Map<String, dynamic> verdict,
      Locale locale,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ListView(
              children: [
                CompatibilityTile(
                  item: GarageCompatibility.fromJson({
                    'vehicle_id': 3,
                    'display_name': 'Mazda 3',
                    'year': 2014,
                    ...verdict,
                  }),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
    }

    for (final langue in langues.entries) {
      testWidgets(
        '${langue.key} : à confirmer faute de source, aucune motorisation '
        'réclamée',
        (tester) async {
          final t = await chargerTextes(langue.value);
          await afficher(
            tester,
            _verdict('candidate', manque: ['evidence']),
            langue.value,
          );

          expect(find.text(t.catalogFitmentUnsure), findsOneWidget);
          expect(
            find.text(t.catalogFitmentCandidateEvidenceDetail),
            findsOneWidget,
          );
          // C'est le défaut signalé : l'ancien texte réclamait la motorisation.
          expect(find.text(t.catalogFitmentUnknownDetail), findsNothing);
          expect(find.text(t.catalogFitmentUnsureDetail), findsNothing);
          expect(find.byIcon(Icons.check_circle), findsNothing);
        },
      );

      testWidgets('${langue.key} : un critère manque, on le nomme', (
        tester,
      ) async {
        final t = await chargerTextes(langue.value);
        await afficher(
          tester,
          _verdict('candidate', manque: ['engine_code']),
          langue.value,
        );

        expect(
          find.text(
            t.catalogFitmentCandidateMissingDetail(t.garageCriterionEngineCode),
          ),
          findsOneWidget,
        );
        expect(
          find.text(t.catalogFitmentCandidateEvidenceDetail),
          findsNothing,
        );
      });

      testWidgets('${langue.key} : exclu, avec le critère', (tester) async {
        final t = await chargerTextes(langue.value);
        await afficher(
          tester,
          _verdict('excluded', exclus: ['year']),
          langue.value,
        );

        expect(find.text(t.catalogFitmentNo), findsOneWidget);
        expect(
          find.text(t.catalogFitmentExcludedDetail(t.garageCriterionYear)),
          findsOneWidget,
        );
        expect(find.text(t.catalogFitmentUnknownDetail), findsNothing);
      });

      testWidgets('${langue.key} : inconnu, le catalogue ne sait pas', (
        tester,
      ) async {
        final t = await chargerTextes(langue.value);
        await afficher(tester, _verdict('unknown'), langue.value);

        expect(find.text(t.catalogFitmentUnknown), findsOneWidget);
        expect(find.text(t.catalogFitmentNoDataDetail), findsOneWidget);
        expect(find.text(t.catalogFitmentUnknownDetail), findsNothing);
      });

      testWidgets('${langue.key} : confirmé, une coche', (tester) async {
        final t = await chargerTextes(langue.value);
        await afficher(tester, _verdict('confirmed'), langue.value);

        expect(find.text(t.catalogFitmentYes), findsOneWidget);
        expect(find.byIcon(Icons.check_circle), findsOneWidget);
      });
    }
  });

  group('La liste des pièces du véhicule', () {
    Future<_DepotGarage> monter(
      WidgetTester tester,
      List<Part> pieces, {
      OwnedVehicle vehicule = _mazda,
    }) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final depot = _DepotGarage(pieces);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(
              (_) => _Auth(const AuthState(type: AuthType.client)),
            ),
            garageRepositoryProvider.overrideWithValue(depot),
          ],
          child: MaterialApp(
            locale: localeFr,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: CompatiblePartsPage(
              ownedVehicleId: vehicule.id,
              vehicle: vehicule,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return depot;
    }

    testWidgets('demande les pièces à confirmer, sans quoi la liste est vide', (
      tester,
    ) async {
      final depot = await monter(tester, [
        Part.fromJson(
          _pieceJson(1, verdict: _verdict('candidate', manque: ['evidence'])),
        ),
      ]);

      expect(depot.demandes, isNotEmpty);
      expect(depot.demandes.every((d) => d.candidats), isTrue);
      // La pièce s'affiche, avec son verdict.
      expect(find.text('Pièce 1'), findsOneWidget);
      expect(find.byKey(const Key('part-verdict-1')), findsOneWidget);
      final t = await chargerTextes(localeFr);
      expect(find.text(t.catalogFitmentUnsure), findsOneWidget);
    });

    testWidgets('une pièce à confirmer n\'est jamais présentée confirmée', (
      tester,
    ) async {
      await monter(tester, [
        Part.fromJson(
          _pieceJson(1, verdict: _verdict('candidate', manque: ['evidence'])),
        ),
      ]);
      final t = await chargerTextes(localeFr);

      expect(find.text(t.catalogFitmentYes), findsNothing);
      // La coche verte du stock existe sur chaque ligne ; celle du verdict, non.
      expect(
        find.descendant(
          of: find.byKey(const Key('part-verdict-1')),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsNothing,
      );
      // Et la liste le dit, une fois, en tête.
      expect(find.text(t.garagePartsCandidatesNotice), findsOneWidget);
    });

    testWidgets('une pièce confirmée garde sa coche, sans avertissement', (
      tester,
    ) async {
      await monter(tester, [
        Part.fromJson(_pieceJson(1, verdict: _verdict('confirmed'))),
        Part.fromJson(
          _pieceJson(2, verdict: _verdict('candidate', manque: ['evidence'])),
        ),
      ]);
      final t = await chargerTextes(localeFr);

      expect(find.text(t.catalogFitmentYes), findsOneWidget);
      expect(find.text(t.garagePartsCandidatesNotice), findsNothing);
    });

    testWidgets('une pièce que le serveur juge exclue est écartée', (
      tester,
    ) async {
      await monter(tester, [
        Part.fromJson(_pieceJson(1, verdict: _verdict('excluded'))),
        Part.fromJson(
          _pieceJson(2, verdict: _verdict('candidate', manque: ['evidence'])),
        ),
      ]);

      expect(find.text('Pièce 1'), findsNothing);
      expect(find.text('Pièce 2'), findsOneWidget);
    });

    testWidgets(
      'sans code moteur, le bandeau ouvre la saisie au lieu de réclamer la '
      'motorisation',
      (tester) async {
        await monter(tester, [Part.fromJson(_pieceJson(1))]);
        final t = await chargerTextes(localeFr);

        expect(find.text(t.garageMatchingPartsLimitedCode), findsOneWidget);
        await tester.tap(
          find.byKey(const Key('compatible-parts-engine-banner')),
        );
        await tester.pumpAndSettle();

        // La saisie du moteur, avec son champ de code.
        expect(find.byKey(const ValueKey('engine-code')), findsOneWidget);
      },
    );
  });

  group('Les critères du véhicule envoyés au catalogue', () {
    test('seules les valeurs explicites partent', () {
      expect(_mazda.fitmentCriteria, {'year': 2014, 'engine_type_id': 1});
    });

    test('un code moteur d\'un seul caractère n\'est pas envoyé', () {
      // Reliquat d'un ancien décodage de numéro de série : « E », « K », « 7 »
      // sont en base pour quatre véhicules du garage.
      final v = OwnedVehicle(
        id: 4,
        designation: 'Mazda CX-5',
        brandId: 1,
        vehicleModelId: 153,
        engineTypeId: 1,
        engineCode: 'E',
        year: 2014,
        identity: const OwnedVehicleIdentity(brand: 'Mazda', model: 'CX-5'),
        compatibilityReady: false,
      );

      expect(v.fitmentCriteria.containsKey('engine_code'), isFalse);
    });

    test('un vrai code moteur est envoyé en majuscules', () {
      final v = OwnedVehicle(
        id: 5,
        designation: 'Toyota Corolla',
        brandId: 1,
        vehicleModelId: 2,
        engineCode: ' 2zr-fe ',
        trimId: 8,
        year: 2014,
        identity: const OwnedVehicleIdentity(brand: 'Toyota', model: 'Corolla'),
        compatibilityReady: true,
      );

      expect(v.fitmentCriteria['engine_code'], '2ZR-FE');
      expect(v.fitmentCriteria['trim_id'], 8);
    });

    test('la liste du garage demande les pièces à confirmer', () async {
      final espion = _ClientEspion();
      await GarageRepository(
        espion,
      ).compatibleParts(3, includeCandidates: true);
      expect(espion.appels.single.params?['include_candidates'], 1);

      final sans = _ClientEspion();
      await GarageRepository(sans).compatibleParts(3);
      expect(
        sans.appels.single.params?.containsKey('include_candidates'),
        isFalse,
        reason:
            'Les pastilles de la liste du catalogue restent sur les pièces '
            'confirmées : une coche verte affirme.',
      );
    });

    test(
      'le filtre « compatible » porte le véhicule, pas le seul modèle',
      () async {
        final espion = _ClientEspion();
        await CatalogRepository(
          espion,
          CatalogLocalCache(),
        ).getPartsForGarageVehicle(
          vehicleModelId: 1570,
          vehicleCriteria: _mazda.fitmentCriteria,
          search: 'filtre',
        );

        final params = espion.appels.single.params!;
        expect(params['vehicle_model_id'], 1570);
        expect(params['year'], 2014);
        expect(params['engine_type_id'], 1);
        expect(params['include_candidates'], 1);
        expect(params['q'], 'filtre');
      },
    );
  });

  group('Le filtre « compatible » de la liste des pièces', () {
    test('cherche avec le véhicule et les pièces à confirmer', () async {
      final espion = _ClientEspion();
      final conteneur = ProviderContainer(
        overrides: [
          authProvider.overrideWith(
            (_) => _Auth(const AuthState(type: AuthType.client)),
          ),
          catalogRepositoryProvider.overrideWithValue(
            CatalogRepository(espion, CatalogLocalCache()),
          ),
        ],
      );
      addTearDown(conteneur.dispose);

      conteneur.read(partFilterProvider.notifier).state = const PartFilter()
          .copyWith(vehicleModelId: 1570, garageVehicle: _mazda);
      conteneur.listen(partListProvider, (_, __) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final params = espion.appels.single.params!;
      expect(espion.appels.single.chemin, '/catalog/compatible-parts');
      expect(params['vehicle_model_id'], 1570);
      expect(params['year'], 2014);
      expect(params['engine_type_id'], 1);
      expect(params['include_candidates'], 1);
    });

    test(
      'sans véhicule du garage, la recherche reste celle du catalogue',
      () async {
        final espion = _ClientEspion();
        final conteneur = ProviderContainer(
          overrides: [
            authProvider.overrideWith(
              (_) => _Auth(const AuthState(type: AuthType.client)),
            ),
            catalogRepositoryProvider.overrideWithValue(
              CatalogRepository(espion, CatalogLocalCache()),
            ),
          ],
        );
        addTearDown(conteneur.dispose);

        conteneur.listen(partListProvider, (_, __) {});
        await Future<void>.delayed(const Duration(milliseconds: 50));

        final params = espion.appels.single.params!;
        expect(params.containsKey('include_candidates'), isFalse);
        expect(params.containsKey('vehicle_model_id'), isFalse);
      },
    );

    test('effacer le filtre efface aussi le véhicule', () {
      final filtre = const PartFilter()
          .copyWith(vehicleModelId: 1570, garageVehicle: _mazda)
          .copyWith(clearVehicleModel: true);

      expect(filtre.vehicleModelId, isNull);
      expect(filtre.garageVehicle, isNull);
    });
  });

  group('Le champ code moteur', () {
    testWidgets('un caractère isolé est signalé comme reliquat', (
      tester,
    ) async {
      final controleur = EngineDetailsController()..code.text = 'E';
      await tester.pumpWidget(
        MaterialApp(
          locale: localeFr,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: EngineDetailsFields(controller: controleur),
            ),
          ),
        ),
      );
      await tester.pump();
      final t = await chargerTextes(localeFr);

      expect(find.text(t.garageEngineCodeLegacyHint('E')), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('engine-code')),
        'PE-VPS',
      );
      await tester.pump();
      expect(find.text(t.garageEngineCodeLegacyHint('E')), findsNothing);
      expect(find.text(t.garageEngineCodeLegacyHint('P')), findsNothing);
    });

    test('le volet du moteur s\'ouvre quand le code manque', () {
      expect(codeMoteurAProposer(_mazda), isTrue);
      expect(codeMoteurAProposer(null), isFalse);
    });
  });
}
