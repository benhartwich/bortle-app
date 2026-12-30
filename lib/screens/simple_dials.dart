// The four dials of the finished picture, as in the desktop program. Each names the value
// it moves; its bounds come from the recipe. Everything else is under "all dials".

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/bortle_client.dart';
import '../api/models.dart';
import '../api/recipes.dart';
import '../design.dart';
import '../l10n.dart';
import '../widgets.dart';

typedef _Dial = ({String id, String op, String param, Words name, Words low, Words high});

const _dials = <_Dial>[
  (
    id: 'sky',
    op: 'finish',
    param: 'background_target',
    name: Words('Himmel', 'Sky'),
    low: Words('dunkel', 'dark'),
    high: Words('hell', 'bright'),
  ),
  (
    id: 'colour',
    op: 'finish',
    param: 'saturation',
    name: Words('Farbe', 'Colour'),
    low: Words('zurückhaltend', 'restrained'),
    high: Words('kräftig', 'strong'),
  ),
  (
    id: 'sharp',
    op: 'finish',
    param: 'sharpen',
    name: Words('Schärfe', 'Sharpness'),
    low: Words('weich', 'soft'),
    high: Words('scharf', 'sharp'),
  ),
  (
    id: 'smooth',
    op: 'denoise',
    param: 'strength',
    name: Words('Glätte', 'Smoothness'),
    low: Words('körnig', 'grainy'),
    high: Words('glatt', 'smooth'),
  ),
];

class SimpleDials extends StatefulWidget {
  const SimpleDials({required this.client, required this.run, required this.onQueued, super.key});

  final BortleClient client;
  final RunDetail run;

  /// The new run's name, once it waits.
  final ValueChanged<String> onQueued;

  @override
  State<SimpleDials> createState() => _SimpleDialsState();
}

class _SimpleDialsState extends State<SimpleDials> {
  late final Future<List<RecipeSpec>> _specs = widget.client.recipes().catchError((Object _) => <RecipeSpec>[]);
  final Map<String, double> _moved = {};
  bool _busy = false;

  Future<void> _start(Map<String, Map<String, Object?>> overrides, String from) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      widget.onQueued(await widget.client.redevelop(widget.run.name, overrides: overrides, resumeFrom: from));
    } on BortleError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<RecipeSpec>>(
    future: _specs,
    builder: (context, snap) {
      final spec = snap.data?.where((s) => s.name == widget.run.recipe).firstOrNull;
      if (spec == null) return const SizedBox.shrink();
      final steps = widget.run.steps;
      final keys = stepKeys([for (final s in steps) s.op]);
      final dials = <({_Dial dial, String key, int at, double was, double min, double max})>[];
      for (final d in _dials) {
        final corridor = spec.changeable.where((s) => s.op == d.op).lastOrNull?.params[d.param];
        final at = steps.lastIndexWhere((s) => s.op == d.op && s.status == 'ok' && s.params.isNotEmpty);
        final min = corridor?.min, max = corridor?.max;
        if (corridor == null || min == null || max == null || at < 0) continue;
        final was = steps[at].params[d.param] ?? corridor.defaultValue;
        if (was is! num) continue;
        dials.add((
          dial: d,
          key: steps[at].key ?? keys[at],
          at: at,
          was: was.toDouble().clamp(min, max).toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
        ));
      }
      if (dials.isEmpty) return const SizedBox.shrink();
      final changed = [
        for (final d in dials)
          if (_moved[d.dial.id] != null && _moved[d.dial.id] != d.was) d,
      ];
      final tones = context.tones;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(tr('Anders entwickeln', 'Develop differently')),
          for (final d in dials) ...[
            Text(d.dial.name.text),
            Slider(
              key: Key('dial-${d.dial.id}'),
              min: d.min,
              max: d.max,
              divisions: 100,
              value: _moved[d.dial.id] ?? d.was,
              onChanged: _busy ? null : (v) => setState(() => _moved[d.dial.id] = v),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(d.dial.low.text, style: TextStyle(color: tones.muted, fontSize: 12)),
                  Text(d.dial.high.text, style: TextStyle(color: tones.muted, fontSize: 12)),
                ],
              ),
            ),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('develop-dials'),
              onPressed: _busy || changed.isEmpty
                  ? null
                  : () {
                      final overrides = <String, Map<String, Object?>>{};
                      for (final d in changed) {
                        // the step keeps its other values
                        final step = overrides[d.key] ??= {...steps[d.at].params};
                        step[d.dial.param] = _moved[d.dial.id];
                      }
                      changed.sort((a, b) => a.at.compareTo(b.at));
                      unawaited(_start(overrides, changed.first.key));
                    },
              child: Text(_busy ? tr('Startet …', 'Starting …') : tr('Neu entwickeln', 'Develop again')),
            ),
          ),
        ],
      );
    },
  );
}
