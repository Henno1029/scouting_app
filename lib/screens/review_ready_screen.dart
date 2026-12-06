import 'package:flutter/material.dart';

import '../services/review_readiness_service.dart';
import '../theme/app_theme.dart';
import '../widgets/load_error.dart';
import '../widgets/logo_title.dart';

/// Scouts ready, or nearly ready, for their Scoutmaster conference and board
/// of review.
class ReviewReadyScreen extends StatefulWidget {
  const ReviewReadyScreen({super.key, this.now});

  /// Today, for tests.
  final DateTime? now;

  @override
  State<ReviewReadyScreen> createState() => _ReviewReadyScreenState();
}

class _ReviewReadyScreenState extends State<ReviewReadyScreen> {
  List<ReviewCandidate> _found = [];
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final found = await ReviewReadinessService.load(now: widget.now);
      if (!mounted) return;
      setState(() {
        _found = found;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  static const _icons = {
    ReviewStep.board: Icons.gavel,
    ReviewStep.conference: Icons.forum_outlined,
    ReviewStep.close: Icons.hourglass_bottom,
  };

  static const _colors = {
    ReviewStep.board: Color(0xFF2E7D32),
    ReviewStep.conference: AppTheme.scoutingBlue,
    ReviewStep.close: Color(0xFFB26A00),
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const LogoTitle('Ready for Review')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? LoadError(
              error: _error!,
              onRetry: () {
                setState(() => _loading = true);
                _load();
              },
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(8),
                  children: [
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'Scouts who have done everything for their next '
                          'rank except the Scoutmaster conference and board '
                          'of review, from the imported advancement records. '
                          '"Almost ready" means one or two other things are '
                          'left.',
                          style: TextStyle(color: AppTheme.scoutingWarmGray),
                        ),
                      ),
                    ),
                    if (_found.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Nobody is close to a conference or board right '
                          'now.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    for (final step in ReviewStep.values)
                      ..._section(
                        step,
                        _found.where((found) => found.step == step).toList(),
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  List<Widget> _section(ReviewStep step, List<ReviewCandidate> scouts) {
    if (scouts.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
        child: Row(
          children: [
            Icon(_icons[step], color: _colors[step]),
            const SizedBox(width: 8),
            Text(
              '${step.label} (${scouts.length})',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: _colors[step],
              ),
            ),
          ],
        ),
      ),
      for (final scout in scouts)
        Card(
          child: ListTile(
            title: Text(
              scout.name,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    if (scout.patrol.isNotEmpty) scout.patrol,
                    '${scout.rank.isEmpty ? 'No rank yet' : scout.rank} '
                        'to ${scout.nextRank}',
                  ].join(' - '),
                ),
                for (final item in scout.left) Text('Still needs: $item'),
                if (scout.note.isNotEmpty)
                  Text(
                    scout.note,
                    style: const TextStyle(fontStyle: FontStyle.italic),
                  ),
              ],
            ),
          ),
        ),
    ];
  }
}
