// What the desktop program and the web show of a finished picture, the app shows too: the
// steps as pictures, the four simple dials, and a way to report a problem.

import 'package:bortle_app/api/bortle_client.dart';
import 'package:bortle_app/api/models.dart';
import 'package:bortle_app/api/recipes.dart';
import 'package:bortle_app/design.dart';
import 'package:bortle_app/screens/report_screen.dart';
import 'package:bortle_app/screens/simple_dials.dart';
import 'package:bortle_app/screens/step_strip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

Widget _screen(Widget child) => MaterialApp(theme: bortleTheme(), home: child);

BortleClient _client(FakeServer server) =>
    BortleClient(baseUrl: 'https://bortle.eu', token: FakeServer.token, http_: server.client);

RunStep _step(String op, {String? key, List<String> previews = const [], Map<String, Object?> params = const {}}) =>
    RunStep(op: op, key: key, status: 'ok', previews: previews, params: params);

void main() {
  test('one picture per kind of step, the later one, without housekeeping', () {
    final stages = stagesOf([
      _step('autocrop', previews: ['a/center.jpg', 'a/result_full.jpg']),
      _step('deconvolve_or_sharpen', key: 'deconvolve_or_sharpen#1', previews: ['b1_full.jpg']),
      _step('deconvolve_or_sharpen', key: 'deconvolve_or_sharpen#2', previews: ['b2_full.jpg']),
      _step('remove_stars', previews: ['c_full.jpg']),
      _step('denoise'),
      _step('finish', previews: ['d_full.jpg']),
    ]);
    expect([for (final s in stages) s.op], ['autocrop', 'deconvolve_or_sharpen', 'finish']);
    expect(stages[0].path, 'a/result_full.jpg');
    expect(stages[1].path, 'b2_full.jpg');
  });

  testWidgets('a tap on a step shows it, a tap on the end goes back', (tester) async {
    String? shown;
    await tester.pumpWidget(
      _screen(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, set) => StepStrip(
              client: _client(FakeServer()),
              stages: const [(op: 'autocrop', path: 'a.jpg'), (op: 'stretch', path: 'b.jpg')],
              finished: 'f.jpg',
              shown: shown,
              onShow: (op) => set(() => shown = op),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('stage-autocrop')));
    await tester.pumpAndSettle();
    expect(shown, 'autocrop');
    expect(find.textContaining('Zum Ansehen aufgehellt'), findsOneWidget);
    await tester.tap(find.byKey(const Key('stage-done')));
    await tester.pumpAndSettle();
    expect(shown, isNull);
    expect(find.textContaining('So ist dein Bild entstanden'), findsOneWidget);
  });

  testWidgets('a dial moves one value, keeps the others, and starts at its step', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, Object?>? sent;
    final client = _Recorder((overrides, from) => sent = {'overrides': overrides, 'from': from});
    String? queued;
    await tester.pumpWidget(
      _screen(
        Scaffold(
          body: SingleChildScrollView(
            child: SimpleDials(
              client: client,
              run: RunDetail(
                name: 'M33',
                recipe: 'galaxy',
                status: 'done',
                steps: [
                  _step('denoise', params: {'method': 'measured', 'strength': 0.4}),
                  _step('finish', params: {'saturation': 0.6, 'hdr': 0.4}),
                ],
              ),
              onQueued: (name) => queued = name,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNWidgets(2)); // the recipe has no more of the four
    expect(tester.widget<FilledButton>(find.byKey(const Key('develop-dials'))).onPressed, isNull);
    tester.widget<Slider>(find.byKey(const Key('dial-colour'))).onChanged!(0.8);
    await tester.pump();
    await tester.tap(find.byKey(const Key('develop-dials')));
    await tester.pumpAndSettle();
    expect(sent, {
      'overrides': {
        'finish': {'saturation': 0.8, 'hdr': 0.4},
      },
      'from': 'finish',
    });
    expect(queued, 'M33~2');
  });

  testWidgets('a report reaches the inbox; when it does not, the text stays', (tester) async {
    final server = FakeServer()..reportFails = true;
    await tester.pumpWidget(_screen(ReportScreen(client: _client(server), run: 'M33_galaxy')));
    await tester.enterText(find.byKey(const Key('report-text')), 'Das Bild ist grün');
    await tester.pump();
    await tester.tap(find.byKey(const Key('report-send')));
    await tester.pumpAndSettle();
    expect(find.textContaining('ging nicht raus'), findsOneWidget);
    expect(find.text('Das Bild ist grün'), findsOneWidget);
    server.reportFails = false;
    await tester.tap(find.byKey(const Key('report-send')));
    await tester.pumpAndSettle();
    expect(server.reported, {
      'kind': 'bug',
      'message': 'Das Bild ist grün',
      'route': '/runs/M33_galaxy',
      'app_version': 'App $appVersion',
    });
  });
}

/// A server with one recipe that only notes what it is asked to develop.
class _Recorder extends BortleClient {
  _Recorder(this.note) : super(baseUrl: 'https://bortle.eu', http_: MockClient((_) async => http.Response('', 404)));

  final void Function(Map<String, Map<String, Object?>> overrides, String? from) note;

  @override
  Future<List<RecipeSpec>> recipes() async => const [
    RecipeSpec(
      name: 'galaxy',
      steps: [
        RecipeStepSpec('denoise', {'strength': Corridor(defaultValue: 0.4, min: 0, max: 0.8)}),
        RecipeStepSpec('finish', {'saturation': Corridor(defaultValue: 0.5, min: 0, max: 1)}),
      ],
    ),
  ];

  @override
  Future<String> redevelop(
    String name, {
    required Map<String, Map<String, Object?>> overrides,
    String? resumeFrom,
    String? recipe,
  }) async {
    note(overrides, resumeFrom);
    return '$name~2';
  }
}
