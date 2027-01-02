import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api/bortle_client.dart';
import 'api/models.dart';
import 'api/session_store.dart';
import 'design.dart';
import 'l10n.dart';
import 'layout.dart';
import 'links.dart';
import 'nav/sky_and_framing.dart';
import 'push.dart';
import 'screens/gallery_screen.dart';
import 'screens/hold_screen.dart';
import 'screens/login_screen.dart';
import 'screens/more_screen.dart';
import 'screens/plan_screen.dart';
import 'screens/run_screen.dart';
import 'screens/telescope_screen.dart';
import 'screens/today_screen.dart';
import 'tools/open_sky.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    BortleApp(
      store: SecureSessionStore(),
      clientFor: (url, token) => BortleClient(baseUrl: url, token: token),
    ),
  );
}

class BortleApp extends StatefulWidget {
  const BortleApp({super.key, required this.store, required this.clientFor});

  final SessionStore store;
  final ClientFactory clientFor;

  @override
  State<BortleApp> createState() => _BortleAppState();
}

class _BortleAppState extends State<BortleApp> with WidgetsBindingObserver {
  BortleClient? _client;
  Me? _me;
  bool _red = false;
  bool _loading = true;
  String? _lastServer;

  final _navigator = GlobalKey<NavigatorState>();

  /// The object a link asked for before the app was ready ('' for the map itself).
  String? _link;

  @override
  void initState() {
    super.initState();
    // before MaterialApp's own observer, which would look for a page of that name
    WidgetsBinding.instance.addObserver(this);
    _link = skyLinkObjectOf(WidgetsBinding.instance.platformDispatcher.defaultRouteName);
    _restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A link while the app runs (and, on an iPhone, the one that started it).
  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    final uri = routeInformation.uri;
    final object = skyLinkObjectOf('$uri');
    if (object != null) {
      _link = object;
      if (!_loading) _openLink();
    }
    // a bortle: address that is none of ours to open is dropped, not looked up as a page
    return object != null || uri.scheme == 'bortle';
  }

  void _openLink() {
    final object = _link, nav = _navigator.currentState;
    if (object == null || nav == null) return;
    _link = null;
    final client = _client;
    final highlight = object.isEmpty ? null : object;
    if (client != null) {
      openSkyMap(nav.context, client, highlight: highlight);
    } else {
      nav.push(MaterialPageRoute<void>(builder: (_) => OpenSkyScreen(highlight: highlight)));
    }
  }

  Future<void> _restore() async {
    final session = await widget.store.load();
    final red = await widget.store.redLight();
    BortleClient? client;
    Me? me;
    if (session != null) {
      client = widget.clientFor(session.serverUrl, session.token);
      if (session.token != null) {
        try {
          me = await client.me();
        } on BortleError catch (e) {
          // Revoked here or on the profile page, or the password changed: sign in again.
          // Offline is not a reason to forget the login.
          if (e.unauthorized) {
            await widget.store.clear();
            client = null;
          }
        }
      }
    }
    final store = widget.store;
    setState(() {
      _client = client;
      _me = me;
      _red = red;
      _lastServer = session?.serverUrl;
      _loading = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _openLink();
    });
    if (client != null && client.token != null) unawaited(pushService.register(client));
    if (store is SecureSessionStore && session == null) {
      final last = await store.lastServer();
      if (mounted) setState(() => _lastServer = last);
    }
  }

  Future<void> _signedIn(BortleClient client, Me? me) async {
    await widget.store.save(StoredSession(client.baseUrl, client.token));
    setState(() {
      _client = client;
      _me = me;
      _lastServer = client.baseUrl;
    });
    unawaited(pushService.register(client));
  }

  Future<void> _signOut() async {
    try {
      if (_client?.token != null) {
        await pushService.unregister(_client!);
        await _client!.logout();
      }
    } on BortleError {
      // Offline or already revoked: forget it locally anyway.
    }
    await widget.store.clear();
    setState(() {
      _client = null;
      _me = null;
    });
  }

  Future<void> _setRed(bool on) async {
    await widget.store.setRedLight(on);
    setState(() => _red = on);
  }

