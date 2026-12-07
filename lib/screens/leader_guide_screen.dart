import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../services/branding_service.dart';
import '../services/leader_guide.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// The leader guide, to read in the app or print.
class LeaderGuideScreen extends StatelessWidget {
  const LeaderGuideScreen({super.key});

  Future<void> _print(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final logo = await BrandingService.loadTroopLogo();
      final bytes = await LeaderGuide.buildPdf(
        troopName: await BrandingService.loadTroopName() ?? '',
        logoBytes: logo?.bytes,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'leader_guide.pdf',
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Printing failed: $error')),
      );
    }
  }

  Widget _rich(BuildContext context, String text, {Color? color}) {
    final base = Theme.of(context).textTheme.bodyMedium!
        .copyWith(color: color, height: 1.35);
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          for (final (piece, bold) in LeaderGuide.pieces(text))
            TextSpan(
              text: piece,
              style: bold
                  ? TextStyle(
                      fontWeight: FontWeight.bold,
                      color: color ?? AppTheme.scoutingDarkBlue,
                    )
                  : null,
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, String marker, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 22,
          child: Text(
            marker,
            style: const TextStyle(
              color: AppTheme.scoutingBlue,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Expanded(child: _rich(context, text)),
      ],
    ),
  );

  Widget _block(BuildContext context, GuideBlock block) => switch (block.kind) {
    GuideBlockKind.text => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: _rich(context, block.text),
    ),
    GuideBlockKind.steps => Column(
      children: [
        for (var i = 0; i < block.lines.length; i++)
          _row(context, '${i + 1}.', block.lines[i]),
      ],
    ),
    GuideBlockKind.bullets => Column(
      children: [for (final line in block.lines) _row(context, '•', line)],
    ),
    GuideBlockKind.warning => Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.scoutingRed.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.warning_amber, color: AppTheme.scoutingRed),
          const SizedBox(width: 8),
          Expanded(
            child: _rich(context, block.text, color: AppTheme.scoutingRed),
          ),
        ],
      ),
    ),
    GuideBlockKind.tip => Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.scoutingLightTan,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.lightbulb_outline, color: AppTheme.scoutingBlue),
          const SizedBox(width: 8),
          Expanded(child: _rich(context, block.text)),
        ],
      ),
    ),
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Leader Guide'),
        actions: [
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Print the leader guide',
            onPressed: () => _print(context),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final section in LeaderGuide.sections)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          section.title,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                color: AppTheme.scoutingBlue,
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        const SizedBox(height: 8),
                        for (final block in section.blocks)
                          _block(context, block),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
