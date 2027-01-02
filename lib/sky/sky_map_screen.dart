// "Sternkarte": the sky over the observer's site, up to twelve hours back and a day ahead,
// with the moon and the planets, what is good to see this evening, the search and
// – optionally – the part of the sky the phone is held against. With an account also
// tonight's recommended targets and where the mount points.
//
// Everything is computed on the phone (lib/sky/sky_math.dart on top of lib/astro.dart);
// the server is asked for the site and the targets (plan/recommend), for names
// (plan/search, plan/resolve) and, for the operator, for the mount (nina/live). Without an
// account (no client) nothing is asked: the site is given, names come from the bundled
// catalogue (lib/tools/open_sky.dart opens it that way).

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/bortle_client.dart';
import '../api/models.dart' hide SkyObject;
import '../astro.dart';
import '../catalog.dart';
import '../design.dart';
import '../l10n.dart';
import '../rig/rig_models.dart';
import 'phone_aim.dart';
import 'sky_bodies.dart';
import 'sky_catalog.dart';
import 'sky_math.dart';
import 'sky_painter.dart';
import 'tonight.dart';

/// What "Einrahmen" hands on: the name and its J2000 position.
typedef FrameObject = void Function(String name, double raDeg, double decDeg);

class SkyMapScreen extends StatefulWidget {
  const SkyMapScreen({
    this.client,
    this.highlightTarget,
    this.onFrame,
    this.site,
    this.objects,
    this.catalog,
    this.actions,
    this.aimSource,
    this.clock,
    super.key,
  });

  /// The account's server; null without an account, then [site] has to be given.
  final BortleClient? client;

  /// A target to centre and select once the map is up: one of tonight's, the moon or a
  /// planet, or any name the server or the bundled catalogue knows.
  final String? highlightTarget;

  /// "Einrahmen" on the object card; the button is hidden without it.
  final FrameObject? onFrame;

  /// Latitude and longitude to use instead of the account's site (the tools without an
  /// account have their own).
  final (double, double)? site;

  /// The objects the phone knows by itself; the bundled asset when null.
  final Future<Catalog> Function()? objects;

  /// More buttons for the app bar.
  final List<Widget>? actions;

  /// The stars and figures; the bundled asset when null.
  final SkyCatalog? catalog;

  /// The phone's orientation; its sensors when null.
  final AimSource? aimSource;

  /// The present; DateTime.now when null.
  final DateTime Function()? clock;

  @override
  State<SkyMapScreen> createState() => SkyMapScreenState();
}

/// What a tap picked, for the card.
class _Picked {
  const _Picked({
    required this.name,
    required this.ra,
    required this.dec,
    this.jNow = false,
    this.detail,
    this.frame = true,
    this.body,
  });

  final String name;
  final double ra;
  final double dec;
  final bool jNow;
  final String? detail;

  /// Whether "Einrahmen" makes sense (not for the mount's own position).
  final bool frame;

  /// The moon or a planet: its position moves with the time the map shows.
  final SkyBody? body;
}

class SkyMapScreenState extends State<SkyMapScreen> {
  SkyCatalog? _catalog;
  Object? _catalogError;

  (double, double)? _site;
  bool _siteLoading = true;

  List<Recommendation> _targets = const [];
  SkyMarker? _searchMarker;
  SkyMarker? _mountMarker;
  _Picked? _picked;

  // the view: an all-sky circle around the zenith to begin with
  double _az = 180;
  double _alt = 90;
  double _fov = 190;
  double _fovAtStart = 190;
  bool _grid = true;

  /// Minutes from now, −720 … 1440: this evening has to be within reach from the morning on.
  double _offset = 0;
  Timer? _tick;

  bool _aiming = false;
  StreamSubscription<PhoneAim>? _aim;
  Timer? _aimWatchdog;
  PhoneAim? _phone;

  bool _mountShown = false;
  bool _mountFollow = false;
  Timer? _mountTimer;
  String? _mountNote;

  final _search = TextEditingController();
  int _searchSeq = 0;
  List<SearchHit> _hits = const [];