  @override
  Widget build(BuildContext context) {
    final client = _client;
    return MaterialApp(
      title: 'Bortle',
      navigatorKey: _navigator,
      // the address the app was started with is read above, it is not a page's name
      onGenerateRoute: (_) => null,
      debugShowCheckedModeBanner: false,
      theme: bortleTheme(red: _red),
      locale: appLocale,
      supportedLocales: const [Locale('de'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: _loading
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : client == null
          ? LoginScreen(clientFor: widget.clientFor, onSignedIn: _signedIn, lastServer: _lastServer)
          : HomeShell(
              key: ValueKey(client),
              client: client,
              me: _me,
              redLight: _red,
              onRedLight: _setRed,
              onSignOut: _signOut,
              store: widget.store,
            ),
    );
  }
}

/// The five tabs (docs/CONCEPT.md, "Navigation"): at the bottom on a phone, in a rail on
/// the left from a tablet's width on (lib/layout.dart).
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.client,
    required this.me,
    required this.redLight,
    required this.onRedLight,
    required this.onSignOut,
    this.store,
  });

  final BortleClient client;
  final Me? me;
  final bool redLight;
  final ValueChanged<bool> onRedLight;
  final VoidCallback onSignOut;

  /// For the screens' small preferences (the rig's last page, Touch'N'Stars).
  final SessionStore? store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;
  StreamSubscription<PushTap>? _taps;

  @override
  void initState() {
    super.initState();
    _taps = pushService.taps.listen(_onPush);
  }

  @override
  void dispose() {
    _taps?.cancel();
    super.dispose();
  }

  String _trim(String url) => url.endsWith('/') ? url.substring(0, url.length - 1) : url;

  void _onPush(PushTap tap) {
    // A message from another server this phone was once signed in to: not ours to open.
    if (tap.server != null && _trim(tap.server!) != _trim(widget.client.baseUrl)) return;
    if (!tap.opened) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text([tap.title, tap.body].whereType<String>().join(' – ')),
          action: SnackBarAction(label: tr('Öffnen', 'Open'), onPressed: () => _open(tap.path)),
        ),
      );
      return;
    }
    _open(tap.path);
  }

  final _planNight = ValueNotifier<int?>(null);

  /// The deep links the server sends: `/holds/<id>`, `/runs/<name>`, `/telescope`, else Tonight.
  void _open(String path) {
    final parts = Uri.parse(path).pathSegments;
    final nav = Navigator.maybeOf(context);
    if (parts.length == 2 && parts[0] == 'holds' && nav != null) {
      setState(() => _tab = 0);
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => HoldScreen(client: widget.client, pipelineId: parts[1]),
        ),
      );
    } else if (parts.length == 2 && parts[0] == 'runs' && nav != null) {
      setState(() => _tab = 3);
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => RunScreen(client: widget.client, name: parts[1]),
        ),
      );
    } else if (parts.length == 1 && parts[0] == 'plan') {
      setState(() => _tab = 1);
      _planNight.value = planNightOffset(Uri.parse(path).queryParameters['night'], DateTime.now());
    } else {
      setState(() => _tab = parts.isNotEmpty && parts[0] == 'telescope' ? 2 : 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      TodayScreen(client: widget.client, onRedLight: () => widget.onRedLight(!widget.redLight)),
      PlanScreen(client: widget.client, me: widget.me, nightRequest: _planNight),
      TelescopeScreen(
        client: widget.client,
        me: widget.me,
        active: _tab == 2,
        onRedLight: () => widget.onRedLight(!widget.redLight),
        store: widget.store,
      ),
      GalleryScreen(client: widget.client),
      MoreScreen(
        client: widget.client,
        me: widget.me,
        redLight: widget.redLight,
        onRedLight: widget.onRedLight,
        onSignOut: widget.onSignOut,
      ),
    ];
    // One stack under a key of its own: turning the tablet moves it from beside the rail to
    // above the bar without losing a tab's state.
    final stack = IndexedStack(key: _stackKey, index: _tab, children: pages);
    final width = MediaQuery.sizeOf(context).width;
    if (windowClassFor(width) == WindowClass.compact) {
      return SkyBackground(
        child: Scaffold(
          body: stack,
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _select,
            destinations: [
              for (final d in _destinations)
                NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: d.label),
            ],
          ),
        ),
      );
    }
    final extended = width >= extendedRailMinWidth;
    return SkyBackground(
      child: Scaffold(
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // a phone on its side has the notch on the left
            SafeArea(
              right: false,
              child: NavigationRail(
                selectedIndex: _tab,
                onDestinationSelected: _select,
                extended: extended,
                minExtendedWidth: 200,
                labelType: extended ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                groupAlignment: -1,
                leading: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('Bortle', style: Theme.of(context).textTheme.titleMedium),
                ),
                destinations: [
                  for (final d in _destinations)
                    NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
                ],
              ),
            ),
            VerticalDivider(width: 1, thickness: 1, color: context.tones.line),
            Expanded(child: stack),
          ],
        ),
      ),
    );
  }

  final _stackKey = GlobalKey(debugLabel: 'tabs');

  void _select(int i) => setState(() => _tab = i);

  /// The same five places in the bar and in the rail.
  static List<({IconData icon, IconData selected, String label})> get _destinations => [
    (icon: Icons.home_outlined, selected: Icons.home, label: tr('Heute', 'Tonight')),
    (icon: Icons.event_outlined, selected: Icons.event, label: tr('Planen', 'Plan')),
    (
      icon: Icons.radio_button_checked_outlined,
      selected: Icons.radio_button_checked,
      label: tr('Teleskop', 'Telescope'),
    ),
    (icon: Icons.photo_library_outlined, selected: Icons.photo_library, label: tr('Galerie', 'Gallery')),
    (icon: Icons.more_horiz, selected: Icons.more_horiz, label: tr('Mehr', 'More')),
  ];
}

/// `/plan?night=2026-11-14` (the evening's date) → 0 tonight, 1 tomorrow, 2 the day after.
/// Before noon, tonight is still yesterday's evening.
int planNightOffset(String? night, DateTime now) {
  final date = night == null ? null : DateTime.tryParse(night);
  if (date == null) return 0;
  final evening = now.hour < 12 ? DateTime(now.year, now.month, now.day - 1) : DateTime(now.year, now.month, now.day);
  final days = DateTime(date.year, date.month, date.day).difference(evening).inHours / 24;
  return days.round().clamp(0, 2);
}
