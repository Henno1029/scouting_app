import 'package:flutter/material.dart';

import '../models/event_group.dart';
import '../screens/health_forms_screen.dart';
import '../services/health_form_service.dart';
import '../theme/app_theme.dart';

/// Lists Scouts going to an event whose health forms are missing or will
/// have run out by then. Shows nothing when everyone's forms are good.
class EventHealthFormsWarning extends StatefulWidget {
  const EventHealthFormsWarning({
    super.key,
    required this.group,
    required this.going,
  });

  final EventGroup group;

  /// The Scouts ticked as going.
  final Set<String> going;

  @override
  State<EventHealthFormsWarning> createState() =>
      _EventHealthFormsWarningState();
}

class _EventHealthFormsWarningState extends State<EventHealthFormsWarning> {
  Map<String, HealthForms>? _forms;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final forms = await HealthFormService.load();
    if (mounted) setState(() => _forms = forms);
  }

  @override
  Widget build(BuildContext context) {
    final forms = _forms;
    // Not tracking forms yet, or nobody going: nothing to say.
    if (forms == null || forms.isEmpty || widget.going.isEmpty) {
      return const SizedBox.shrink();
    }
    final problems = HealthFormService.problemsFor(
      widget.group,
      widget.going.toList()..sort(),
      forms,
    );
    if (problems.isEmpty) return const SizedBox.shrink();
    return Card(
      color: AppTheme.scoutingRed.withValues(alpha: 0.06),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.medical_information_outlined,
                  color: AppTheme.scoutingRed,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Health forms needed',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppTheme.scoutingRed,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final problem in problems)
              Text(
                '${problem.scout}: ${problem.part} '
                '${problem.status == FormStatus.missing ? 'not on file' : 'will have run out'}',
              ),
            if (HealthFormService.needsPartC(widget.group))
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'This event is over 72 hours, so Part C is needed too.',
                  style: TextStyle(color: AppTheme.scoutingWarmGray),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const HealthFormsScreen(),
                    ),
                  );
                  _load();
                },
                child: const Text('Open Health Forms'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
