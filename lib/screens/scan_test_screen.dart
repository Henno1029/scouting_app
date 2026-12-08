import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../services/branding_service.dart';
import '../services/cloud/ai_relay.dart';
import '../services/scan_sheet.dart';
import '../services/scan_test_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// The Scanner Challenge: print a test sheet, have a Scout fill it in, scan
/// it, and see how much of their writing the AI read right.
class ScanTestScreen extends StatefulWidget {
  const ScanTestScreen({super.key, this.pickPhoto, this.readPhoto});

  /// For tests: a photo instead of the file picker.
  final Future<Uint8List?> Function()? pickPhoto;

  /// For tests: scoring a photo instead of the AI.
  final Future<({ChallengeScore? score, AiTrouble trouble})> Function(
    Uint8List photo,
  )?
  readPhoto;

  @override
  State<ScanTestScreen> createState() => _ScanTestScreenState();
}

class _ScanTestScreenState extends State<ScanTestScreen> {
  bool _reading = false;
  String? _problem;
  ChallengeScore? _score;
  Uint8List? _photo;

  Future<void> _print() async {
    try {
      final bytes = await ScanTestService.buildPdf(
        troopName: await BrandingService.loadTroopName() ?? '',
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'scanner_challenge.pdf',
      );
    } catch (error) {
      setState(() => _problem = 'Printing failed: $error');
    }
  }

  Future<void> _scan() async {
    ScanSheet.warmUp();
    Uint8List? photo;
    try {
      if (widget.pickPhoto != null) {
        photo = await widget.pickPhoto!();
      } else {
        final file = await FilePicker.pickFile(
          type: FileType.image,
          dialogTitle: 'Photo of the Scanner Challenge',
        );
        if (file != null) {
          photo = await ScanSheet.preparePhoto(await file.readAsBytes());
        }
      }
    } catch (error) {
      setState(() => _problem = "Couldn't open the photo: $error");
      return;
    }
    if (photo == null || !mounted) return;
    setState(() {
      _reading = true;
      _problem = null;
      _score = null;
      _photo = photo;
    });
    final result = widget.readPhoto != null
        ? await widget.readPhoto!(photo)
        : await ScanTestService.read(photo);
    if (!mounted) return;
    setState(() {
      _reading = false;
      _score = result.score;
      _problem = switch (result.trouble) {
        AiTrouble.none => null,
        AiTrouble.helperOff =>
          'This device has no AI, and the troop computer is off. Try again '
              "when it's on.",
        AiTrouble.noHelper =>
          "This device has no AI, and the troop hasn't set up a computer to "
              'read for it. Scan from the computer with Ollama.',
        AiTrouble.tooSlow => 'Reading the page took too long.',
        AiTrouble.failed =>
          "Couldn't read the page. A clearer, flatter photo may help.",
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const LogoTitle('Scanner Challenge')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.emoji_events_outlined,
                        size: 48,
                        color: AppTheme.scoutingBlue,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Can the AI read your handwriting? Print the '
                        'challenge, have a Scout copy the words and mark '
                        'the tick boxes, then scan it. The score shows how '
                        'well scanning will work for worksheets and sign-in '
                        'sheets, from Scout up to Eagle.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _print,
                            icon: const Icon(Icons.print_outlined),
                            label: const Text('Print the challenge'),
                          ),
                          FilledButton.icon(
                            onPressed: _reading ? null : _scan,
                            icon: const Icon(Icons.document_scanner_outlined),
                            label: const Text('Scan a filled-in one'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (_reading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('Reading the page. This takes a few seconds.'),
                    ],
                  ),
                ),
              if (_problem != null)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(_problem!),
                  ),
                ),
              if (_score != null) ..._results(_score!),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _results(ChallengeScore score) {
    final eagle = score.rank == 'Eagle';
    final copyRight = score.results
        .where((r) => !r.box.isTick && r.right)
        .length;
    final tickRight = score.results
        .where((r) => r.box.isTick && r.right)
        .length;
    return [
      Card(
        color: eagle ? const Color(0xFFFFF4D6) : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              if (_photo != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.memory(
                    _photo!,
                    height: 110,
                    errorBuilder: (_, _, _) => const SizedBox(),
                  ),
                ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (score.name.isNotEmpty)
                      Text(
                        score.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    Text(
                      '${score.percent}%',
                      style: const TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.scoutingBlue,
                      ),
                    ),
                    Text(
                      '${score.rank} rank',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: eagle ? AppTheme.scoutingRed : null,
                      ),
                    ),
                    Text(
                      '$copyRight of ${ScanTestService.copyBoxes.length} '
                      'words and $tickRight of '
                      '${ScanTestService.tickBoxes.length} tick boxes '
                      'read right',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      if (score.percent < 80)
        const Card(
          child: ListTile(
            leading: Icon(Icons.lightbulb_outline),
            title: Text('To score higher'),
            subtitle: Text(
              'Print neatly, not in cursive. Use a dark pen or pencil. '
              'Take the photo straight from above in good light, with the '
              'whole page showing. Mark tick boxes clearly in the middle.',
            ),
          ),
        ),
      Card(
        child: Column(
          children: [
            for (final result in score.results)
              ListTile(
                dense: true,
                leading: Icon(
                  result.right ? Icons.check_circle : Icons.cancel,
                  color: result.right ? Colors.green.shade700 : Colors.red,
                ),
                title: Text('${result.box.id}. ${result.box.prompt}'),
                subtitle: Text(
                  result.box.isTick
                      ? 'Read as ${result.read}'
                      : result.read.isEmpty
                      ? 'Nothing read'
                      : 'Read: ${result.read}',
                ),
              ),
          ],
        ),
      ),
    ];
  }
}
