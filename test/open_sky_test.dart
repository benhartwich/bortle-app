// The sky map without an account: the site asked for and kept, what is good to see, the
// search in the bundled catalogue, and the links that open it at an object.

import 'dart:io';

import 'package:bortle_app/api/bortle_client.dart';
import 'package:bortle_app/api/session_store.dart';
import 'package:bortle_app/catalog.dart';
import 'package:bortle_app/design.dart';
import 'package:bortle_app/links.dart';
import 'package:bortle_app/main.dart';
import 'package:bortle_app/sky/sky_bodies.dart';
import 'package:bortle_app/sky/sky_catalog.dart';
import 'package:bortle_app/sky/sky_map_screen.dart';
import 'package:bortle_app/sky/sky_math.dart';
import 'package:bortle_app/sky/tonight.dart';
import 'package:bortle_app/tools/open_sky.dart';
import 'package:bortle_app/tools/tools_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

final _stars = SkyCatalog.parse(File('assets/sky.json').readAsStringSync());
final _objects = Catalog.parse(File('assets/catalog.json').readAsStringSync());
final _evening = DateTime.utc(2027, 1, 2, 18);

void main() {
  Future<MemoryToolsStore> open(
    WidgetTester tester, {
    bool site = true,
    String? highlight,
    DateTime? now,
    Locate? locate,
  }) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final store = MemoryToolsStore();
    if (site) store.stored = const Site(48.2, 14.2);
    await tester.pumpWidget(
      MaterialApp(
        theme: bortleTheme(),
        home: OpenSkyScreen(
          store: store,
          locate: locate ?? () async => const Site(48.2, 14.2),
          objects: () async => _objects,
          highlight: highlight,
          catalog: _stars,
          clock: () => now ?? _evening,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return store;
  }

  SkyMapScreenState map(WidgetTester tester) => tester.state<SkyMapScreenState>(find.byType(SkyMapScreen));

  Finder onCard(String text) => find.descendant(of: find.byKey(const Key('sky-card')), matching: find.text(text));

  void expectCentredOn(SkyMapScreenState state, double ra, double dec) {
    final (az, alt) = SkyFrame.at(48.2, 14.2, state.time).horizontal(ra, dec);
    expect(state.view.$1, closeTo(az, 1e-6));
    expect(state.view.$2, closeTo(alt, 1e-6));
  }

  testWidgets('asks for the site once, and nothing about a mount', (tester) async {
    final store = await open(tester, site: false);
    expect(find.byKey(const Key('sky-canvas')), findsNothing);
    await tester.tap(find.byKey(const Key('site-locate')));
    await tester.pumpAndSettle();
    expect(store.stored!.lat, 48.2);
    expect(find.byKey(const Key('sky-canvas')), findsOneWidget);
    expect(find.byKey(const Key('sky-mount')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a refused location is said, typing still works', (tester) async {
    await open(tester, site: false, locate: () async => null);
    await tester.tap(find.byKey(const Key('site-locate')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Standort nicht verfügbar'), findsOneWidget);
    await tester.tap(find.byKey(const Key('site-type')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lat')), '48,2');
    await tester.enterText(find.byKey(const Key('lon')), '14,2');
    await tester.tap(find.byKey(const Key('site-ok')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sky-canvas')), findsOneWidget);
  });

  testWidgets('the list names what is up, and a tap goes to when it stands best', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('sky-tonight')));
    await tester.pumpAndSettle();
    expect(find.text('Mit bloßem Auge'), findsOneWidget);
    expect(find.byKey(const Key('tonight-Jupiter')), findsOneWidget);
    // the moon is a waning sickle that rises towards morning
    expect(find.byKey(const Key('tonight-Mond')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('tonight-Orionnebel')),
      200,
      scrollable: find.descendant(of: find.byKey(const Key('sky-tonight-list')), matching: find.byType(Scrollable)),
    );
    await tester.tap(find.byKey(const Key('tonight-Orionnebel')));
    await tester.pumpAndSettle();
    expect(onCard('Orionnebel'), findsOneWidget);
    expect(map(tester).time.isAfter(_evening), isTrue);
    expectCentredOn(map(tester), 83.82, -5.39);
  });

  testWidgets('the search finds objects by their German name, and planets', (tester) async {
    await open(tester);
    await tester.enterText(find.byKey(const Key('sky-search')), 'Orionn');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sky-hit-M42')));
    await tester.pumpAndSettle();
    expect(onCard('Orionnebel'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('sky-search')), 'Satu');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sky-hit-Saturn')));
    await tester.pumpAndSettle();
    final saturn = bodyPosition(SkyBody.saturn, _evening, 48.2, 14.2);
    expectCentredOn(map(tester), saturn.ra, saturn.dec);
  });

  testWidgets('opened at an object at noon it shows the evening', (tester) async {
    final noon = DateTime.utc(2027, 1, 2, 11);
    await open(tester, highlight: 'm42', now: noon);
    expect(onCard('Orionnebel'), findsOneWidget);
    expect(map(tester).time.difference(noon).inHours, inInclusiveRange(6, 12));
    expectCentredOn(map(tester), 83.82, -5.39);
  });

  testWidgets('from the early morning on the evening is within the slider', (tester) async {
    for (var h = 0; h < 24; h++) {
      await tester.pumpWidget(const SizedBox());
      await open(tester, highlight: 'm42', now: DateTime.utc(2027, 1, 3, h));
      expect(tester.takeException(), isNull, reason: 'at $h h');
      expect(map(tester).view.$2, greaterThan(5), reason: 'at $h h');
    }
  });

  testWidgets('a name nobody knows is said', (tester) async {
    await open(tester, highlight: 'xyzzy');
    expect(find.textContaining('kennt Bortle nicht'), findsOneWidget);
  });

  test('every showpiece is in the catalogue', () {
    for (final s in showpieces) {
      expect(_objects.byId(s.id), isNotNull, reason: s.id);
    }
  });

  test('the evening: five hours from dusk, from now once it is dark, none in the polar summer', () {
    final e = Evening.from(DateTime.utc(2027, 1, 2, 12), 48.2, 14.2)!;
    expect(e.times.last.difference(e.times.first), const Duration(hours: 5));
    expect(e.times.first.hour, 15 + 1); // dusk at 16 h UTC
    final late = Evening.from(DateTime.utc(2027, 1, 2, 22), 48.2, 14.2)!;
    expect(late.times.first.difference(DateTime.utc(2027, 1, 2, 22)).inMinutes.abs(), lessThan(10));
    expect(Evening.from(DateTime.utc(2027, 6, 21, 12), 70, 20), isNull);
  });

  test('what a sky link is, and what is not', () {
    expect(skyLinkObjectOf('bortle://sky/m42'), 'm42');
    expect(skyLinkObjectOf('bortle://sky/ngc_7000'), 'ngc 7000');
    expect(skyLinkObjectOf('bortle://sky/krebs%20nebel'), 'krebs nebel');
    expect(skyLinkObjectOf('bortle://sky'), '');
    expect(skyLinkObjectOf('https://bortle.eu/sky/m42'), 'm42');
    for (final no in [
      '/',
      'bortle://holds/12',
      'bortle://sky/m42/more',
      'bortle://sky/%3Cscript%3E',
      'bortle://sky/%E0%A4%A',
      'bortle://sky/${'m' * 50}',
      'https://example.org/sky/m42',
      '::not an address::',
    ]) {
      expect(skyLinkObjectOf(no), isNull, reason: no);
    }
  });

  group('links into the app', () {
    Future<void> link(WidgetTester tester, String uri) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.navigation.name,
        const JSONMethodCodec().encodeMethodCall(MethodCall('pushRouteInformation', {'location': uri, 'state': null})),
        (_) {},
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> start(WidgetTester tester, {bool signedIn = false}) async {
      FlutterSecureStorageMock.install(tester);
      final server = FakeServer();
      await tester.pumpWidget(
        BortleApp(
          store: MemorySessionStore()
            ..session = signedIn ? const StoredSession('https://bortle.eu', FakeServer.token) : null,
          clientFor: (url, token) => BortleClient(baseUrl: url, token: token, http_: server.client),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1)); // the page of a link it started with
    }

    testWidgets('while it runs, without an account', (tester) async {
      await start(tester);
      await link(tester, 'bortle://sky/m42');
      expect(tester.widget<OpenSkyScreen>(find.byType(OpenSkyScreen)).highlight, 'm42');
      expect(tester.takeException(), isNull);
    });

    testWidgets('while it runs, signed in', (tester) async {
      await start(tester, signedIn: true);
      await link(tester, 'bortle://sky/jupiter');
      expect(tester.widget<SkyMapScreen>(find.byType(SkyMapScreen)).highlightTarget, 'jupiter');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the one the app was started with', (tester) async {
      tester.platformDispatcher.defaultRouteNameTestValue = 'bortle://sky/m42';
      addTearDown(tester.platformDispatcher.clearDefaultRouteNameTestValue);
      await start(tester);
      expect(tester.widget<OpenSkyScreen>(find.byType(OpenSkyScreen)).highlight, 'm42');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a bortle address for something else is dropped', (tester) async {
      await start(tester);
      await link(tester, 'bortle://holds/12');
      expect(find.byType(OpenSkyScreen), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

/// The phone's keychain, empty.
class FlutterSecureStorageMock {
  static void install(WidgetTester tester) {
    const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (_) async => null);
  }
}
