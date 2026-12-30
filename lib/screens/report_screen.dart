// "Fehler melden": a problem or an idea, to the people behind the server one is signed in
// to. Only what is written here goes along, with the app's version and the page.

import 'package:material_ui/material_ui.dart';

import '../api/bortle_client.dart';
import '../design.dart';
import '../l10n.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({required this.client, this.run, super.key});

  final BortleClient client;

  /// The run the report is about, if it was opened from one.
  final String? run;

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  final _text = TextEditingController();
  bool _idea = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _text.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    try {
      await widget.client.report(_text.text.trim(), idea: _idea, run: widget.run);
      messenger.showSnackBar(
        SnackBar(content: Text(tr('Danke, deine Meldung ist angekommen.', 'Thank you, your report has arrived.'))),
      );
      navigator.pop();
    } on BortleError {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Die Meldung ging nicht raus. Versuch es noch einmal, dein Text bleibt stehen.',
              'The report was not sent. Try again, your text stays here.',
            ),
          ),
        ),
      );
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Fehler melden', 'Report a problem'))),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(tr('Fehler', 'Problem'))),
            ButtonSegment(value: true, label: Text(tr('Idee', 'Idea'))),
          ],
          selected: {_idea},
          onSelectionChanged: (s) => setState(() => _idea = s.first),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('report-text'),
          controller: _text,
          minLines: 5,
          maxLines: 12,
          decoration: InputDecoration(
            hintText: _idea
                ? tr('Was wünschst du dir?', 'What would you like?')
                : tr('Was ist passiert? Was hast du erwartet?', 'What happened? What did you expect?'),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          [
            tr(
              'Geht an den Betreiber von ${Uri.parse(widget.client.baseUrl).host}, mit deinem Benutzernamen und der Version der App.',
              'Goes to the operator of ${Uri.parse(widget.client.baseUrl).host}, with your user name and the version of the app.',
            ),
            if (widget.run != null) tr('Lauf: ${widget.run}', 'Run: ${widget.run}'),
          ].join('\n'),
          style: TextStyle(color: context.tones.muted, fontSize: 13),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('report-send'),
          onPressed: _busy || _text.text.trim().isEmpty ? null : _send,
          child: Text(tr('Senden', 'Send')),
        ),
      ],
    ),
  );
}
