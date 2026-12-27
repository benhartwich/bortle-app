// The picture of a run: small in the list, large on a tap, sent, saved, and put into the
// gallery. Against the scripted cockpit; the phone's share sheet and photos are stand-ins.

import 'dart:convert';
import 'dart:typed_data';

import 'package:bortle_app/api/bortle_client.dart';
import 'package:bortle_app/api/models.dart';
import 'package:bortle_app/design.dart';
import 'package:bortle_app/screens/gallery_screen.dart';
import 'package:bortle_app/screens/picture_screen.dart';
import 'package:bortle_app/screens/run_screen.dart';
import 'package:bortle_app/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

/// One white pixel, enough to be decoded.
final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/PchI7wAAAABJRU5ErkJggg==',
);

class _Phone extends PictureOut {
  final shared = <(String, int)>[];
  final saved = <(String, int)>[];
  bool allowed = true;

  @override
  Future<void> share(Uint8List jpeg, String name, Rect? origin) async => shared.add((name, jpeg.length));

  @override
  Future<bool> save(Uint8List jpeg, String name) async {
    if (allowed) saved.add((name, jpeg.length));
    return allowed;
  }
}

Widget _screen(Widget child) => MaterialApp(theme: bortleTheme(), home: child);

BortleClient _client(FakeServer server) =>
    BortleClient(baseUrl: 'https://bortle.eu', token: FakeServer.token, http_: server.client);

void main() {
  late _Phone phone;
  late FakeServer server;

  setUp(() {
    pictureOut = phone = _Phone();
    server = FakeServer()..fullPicture = _pixel;
  });
  tearDown(() => pictureOut = const PictureOut());

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_screen(RunScreen(client: _client(server), name: 'M33_galaxy')));
    await tester.pumpAndSettle();
  }

  testWidgets('the list of runs shows the picture and the object', (tester) async {
    tester.view.physicalSize = const Size(700, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_screen(GalleryScreen(client: _client(server))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Läufe'));
    await tester.pumpAndSettle();
    final row = find.ancestor(of: find.text('M 33 (Triangulum Galaxy)'), matching: find.byType(ListTile));
    expect(find.descendant(of: row, matching: find.byType(ServerImage)), findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('M33_galaxy')), findsOneWidget);
    // one that still computes has none
    final other = find.ancestor(of: find.text('NGC7000_emission'), matching: find.byType(ListTile));
    expect(find.descendant(of: other, matching: find.byType(ServerImage)), findsNothing);
  });

  testWidgets('sending and saving take the full picture, fetched once', (tester) async {
    await open(tester);
    expect(server.fullAsked, 0);
    await tester.tap(find.byKey(const Key('share-picture')));
    await tester.pumpAndSettle();
    expect(phone.shared, [('M_33', _pixel.length)]);
    await tester.tap(find.byKey(const Key('save-picture')));
    await tester.pumpAndSettle();
    expect(phone.saved, [('M_33', _pixel.length)]);
    expect(find.text('In deinen Fotos gespeichert.'), findsOneWidget);
    expect(server.fullAsked, 1);
  });

  testWidgets('without the permission it says where to give it', (tester) async {
    phone.allowed = false;
    await open(tester);
    await tester.tap(find.byKey(const Key('save-picture')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Einstellungen des Telefons'), findsOneWidget);
  });

  testWidgets('a picture that does not load says so and can be asked for again', (tester) async {
    server.fullPicture = null; // and the preview is not there either
    await open(tester);
    await tester.tap(find.byKey(const Key('share-picture')));
    await tester.pumpAndSettle();
    expect(find.textContaining('ließ sich nicht laden'), findsOneWidget);
    expect(phone.shared, isEmpty);
    server.fullPicture = _pixel;
    await tester.tap(find.byKey(const Key('share-picture')));
    await tester.pumpAndSettle();
    expect(phone.shared, hasLength(1));
  });

  testWidgets('a tap opens it large; only zooming in fetches every pixel', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('open-picture')));
    await tester.pumpAndSettle();
    expect(find.byType(PictureScreen), findsOneWidget);
    expect(server.fullAsked, 0);
    final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer));
    viewer.transformationController!.value = Matrix4.diagonal3Values(2, 2, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(server.fullAsked, 1);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('a comparison run says why it is not in the gallery and goes there on a tap', (tester) async {
    server.experiment = true;
    await open(tester);
    expect(find.textContaining('Vergleichslauf'), findsOneWidget);
    await tester.tap(find.byKey(const Key('to-gallery')));
    await tester.pumpAndSettle();
    expect(server.promoted, isTrue);
    expect(find.textContaining('Vergleichslauf'), findsNothing);
    expect(find.textContaining('Steht jetzt in der Galerie'), findsOneWidget);
  });

  testWidgets('a normal run has no such card', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('to-gallery')), findsNothing);
  });

  test('file names every phone takes', () {
    String name(String title) => pictureFileName(RunDetail(name: 'x', recipe: '', title: title));
    expect(name('M 31 (Andromeda) · Galaxie'), 'M_31_Andromeda_Galaxie');
    expect(name('Nördlicher Nebel/../x'), 'Nördlicher_Nebel_x');
    expect(name('···'), 'Bortle');
  });
}