  final _labels = LabelCache();

  Catalog? _objects;

  /// Worked out for the moment the list was last asked for.
  List<TonightPick> _tonight = const [];

  static const _earliest = -720.0;
  static const _latest = 1440.0;

  DateTime get _now => (widget.clock ?? DateTime.now)();

  /// The instant the map shows.
  DateTime get time => _now.add(Duration(minutes: _offset.round()));

  /// The view's centre, for tests and the compass: azimuth, altitude, field of view.
  (double, double, double) get view => (_az, _alt, _fov);

  /// Where the centre of the view sits on the canvas, as a fraction of its height: above
  /// the middle, in the part the search field and the controls leave free.
  static const centreY = 0.42;

  /// The projection for a canvas of [size], as the painter and the taps use it.
  SkyView viewFor(Size size) =>
      SkyView(az: _az, alt: _alt, fov: _fov, size: size, centre: Offset(size.width / 2, size.height * centreY));

  @override
  void initState() {
    super.initState();
    _loadCatalog();
    _loadSite();
    // the sky turns a quarter of a degree a minute: redraw now and then
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _aim?.cancel();
    _aimWatchdog?.cancel();
    _mountTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    try {
      final c = widget.catalog ?? await SkyCatalog.load();
      if (mounted) setState(() => _catalog = c);
    } on Object catch (e) {
      if (mounted) setState(() => _catalogError = e);
    }
  }

  /// The site: given, else the account's (the recommendation says which it ranked for),
  /// else the one the mount believes in.
  Future<void> _loadSite() async {
    (double, double)? site = widget.site;
    final client = widget.client;
    if (client == null) {
      try {
        _objects = await _loadObjects();
      } on Object {
        // the stars and planets do without it; the search then knows only those
      }
      if (site != null) _tonight = _pickTonight(site).$1;
    } else {
      site = await _accountSite(client, site);
    }
    if (!mounted) return;
    setState(() {
      _site = site;
      _siteLoading = false;
    });
    final highlight = widget.highlightTarget;
    if (site != null && highlight != null && highlight.trim().isNotEmpty) await _highlight(highlight);
  }

  Future<Catalog> _loadObjects() async => _objects ??= await (widget.objects ?? Catalog.load)();

  Future<(double, double)?> _accountSite(BortleClient client, (double, double)? given) async {
    var site = given;
    try {
      final night = await client.recommendNight();
      _targets = [
        for (final t in night.targets)
          if (t.raDeg != null && t.decDeg != null) t,
      ];
      if (site == null && night.siteLat != null && night.siteLon != null) site = (night.siteLat!, night.siteLon!);
    } on Object {
      // no site in the profile, or no server: the targets stay empty
    }
    if (site == null) {
      try {
        final mount = RigState.fromJson(await client.rigLive()).mount;
        if (mount.siteLat != null && mount.siteLon != null) site = (mount.siteLat!, mount.siteLon!);
      } on Object {
        // not the operator, or NINA away
      }
    }
    return site;
  }

  Future<void> _highlight(String name) async {
    final lower = name.trim().toLowerCase();
    for (final t in _targets) {
      if (t.name.toLowerCase() == lower) {
        _centreOn(t.raDeg!, t.decDeg!);
        setState(() => _picked = _Picked(name: t.name, ra: t.raDeg!, dec: t.decDeg!, detail: _typeName(t.type)));
        return;
      }
    }
    await _goTo(name, name);
    _toBestTime();
  }

  SkyFrame? get _frame => _site == null ? null : SkyFrame.at(_site!.$1, _site!.$2, time);

  void _centreOn(double ra, double dec, {bool jNow = false, bool zoom = true}) {
    final frame = _frame;
    if (frame == null) return;
    final (a, h) = frame.horizontal(ra, dec, jNow: jNow);
    setState(() {
      _az = a;
      _alt = h.clamp(-60.0, 90.0);
      if (zoom && _fov > 70) _fov = 70;
    });
  }

  // --- the moon, the planets, this evening ---------------------------------------

