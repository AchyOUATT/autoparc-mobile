import 'dart:convert';
import 'dart:io';

import 'package:auto/core/theme/app_theme.dart';
import 'package:auto/core/widgets/product_gallery.dart';
import 'package:auto/features/auth/presentation/providers/auth_provider.dart';
import 'package:auto/features/catalog/data/catalog_repository.dart';
import 'package:auto/features/catalog/data/models/part.dart';
import 'package:auto/features/catalog/presentation/pages/part_detail_page.dart';
import 'package:auto/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/langues.dart';
import 'support/polices.dart';

/// Le titre de la fiche d'une pièce ne doit jamais être dessiné sur la photo.
///
/// Signalé le 08/12 : « La description de l'article se lit difficilement ». Le
/// titre, posé dans le `FlexibleSpaceBar` du `SliverAppBar`, était agrandi
/// 1,5 fois à l'état déplié et remontait sur le bas de la photo. Sur une photo
/// de produit à fond blanc — le cas courant —, la première ligne devenait
/// blanche sur blanc, et les points du carrousel la traversaient.
///
///   CAPTURES=1 CAPTURE_PREFIX=avant flutter test test/fiche_titre_lisibilite_test.dart
final bool ecrireCaptures = Platform.environment['CAPTURES'] == '1';
final String prefixe = Platform.environment['CAPTURE_PREFIX'] ?? 'apres';
const String dossierCaptures = '/workspace/fiche-titre';

const String titreLong =
    'Capteur de vilebrequin (CKP / PMH) compatible Mazda PE01-18-221';
const String titreTresLong =
    'Capteur de position de vilebrequin (CKP / PMH) compatible Mazda 3 BM, '
    'Mazda 6 GJ et CX-5 KE PE01-18-221';

/// Photo de produit sur fond blanc, avec un capteur noir au centre — comme la
/// capture du signalement. Intégrée ici pour que le banc ne dépende d'aucun
/// fichier extérieur sur la CI.
final Uint8List _photo = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAlgAAAGQCAIAAAD9V4nPAAAHTklEQVR4nO3bMVLbUBRAUZGhp2cH3v9ivAN6VqAUZhKPQY4sRGTrntMnvP8K3XnM8DSO4wAAVb+2HgAAtiSEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpQghAmhACkCaEAKQJIQBpz1sPAI/h9fV16xGWeHt723oEuHcuQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIE0IAUgTQgDShBCANCEEIO156wEg4eXlZdk/fH9/X3cS4IIQwvoWZ2/OfyWNsC4hhHWsGL/5P0gU4fuEEJb7b/GbM4AowjJCCDfbvH9f+jOVIsJNhBBucJ8JvHAaUg5hpqdxHLeeAe7d4XDYeoTljsfj1iPAXRNCuOahE3hODmGKP6iHSbup4LCvt8C6XITwhR1nw2kIF1yEcGnHFRz2/jpYwEUIf6Ui4TSEExchfEhVcOi9F6YIIQxDtQrNV8MFIYR0D8pvhxMhpE4JbIA4ISRNA07sgTIhpMvX/5xtkCWERPnuf2YnNAkhRb74U2yGICEEIE0IyXH0XGc/1AghAGlCSItzZw5bIkUIAUgTQgDShJAQv/Gbz67oEEIA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFIE0JCjsfj1iM8DLuiQwgBSBNCANKEkBa/8ZvDlkgRQgDShJAc58519kONEAKQJoQUOXqm2AxBQkiUL/5ndkKTENLlu3/ONsgSQtJ8/U/sgTIhpE4DbIA4IYR0CcpvhxMhhGGo9qD5argghPChVoXae2HK0ziOW88A9+VwOGw9ws+SQDjnIoRL++7Evl8HC7gIYdLOTkMJhC+5CGHSnsqxp7fAulyE8G8PfRpKIFwnhHCDByqi/sFMQgg3u/McSiDcRAhhubsqov7BMkII69gkiuIH3yeEsL4fjaL4wbqEEP6HxWmUPfhpQghAmj+oByBNCAFIE0IA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFIE0IA0oQQgDQhBCBNCAFI+w1RR7rUt1eV9wAAAABJRU5ErkJggg==',
);
late final HttpServer _serveur;
String get _base => 'http://127.0.0.1:${_serveur.port}';

class _VraiReseau extends HttpOverrides {}

class _DepotMuet implements CatalogRepository {
  @override
  Object? noSuchMethod(Invocation invocation) => null;
}

class _FauxAuth extends StateNotifier<AuthState> implements AuthNotifier {
  _FauxAuth() : super(const AuthState(type: AuthType.client));
  @override
  Object? noSuchMethod(Invocation invocation) => null;
}

Part _piece(String nom) => Part(
  id: 221,
  sku: 'PE01-18-221',
  name: nom,
  type: 'aftermarket',
  condition: 'new',
  categoryId: 4,
  categoryName: 'Capteurs',
  pricing: const PartPricing(
    sellingPrice: 20000,
    currency: 'XOF',
    vatRate: 0,
    priceIncludingVat: 20000,
  ),
  stock: const PartStock(
    isAvailable: true,
    quantity: 3,
    alertThreshold: 0,
    isLow: false,
  ),
  isActive: true,
  coverUrl: '$_base/1.png',
  photoUrls: ['$_base/1.png', '$_base/2.png', '$_base/3.png'],
);

