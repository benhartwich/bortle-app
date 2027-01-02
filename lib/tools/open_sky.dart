// The sky map without an account: the site is the one the tools keep on the phone, and is
// asked for here when there is none yet. Nothing of it leaves the phone.

import 'package:material_ui/material_ui.dart';

import '../catalog.dart';
import '../l10n.dart';
import '../sky/phone_aim.dart';
import '../sky/sky_catalog.dart';
import '../sky/sky_map_screen.dart';
import 'site_picker.dart';
import 'tools_store.dart';

class OpenSkyScreen extends StatefulWidget {
  OpenSkyScreen({
    ToolsStore? store,
    Locate? locate,
    this.objects,
    this.highlight,
    this.catalog,
    this.aimSource,
    this.clock,
    super.key,
  }) : store = store ?? SecureToolsStore(),
       locate = locate ?? locateWithGps;

  final ToolsStore store;
  final Locate locate;

  /// The object to open the map at ("m42", "jupiter").
  final String? highlight;

  // handed through to the map, for tests
  final Future<Catalog> Function()? objects;
  final SkyCatalog? catalog;
  final AimSource? aimSource;
  final DateTime Function()? clock;

  @override
  State<OpenSkyScreen> createState() => _OpenSkyScreenState();
}

class _OpenSkyScreenState extends State<OpenSkyScreen> {
  Site? _site;
  bool _loaded = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    () async {
      Site? site;
      try {
        site = await widget.store.site();
      } on Object {
        // unreadable storage: ask again
      }
      if (mounted) {
        setState(() {
          _site = site;
          _loaded = true;
        });
      }
    }();
  }

  Future<void> _use(Site? site) async {
    if (site == null) return;
    await widget.store.setSite(site);
    if (mounted) setState(() => _site = site);
  }

  Future<void> _locate() async {
    setState(() => _busy = true);
    Site? site;
    try {
      site = await widget.locate();
    } on Exception {
      // said below, like a refusal
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (site == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Standort nicht verfügbar – ist er aus oder nicht erlaubt? Du kannst ihn auch eintippen.',
              'Location not available – is it off or not allowed? You can also type it.',
            ),
          ),
        ),
      );
    }
    await _use(site);
  }

  Future<void> _type() async => _use(await typeSite(context, initial: _site));

  @override
  Widget build(BuildContext context) {
    final site = _site;
    if (site != null) {
      return SkyMapScreen(
        key: ValueKey((site.lat, site.lon)),
        site: (site.lat, site.lon),
        highlightTarget: widget.highlight,
        objects: widget.objects,
        catalog: widget.catalog,
        aimSource: widget.aimSource,
        clock: widget.clock,
        actions: [
          IconButton(
            key: const Key('sky-site'),
            tooltip: tr('Standort ändern', 'Change the site'),
            icon: const Icon(Icons.edit_location_alt_outlined),
            onPressed: _type,
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('Sternkarte', 'Sky map'))),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                SiteChoice(
                  explanation: tr(
                    'Welche Sterne über dir stehen, hängt davon ab, wo du bist. Der ungefähre Ort genügt, und er bleibt auf dem Telefon.',
                    'Which stars stand above you depends on where you are. A rough place is enough, and it stays on the phone.',
                  ),
                  onLocate: _busy ? null : _locate,
                  onType: _type,
                ),
              ],
            ),
    );
  }
}