  BodyPosition _bodyAt(SkyBody body) => bodyPosition(body, time, _site!.$1, _site!.$2);

  /// What the card is about, a body at where it stands at the time shown.
  _Picked? get _current {
    final p = _picked, body = p?.body;
    if (p == null || body == null || _site == null) return p;
    final at = _bodyAt(body);
    return _Picked(name: p.name, ra: at.ra, dec: at.dec, jNow: at.jNow, detail: p.detail, frame: false, body: body);
  }

  void _pickBody(SkyBody body, {bool centre = true}) {
    if (_site == null) return;
    final at = _bodyAt(body);
    setState(() {
      _stopFollowing();
      _picked = _Picked(
        name: body.label,
        ra: at.ra,
        dec: at.dec,
        jNow: at.jNow,
        detail: body.kind,
        frame: false,
        body: body,
      );
    });
    if (centre) _centreOn(at.ra, at.dec, jNow: at.jNow);
  }

  void _pickObject(SkyObject o, {String? name}) {
    setState(() {
      _searchMarker = SkyMarker(name: name ?? o.name, ra: o.ra, dec: o.dec, kind: MarkerKind.search);
      _picked = _Picked(name: name ?? o.name, ra: o.ra, dec: o.dec, detail: describeKnown(o));
      _stopFollowing();
    });
    _centreOn(o.ra, o.dec);
  }

  (List<TonightPick>, Evening?) _pickTonight((double, double) site) {
    final evening = Evening.from(_now, site.$1, site.$2);
    if (evening == null) return (const [], null);
    return (goodTonight(evening, _objects ?? const Catalog([])), evening);
  }

  /// Show the sky at [t], as near as the slider reaches.
  void _showTime(DateTime t) {
    final minutes = (t.difference(_now).inSeconds / 60).roundToDouble();
    setState(() => _offset = minutes.abs() < 5 ? 0 : minutes.clamp(_earliest, _latest));
  }

  /// Somebody asked for one object, perhaps in the middle of the day: when it is down or
  /// the sky is light, go to when it stands best this evening. Stays at now when that is no
  /// better; the card then says it is below the horizon.
  void _toBestTime() {
    final picked = _current, frame = _frame, site = _site;
    if (!mounted || picked == null || frame == null || site == null || _aiming) return;
    final (_, alt) = frame.horizontal(picked.ra, picked.dec, jNow: picked.jNow);
    if (alt >= 10 && altitude(sunPosition(time), site.$1, site.$2, time) < -8) return;
    BestTime? best;
    // what is left of this night, else the evening after it
    final tomorrow = eveningOf(_now).add(const Duration(hours: 36));
    for (final from in [_now, tomorrow]) {
      final evening = Evening.from(from, site.$1, site.$2);
      if (evening == null) continue;
      best = picked.body != null ? evening.bestOfBody(picked.body!) : evening.bestOf(picked.ra, picked.dec);
      if (best.alt >= 10) break;
    }
    if (best == null || best.alt < 5) return;
    _showTime(best.time);
    _recentre();
  }

  void _recentre() {
    final p = _current;
    if (p != null) _centreOn(p.ra, p.dec, jNow: p.jNow);
  }

