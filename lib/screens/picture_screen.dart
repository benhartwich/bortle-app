// A finished picture: across the whole screen, to send, and into the phone's photos.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../api/bortle_client.dart';
import '../api/models.dart';
import '../l10n.dart';
import '../widgets.dart';

/// The two ways a picture leaves the app. Replaced in tests, which have no phone.
class PictureOut {
  const PictureOut();

  /// [origin]: where an iPad lets the share sheet grow from.
  Future<void> share(Uint8List jpeg, String name, Rect? origin) => SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(jpeg, mimeType: 'image/jpeg')],
      fileNameOverrides: ['$name.jpg'],
      sharePositionOrigin: origin,
    ),
  );

  /// False when the phone's owner does not allow it.
  Future<bool> save(Uint8List jpeg, String name) async {
    if (!await Gal.hasPermission() && !await Gal.requestPermission()) return false;
    await Gal.putImageBytes(jpeg, name: name);
    return true;
  }
}

PictureOut pictureOut = const PictureOut();

/// A file name every phone takes: "M 31 (Andromeda) · Galaxie" is not one.
String pictureFileName(RunDetail run) {
  final plain = run.displayTitle.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '_');
  final name = plain.replaceAll(RegExp(r'^_+|_+$'), '');
  return name.isEmpty ? 'Bortle' : name;
}

/// "Teilen" and "Speichern", with the full picture fetched when one is tapped.
class PictureActions extends StatefulWidget {
  const PictureActions({required this.run, required this.load, super.key});

  final RunDetail run;
  final Future<Uint8List> Function() load;

  @override
  State<PictureActions> createState() => _PictureActionsState();
}

class _PictureActionsState extends State<PictureActions> {
  String? _busy;

  Future<void> _do(String what, Future<String?> Function(Uint8List jpeg) act) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = what);
    String? said;
    try {
      said = await act(await widget.load());
    } on BortleError catch (e) {
      said = tr('Das Bild ließ sich nicht laden: $e', 'The picture could not be loaded: $e');
    } on Exception {
      said = tr('Das hat nicht geklappt. Versuch es noch einmal.', 'That did not work. Please try again.');
    }
    if (mounted) setState(() => _busy = null);
    if (said != null) messenger.showSnackBar(SnackBar(content: Text(said)));
  }

  Rect? _origin() {
    final box = context.findRenderObject() as RenderBox?;
    return box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final name = pictureFileName(widget.run);
    Widget button(String key, IconData icon, String label, Future<String?> Function(Uint8List) act) =>
        OutlinedButton.icon(
          key: Key(key),
          onPressed: _busy != null ? null : () => unawaited(_do(key, act)),
          icon: _busy == key
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(icon),
          label: Text(label),
        );
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        button('share-picture', Icons.share_outlined, tr('Teilen', 'Share'), (jpeg) async {
          await pictureOut.share(jpeg, name, _origin());
          return null;
        }),
        button('save-picture', Icons.download_outlined, tr('Speichern', 'Save'), (jpeg) async {
          return await pictureOut.save(jpeg, name)
              ? tr('In deinen Fotos gespeichert.', 'Saved to your photos.')
              : tr(
                  'Bortle darf nichts in deinen Fotos ablegen. Erlaub es in den Einstellungen des Telefons.',
                  'Bortle may not add to your photos. Allow it in the settings of your phone.',
                );
        }),
      ],
    );
  }
}

/// The picture on the whole screen. It opens with the preview; zoomed in, the picture
/// with every pixel takes its place, so a look on the road does not cost 10 MB.
class PictureScreen extends StatefulWidget {
  const PictureScreen({required this.client, required this.run, required this.load, super.key});

  final BortleClient client;
  final RunDetail run;
  final Future<Uint8List> Function() load;

  @override
  State<PictureScreen> createState() => _PictureScreenState();
}

class _PictureScreenState extends State<PictureScreen> {
  final _zoom = TransformationController();
  Uint8List? _full;
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_zoomed);
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _zoomed() async {
    if (_asked || _zoom.value.getMaxScaleOnAxis() < 1.5) return;
    setState(() => _asked = true);
    try {
      final full = await widget.load();
      if (mounted) setState(() => _full = full);
    } on Exception {
      if (mounted) setState(() => _asked = false); // the preview stays; the next zoom asks again
    }
  }

  @override
  Widget build(BuildContext context) {
    final full = _full;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(widget.run.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          bottom: _asked && full == null
              ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
              : null,
        ),
        body: InteractiveViewer(
          transformationController: _zoom,
          maxScale: 12,
          child: SizedBox.expand(
            child: full == null
                ? ServerImage(client: widget.client, path: widget.run.preview!, fit: BoxFit.contain)
                // 4096 px: more than a screen shows at this zoom, and a size every
                // phone's graphics chip takes in one piece.
                : inRedLight(
                    context,
                    Image(
                      image: ResizeImage(MemoryImage(full), width: 4096, height: 4096, policy: ResizeImagePolicy.fit),
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