Widget _ecran(String nom, Brightness luminosite, double echelle) =>
    ProviderScope(
      overrides: [
        authProvider.overrideWith((_) => _FauxAuth()),
        catalogRepositoryProvider.overrideWithValue(_DepotMuet()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: localeFr,
        theme: themeAutoParc(luminosite),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(echelle)),
          child: child!,
        ),
        home: PartDetailPage(partId: 221, initialPart: _piece(nom)),
      ),
    );

Future<void> _poser(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

/// Les points de position du carrousel : des pastilles de 6 points de haut.
Finder _pointsDuCarrousel() => find.descendant(
  of: find.byType(ProductGallery),
  matching: find.byWidgetPredicate(
    (w) =>
        w is AnimatedContainer &&
        w.constraints?.maxHeight == 6 &&
        w.constraints?.minHeight == 6,
  ),
);

void _verifierTitreSousLaPhoto(WidgetTester tester, String titre, String nom) {
  final galerie = tester.getRect(find.byType(ProductGallery));
  final titreFinder = find.text(titre);
  expect(
    titreFinder,
    findsOneWidget,
    reason: 'Le nom de la pièce doit apparaître une seule fois ($nom).',
  );
  final r = tester.getRect(titreFinder);

  expect(
    r.top >= galerie.bottom - 0.5,
    isTrue,
    reason: 'Le titre ($r) chevauche la galerie ($galerie) dans le cas $nom.',
  );

  final points = _pointsDuCarrousel();
  expect(points, findsNWidgets(3), reason: 'Trois photos, trois points.');
  for (final e in points.evaluate()) {
    final p = tester.getRect(find.byWidget(e.widget));
    expect(
      p.bottom <= r.top + 0.5,
      isTrue,
      reason: 'Un point du carrousel ($p) chevauche le titre ($r) ($nom).',
    );
  }

  // Le titre n'est plus tronqué : il prend autant de lignes qu'il faut.
  final paragraphe = tester.renderObject<RenderParagraph>(titreFinder);
  expect(
    paragraphe.didExceedMaxLines,
    isFalse,
    reason: 'Le titre est tronqué dans le cas $nom.',
  );
}

void main() {
  setUpAll(() async {
    await chargerPolices(exigerRoboto: false);
    // Le SKU est en `monospace`, police que le banc ne charge pas : sans elle,
    // la référence s'affiche comme un rectangle plein.
    final mono = File('/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf');
    if (mono.existsSync()) {
      final octets = mono.readAsBytesSync();
      await (FontLoader(
        'monospace',
      )..addFont(Future.value(ByteData.sublistView(octets)))).load();
    }
    // Un vrai petit serveur local : `flutter_cache_manager` passe par
    // `package:http`, et un faux `HttpClient` incomplet levait
    // « followRedirects= ». Ici la photo blanche est servie pour de vrai.
    _serveur = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _serveur.listen((req) {
      req.response.headers.contentType = ContentType('image', 'png');
      req.response.add(_photo);
      req.response.close();
    });
    // Le cache disque de cached_network_image passe par path_provider et
    // sqflite : on leur donne un dossier temporaire et une base en mémoire.
    final tmp = Directory.systemTemp.createTempSync('fiche-titre').path;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => tmp,
    );
  });

  tearDownAll(() => _serveur.close(force: true));

  const cas = <(String, Size, double, Brightness, String)>[
    ('461-sombre', Size(461, 1000), 1.0, Brightness.dark, titreLong),
    ('360-sombre', Size(360, 800), 1.0, Brightness.dark, titreLong),
    ('360-clair', Size(360, 800), 1.0, Brightness.light, titreLong),
    ('360-sombre-x1.3', Size(360, 800), 1.3, Brightness.dark, titreLong),
    ('360-clair-x1.3', Size(360, 800), 1.3, Brightness.light, titreLong),
    ('360-sombre-3lignes', Size(360, 800), 1.3, Brightness.dark, titreTresLong),
  ];

  for (final (nom, taille, echelle, luminosite, titre) in cas) {
    testWidgets('titre sous la photo — $nom', (tester) async {
      tester.view.physicalSize = taille;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final fauxOverrides = HttpOverrides.current;
      HttpOverrides.global = _VraiReseau();
      addTearDown(() => HttpOverrides.global = fauxOverrides);
      await tester.runAsync(() async {
        await tester.pumpWidget(_ecran(titre, luminosite, echelle));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await _poser(tester);

      if (ecrireCaptures) {
        // Plusieurs images successives : le fondu d'apparition de la photo
        // (150 ms) ne démarre qu'une fois l'image décodée, sur une frame
        // ultérieure. Une seule attente laissait la photo à mi-fondu, grise.
        for (var i = 0; i < 4; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 200)),
          );
          await _poser(tester);
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('../build/fiche-titre/$prefixe-$nom.png'),
        );
        final src = File('build/fiche-titre/$prefixe-$nom.png');
        if (src.existsSync()) {
          Directory(dossierCaptures).createSync(recursive: true);
          src.copySync('$dossierCaptures/$prefixe-$nom.png');
        }
      }

      // Laisse le temps au décodage de la photo d'aboutir avant la capture.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await _poser(tester);

      _verifierTitreSousLaPhoto(tester, titre, nom);
    });
  }
}