  Future<void> _openTonight() async {
    final site = _site;
    if (site == null) return;
    try {
      await _loadObjects();
    } on Object {
      // the planets alone, then
    }
    if (!mounted) return;
    final (picks, evening) = _pickTonight(site);
    final chosen = await showModalBottomSheet<TonightPick>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _TonightSheet(picks: picks, evening: evening),
    );
    if (chosen == null || !mounted) return;
    if (_aiming) _setAiming(false);
    _showTime(chosen.best.time);
    if (chosen.body != null) {
      _pickBody(chosen.body!);
    } else {
      _pickObject(chosen.object!, name: chosen.name);
    }
  }

  // --- search --------------------------------------------------------------------

  Future<void> _onSearch(String text) async {
    final seq = ++_searchSeq;
    if (text.trim().length < 2) {
      setState(() => _hits = const []);
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (seq != _searchSeq) return;
    final client = widget.client;
    List<SearchHit> hits;
    try {
      hits = client == null ? _localHits(text) : await client.search(text, limit: 6);
    } on Object {
      hits = const [];
    }
    hits = [for (final b in SkyBody.search(text)) SearchHit(name: b.label, planName: b.label, type: b.kind), ...hits];
    if (mounted && seq == _searchSeq) setState(() => _hits = hits);
  }

  /// The bundled catalogue's answer, the showpieces by their name in this language first.
  List<SearchHit> _localHits(String text) {
    final objects = _objects;
    if (objects == null) return const [];
    final hits = <String, SearchHit>{
      for (final s in searchShowpieces(text))
        if (objects.byId(s.id) case final o?)
          s.id: SearchHit(name: s.label, planName: o.ids.first, type: describeKnown(o)),
    };
    for (final o in objects.search(text, limit: 6)) {
      final id = o.ids.firstOrNull ?? o.name;
      if (hits.values.any((h) => h.planName == id)) continue;
      hits[id] = SearchHit(name: o.name, planName: id, type: describeKnown(o));
    }
    return hits.values.take(6).toList();
  }

  /// The object the phone itself knows under [name], and what to call it.
  (SkyObject, String)? _localObject(String name) {
    final objects = _objects;
    if (objects == null) return null;
    final hit = searchShowpieces(name).firstOrNull;
    final o = (hit == null ? null : objects.byId(hit.id)) ?? objects.search(name, limit: 1).firstOrNull;
    if (o == null) return null;
    final known = showpieces.where((s) => o.ids.contains(s.id)).firstOrNull;
    return (o, known?.label ?? o.name);
  }

  void _unknown(String label) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('„$label“ kennt Bortle nicht.', 'Bortle does not know "$label".'))));

  Future<void> _goTo(String planName, String label) async {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _hits = const []);
    final body = SkyBody.named(planName);
    if (body != null) return _pickBody(body);
    final client = widget.client;
    if (client == null) {
      final local = _localObject(planName);
      return local == null ? _unknown(label) : _pickObject(local.$1, name: local.$2);
    }
    try {
      final hit = await client.resolve(planName);
      if (!mounted) return;
      final name = label == planName ? (hit.common != null ? '${hit.name} · ${hit.common}' : hit.name) : label;
      setState(() {
        _searchMarker = SkyMarker(name: name, ra: hit.raDeg, dec: hit.decDeg, kind: MarkerKind.search);
        _picked = _Picked(name: name, ra: hit.raDeg, dec: hit.decDeg, detail: planName == label ? null : planName);
        _stopFollowing();
      });
      _centreOn(hit.raDeg, hit.decDeg);
    } on Object {
      if (mounted) _unknown(label);
    }
  }

  /// Centre the map on a search hit, as tapping it in the list does.
  Future<void> centreOnSearchHit(SearchHit hit) => _goTo(hit.planName, hit.name);

  // --- phone orientation ---------------------------------------------------------

  void _setAiming(bool on) {
    _aim?.cancel();
    _aim = null;
    _aimWatchdog?.cancel();
    if (!on) {
      setState(() {
        _aiming = false;
        _phone = null;
      });
      return;
    }
    setState(() {
      _aiming = true;
      _mountFollow = false;
    });
    void unavailable() {
      if (!mounted || !_aiming) return;
      _setAiming(false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Keine Lage-Sensoren: dieses Gerät meldet keinen Kompass oder keine Neigung.',
              'No orientation sensors: this device reports no compass or tilt.',
            ),
          ),
        ),
      );
    }

    // no reading within a few seconds is as good as no sensor
    _aimWatchdog = Timer(const Duration(seconds: 3), () {
      if (_phone == null) unavailable();
    });
    try {
      _aim = (widget.aimSource ?? const SensorAimSource()).aims().listen((aim) {
        if (!mounted) return;
        setState(() {
          _phone = aim;
          _az = aim.az;
          _alt = aim.alt.clamp(-60.0, 90.0);
        });
      }, onError: (Object _) => unavailable());
    } on Object {
      unavailable();
    }
  }

  // --- the mount -----------------------------------------------------------------

  void _setMountShown(bool on) {
    _mountTimer?.cancel();
    setState(() {
      _mountShown = on;
      if (!on) {
        _mountFollow = false;
        _mountMarker = null;
        _mountNote = null;
      }
    });
    if (on) {
      _pollMount();
      _mountTimer = Timer.periodic(const Duration(seconds: 5), (_) => _pollMount());
    }
  }

  void _setMountFollow(bool on) {
    if (on && !_mountShown) _setMountShown(true);
    if (on && _aiming) _setAiming(false);
    setState(() => _mountFollow = on);
    final m = _mountMarker;
    if (on && m != null) _centreOn(m.ra, m.dec, jNow: true, zoom: false);
  }

  void _stopFollowing() => _mountFollow = false;

  Future<void> _pollMount() async {
    final client = widget.client;
    if (client == null) return;
    String? note;
    SkyMarker? marker;
    try {
      final mount = RigState.fromJson(await client.rigLive()).mount;
      if (!mount.connected) {
        note = tr('Montierung nicht verbunden', 'Mount not connected');
      } else if (mount.raDeg == null || mount.decDeg == null) {
        note = tr('Montierung meldet keine Koordinaten', 'Mount reports no coordinates');
      } else {
        // The mount reads out of date (JNow), the catalogue is J2000: the marker is
        // placed with the frame of date, not precessed a second time. Mixing them
        // up would cost ~0.35° today – invisible on a whole-sky map, but no reason
        // to be wrong.
        marker = SkyMarker(
          name: tr('Montierung', 'Mount'),
          ra: mount.raDeg!,
          dec: mount.decDeg!,
          kind: MarkerKind.mount,
          jNow: true,
        );
      }
    } on BortleError catch (e) {
      note = e.message;
    } on Object {
      note = tr('Montierung nicht erreichbar', 'Mount not reachable');
    }
    if (!mounted || !_mountShown) return;
    setState(() {
      _mountMarker = marker;
      _mountNote = note;
    });
    if (_mountFollow && marker != null) _centreOn(marker.ra, marker.dec, jNow: true, zoom: false);
  }

  // --- gestures ------------------------------------------------------------------

  void _onScaleStart(ScaleStartDetails d) => _fovAtStart = _fov;

  void _onScaleUpdate(ScaleUpdateDetails d, Size size) {
    final view = viewFor(size);
    final dpp = view.degreesPerPixel;
    setState(() {
      if (d.pointerCount > 1 || d.scale != 1) _fov = (_fovAtStart / d.scale).clamp(5.0, 200.0);
      // the phone or the mount steers; a drag then only zooms
      if (_aiming || _mountFollow) return;
      _az = (_az - d.focalPointDelta.dx * dpp) % 360;
      _alt = (_alt + d.focalPointDelta.dy * dpp).clamp(-60.0, 90.0);
    });
  }

  void _onTap(Offset at, Size size) {
    final frame = _frame;
    final catalog = _catalog;
    if (frame == null || catalog == null) return;
    final view = viewFor(size);
    _Picked? best;
    var bestDistance = 28.0;
    for (final m in _markers) {
      final (a, h) = frame.horizontal(m.ra, m.dec, jNow: m.jNow);
      final p = view.projectAzAlt(a, h);
      if (p == null) continue;
      final d = (p - at).distance;
      if (d < bestDistance) {
        bestDistance = d;
        final target = _targets.where((t) => t.name == m.name).firstOrNull;
        best = _Picked(
          name: m.name,
          ra: m.ra,
          dec: m.dec,
          jNow: m.jNow,
          frame: m.kind != MarkerKind.mount && m.body == null,
          detail: m.detail ?? (m.kind == MarkerKind.mount ? 'JNow' : _typeName(target?.type)),
          body: m.body,
        );
      }
    }
    if (best == null) {
      // the stars: a little closer, so a target next to a bright star stays reachable
      bestDistance = 20;
      final limit = magnitudeLimit(_fov);
      for (var i = 0; i < catalog.length && catalog.mag[i] <= limit; i++) {
        final (a, h) = frame.horizontal(catalog.ra[i].toDouble(), catalog.dec[i].toDouble());
        final p = view.projectAzAlt(a, h);
        if (p == null) continue;
        final d = (p - at).distance;
        if (d < bestDistance) {
          bestDistance = d;
          best = _Picked(
            name: catalog.names[i] ?? tr('Stern', 'Star'),
            ra: catalog.ra[i].toDouble(),
            dec: catalog.dec[i].toDouble(),
            detail: '${tr('Helligkeit', 'Magnitude')} ${decimal(catalog.mag[i], 1)}',
          );
        }
      }
    }
    setState(() => _picked = best);
  }

  // --- building ------------------------------------------------------------------

  List<SkyMarker> get _markers => [
    for (final t in _targets) SkyMarker(name: t.name, ra: t.raDeg!, dec: t.decDeg!, kind: MarkerKind.target),
    // the same object is not named twice when it was searched for
    for (final p in _tonight)
      if (p.object case final o? when p.name != _searchMarker?.name)
        SkyMarker(name: p.name, ra: o.ra, dec: o.dec, kind: MarkerKind.target, detail: p.detail),
    if (_site != null)
      for (final b in SkyBody.values) _bodyMarker(b),
    ?_searchMarker,
    ?_mountMarker,
  ];

  SkyMarker _bodyMarker(SkyBody body) {
    final at = _bodyAt(body);
    return SkyMarker(
      name: body.label,
      ra: at.ra,
      dec: at.dec,
      jNow: at.jNow,
      kind: MarkerKind.body,
      body: body,
      detail: body.kind,
      magnitude: at.magnitude,
    );
  }

  static String? _typeName(String? type) => type?.replaceAll('_', ' ');

  String _heading(double az) => '${compassPoint(az, english: appEnglish)} ${decimal(az, 1)}°';

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Sternkarte', 'Sky map')), actions: widget.actions),
      body: _body(context, tones),
    );
  }

  Widget _body(BuildContext context, Tones tones) {
    if (_catalogError != null) {
      return Center(child: Text(tr('Sternkatalog nicht lesbar.', 'Star catalogue unreadable.')));
    }
    final catalog = _catalog;
    if (catalog == null || _siteLoading) return const Center(child: CircularProgressIndicator());
    final frame = _frame;
    if (frame == null) {
      return Center(
        key: const Key('sky-no-site'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr(
              'Für die Sternkarte braucht Bortle deinen Standort. Trage ihn unter „Planen“ ein.',
              'The sky map needs your site. Set it under "Plan".',
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final colours = tones.red ? SkyColours.night : SkyColours.day;
    return Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              final size = box.biggest;
              return GestureDetector(
                key: const Key('sky-canvas'),
                behavior: HitTestBehavior.opaque,
                onScaleStart: _onScaleStart,
                onScaleUpdate: (d) => _onScaleUpdate(d, size),
                onTapUp: (d) => _onTap(d.localPosition, size),
                child: CustomPaint(
                  size: size,
                  painter: SkyPainter(
                    catalog: catalog,
                    frame: frame,
                    az: _az,
                    alt: _alt,
                    fov: _fov,
                    markers: _markers,
                    colours: colours,
                    labels: _labels,
                    english: appEnglish,
                    selected: _picked?.name,
                    grid: _grid,
                    centreY: centreY,
                  ),
                ),
              );
            },
          ),
        ),
        // On a tablet or a phone on its side the sky keeps the width: the search and the
        // controls stay at a phone's width in the corners instead of spanning it.
        // under the search, whose results would otherwise hide behind it
        Positioned(top: 64, right: 8, child: _compass(tones)),
        Positioned(top: 8, left: 8, right: 8, child: _corner(Alignment.topLeft, _searchBox(tones))),
        Positioned(
          left: 8,
          right: 8,
          bottom: 8,
          child: _corner(Alignment.bottomLeft, _controls(context, frame, tones)),
        ),
      ],
    );
  }

  static Widget _corner(Alignment alignment, Widget child) => Align(
    alignment: alignment,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 520), child: child),
  );

  Widget _searchBox(Tones tones) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        key: const Key('sky-search'),
        controller: _search,
        onChanged: _onSearch,
        textInputAction: TextInputAction.search,
        onSubmitted: (text) {
          if (_hits.isNotEmpty) {
            centreOnSearchHit(_hits.first);
          } else if (text.trim().length >= 2) {
            _goTo(text.trim(), text.trim());
          }
        },
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: tones.surface,
          prefixIcon: const Icon(Icons.search),
          hintText: tr('Objekt suchen, z. B. M 31', 'Find an object, e.g. M 31'),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
        ),
      ),
      if (_hits.isNotEmpty)
        Card(
          child: Column(
            children: [
              for (final hit in _hits)
                ListTile(
                  dense: true,
                  key: Key('sky-hit-${hit.planName}'),
                  title: Text(hit.name),
                  subtitle: Text([hit.planName, ?hit.type].join(' · ')),
                  onTap: () => centreOnSearchHit(hit),
                ),
            ],
          ),
        ),
    ],
  );

  Widget _compass(Tones tones) {
    final az = _phone?.az ?? _az;
    return Chip(
      key: const Key('sky-compass'),
      avatar: Icon(_aiming ? Icons.explore : Icons.explore_outlined, size: 18),
      label: Text(_heading(az)),
      backgroundColor: tones.surface,
    );
  }

  Widget _controls(BuildContext context, SkyFrame frame, Tones tones) {
    final picked = _current;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (picked != null) _card(context, frame, picked, tones),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 104,
                      child: Text(
                        _offset == 0 ? '${tr('Jetzt', 'Now')}\n${when(time)}' : when(time),
                        key: const Key('sky-time'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        key: const Key('sky-time-slider'),
                        value: _offset,
                        min: _earliest,
                        max: _latest,
                        divisions: 144,
                        label: _offset == 0
                            ? tr('jetzt', 'now')
                            : '${_offset > 0 ? '+' : '−'}${decimal(_offset.abs() / 60, _offset % 60 == 0 ? 0 : 2)} h',
                        onChanged: (v) {
                          setState(() => _offset = v);
                          final m = _mountMarker;
                          if (_mountFollow && m != null) _centreOn(m.ra, m.dec, jNow: true, zoom: false);
                        },
                      ),
                    ),
                    TextButton(
                      key: const Key('sky-now'),
                      onPressed: _offset == 0 ? null : () => setState(() => _offset = 0),
                      child: Text(tr('Jetzt', 'Now')),
                    ),
                  ],
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 8,
                    children: [
                      ActionChip(
                        key: const Key('sky-tonight'),
                        avatar: const Icon(Icons.auto_awesome_outlined, size: 18),
                        label: Text(tr('Heute gut zu sehen', 'Good to see tonight')),
                        onPressed: _openTonight,
                      ),
                      FilterChip(
                        key: const Key('sky-aim'),
                        label: Text(tr('Handy-Ausrichtung', 'Point the phone')),
                        selected: _aiming,
                        onSelected: _setAiming,
                      ),
                      if (widget.client != null) ...[
                        FilterChip(
                          key: const Key('sky-mount'),
                          label: Text(tr('Montierung zeigen', 'Show mount')),
                          selected: _mountShown,
                          onSelected: _setMountShown,
                        ),
                        FilterChip(
                          key: const Key('sky-mount-follow'),
                          label: Text(tr('Montierung folgen', 'Follow mount')),
                          selected: _mountFollow,
                          onSelected: _setMountFollow,
                        ),
                      ],
                      FilterChip(
                        key: const Key('sky-grid'),
                        label: Text(tr('Gitter', 'Grid')),
                        selected: _grid,
                        onSelected: (v) => setState(() => _grid = v),
                      ),
                    ],
                  ),
                ),
                if (_mountShown && _mountNote != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _mountNote!,
                      key: const Key('sky-mount-note'),
                      style: TextStyle(color: tones.warn),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _card(BuildContext context, SkyFrame frame, _Picked picked, Tones tones) {
    final (a, h) = frame.horizontal(picked.ra, picked.dec, jNow: picked.jNow);
    final position = h < 0
        ? tr('unter dem Horizont (${decimal(h, 1)}°)', 'below the horizon (${decimal(h, 1)}°)')
        : '${tr('Höhe', 'Altitude')} ${decimal(h, 1)}° · ${tr('Azimut', 'Azimuth')} ${_heading(a)}';
    final onFrame = widget.onFrame;
    return Card(
      key: const Key('sky-card'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(picked.name, style: Theme.of(context).textTheme.titleMedium),
                  if (picked.detail != null) Text(picked.detail!, style: TextStyle(color: tones.muted)),
                  Text(position, key: const Key('sky-card-altitude')),
                ],
              ),
            ),
            if (onFrame != null && picked.frame)
              FilledButton(
                key: const Key('sky-frame'),
                onPressed: () => onFrame(picked.name, picked.ra, picked.dec),
                child: Text(tr('Einrahmen', 'Frame it')),
              ),
            IconButton(
              tooltip: tr('Schließen', 'Close'),
              icon: const Icon(Icons.close),
              onPressed: () => setState(() => _picked = null),
            ),
          ],
        ),
      ),
    );
  }
}

