// How a picture came about, one small picture per step, as in the desktop program and on
// the web: tap one and it takes the place of the finished picture.

import 'package:material_ui/material_ui.dart';

import '../api/bortle_client.dart';
import '../api/models.dart';
import '../design.dart';
import '../l10n.dart';
import '../params.dart';
import '../widgets.dart';

/// The steps in the words of the picture. One without an entry is housekeeping and stays
/// out of the row.
String? stageName(String op) => switch (op) {
  'autocrop' => tr('Rand', 'Edges'),
  'remove_dust' => tr('Staub', 'Dust'),
  'remove_gradient' => tr('Himmel', 'Sky'),
  'color_calibrate' => tr('Farbe', 'Colour'),
  'deconvolve_or_sharpen' => tr('Schärfen', 'Sharpening'),
  'stretch' => tr('Helligkeit', 'Brightness'),
  'denoise' => tr('Entrauschen', 'Denoising'),
  'finish' => tr('Feinschliff', 'Finish'),
  _ => null,
};

typedef Stage = ({String op, String path});

/// One picture per kind of step; where a recipe runs one twice, the later.
List<Stage> stagesOf(List<RunStep> steps) => [
  for (final op in {for (final s in steps) s.op})
    if (stageName(op) != null)
      if (steps.where((s) => s.op == op && s.previews.isNotEmpty).lastOrNull case final step?)
        (op: op, path: fullPreview(step.previews)!),
];

class StepStrip extends StatelessWidget {
  const StepStrip({
    required this.client,
    required this.stages,
    required this.finished,
    required this.shown,
    required this.onShow,
    super.key,
  });

  final BortleClient client;
  final List<Stage> stages;

  /// The finished picture's preview.
  final String finished;

  /// The step on show, or null for the finished picture.
  final String? shown;
  final ValueChanged<String?> onShow;

  @override
  Widget build(BuildContext context) {
    final at = stages.indexWhere((s) => s.op == shown);
    final stretched = stages.indexWhere((s) => s.op == 'stretch');
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          at < 0
              ? tr('So ist dein Bild entstanden. Tipp auf einen Schritt.', 'How your picture came about. Tap a step.')
              : [
                  tr('Zwischenstand nach „${stageName(shown!)}“.', 'In between, after “${stageName(shown!)}”.'),
                  if (at < stretched)
                    tr(
                      'Zum Ansehen aufgehellt, die endgültige Helligkeit kommt erst später.',
                      'Brightened for viewing; the final brightness comes later.',
                    ),
                ].join(' '),
          style: TextStyle(color: context.tones.muted, fontSize: 13),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 92,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final s in <({String? op, String path})>[...stages, (op: null, path: finished)])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Semantics(
                    button: true,
                    selected: s.op == (at < 0 ? null : shown),
                    child: InkWell(
                      key: Key('stage-${s.op ?? 'done'}'),
                      onTap: () => onShow(s.op),
                      child: SizedBox(
                        width: 96,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 64,
                              width: 96,
                              foregroundDecoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(6),
                                border: s.op == (at < 0 ? null : shown) ? Border.all(color: accent, width: 2) : null,
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: ServerImage(client: client, path: s.path),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              s.op == null ? tr('Fertig', 'Finished') : stageName(s.op!)!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