/// The list behind "Heute gut zu sehen", by what it takes to see each.
class _TonightSheet extends StatelessWidget {
  const _TonightSheet({required this.picks, required this.evening});

  final List<TonightPick> picks;
  final Evening? evening;

  String _where(BestTime b) {
    final side = compassPoint(b.az, english: appEnglish);
    final high = b.alt < 20
        ? tr('tief', 'low')
        : b.alt < 50
        ? tr('halb hoch', 'half way up')
        : tr('hoch', 'high up');
    return b.alt > 75 ? tr('fast über dir', 'almost overhead') : '$high ${tr('im', 'in the')} $side';
  }

  @override
  Widget build(BuildContext context) {
    final tones = context.tones;
    final text = Theme.of(context).textTheme;
    final e = evening;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: ListView(
          key: const Key('sky-tonight-list'),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text(tr('Heute gut zu sehen', 'Good to see tonight'), style: text.titleLarge),
            const SizedBox(height: 4),
            Text(
              e == null
                  ? tr('Heute wird es nicht dunkel genug.', 'It does not get dark enough tonight.')
                  : tr(
                      'Zwischen ${clock(e.times.first)} und ${clock(e.times.last)}, freie Sicht und klaren Himmel vorausgesetzt.',
                      'Between ${clock(e.times.first)} and ${clock(e.times.last)}, given a free view and a clear sky.',
                    ),
              style: TextStyle(color: tones.muted),
            ),
            if (e != null && brightMoon(e))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  tr(
                    'Der helle Mond lässt Nebel und Galaxien verblassen.',
                    'The bright moon pales nebulae and galaxies.',
                  ),
                  key: const Key('sky-bright-moon'),
                  style: TextStyle(color: tones.warn),
                ),
              ),
            for (final aid in Aid.values)
              if (picks.any((p) => p.aid == aid)) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 4),
                  child: Text(aid.label, style: text.titleMedium),
                ),
                for (final p in picks.where((p) => p.aid == aid))
                  ListTile(
                    key: Key('tonight-${p.name}'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(p.name, style: text.bodyLarge),
                    subtitle: p.detail == null ? null : Text(p.detail!),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(tr('${clock(p.best.time)} Uhr', clock(p.best.time))),
                        Text(_where(p.best), style: TextStyle(color: tones.muted)),
                      ],
                    ),
                    onTap: () => Navigator.of(context).pop(p),
                  ),
              ],
          ],
        ),
      ),
    );
  }
}
