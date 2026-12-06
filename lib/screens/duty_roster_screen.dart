import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models/event_group.dart';
import '../services/branding_service.dart';
import '../services/duty_roster_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// Makes a fair campout duty roster for each patrol and prints it.
class DutyRosterScreen extends StatefulWidget {
  const DutyRosterScreen({
    super.key,
    required this.group,
    required this.patrols,
  });

  final EventGroup group;

  /// Patrol name to the scouts going, by name.
  final Map<String, List<String>> patrols;

  @override
  State<DutyRosterScreen> createState() => _DutyRosterScreenState();
}

class _DutyRosterScreenState extends State<DutyRosterScreen> {
  late final TextEditingController _meals = TextEditingController(
    text: DutyRosterService.defaultMeals(widget.group).join('\n'),
  );
  final TextEditingController _duties = TextEditingController(
    text: DutyRosterService.defaultDuties.join('\n'),
  );
  int? _seed;

  @override
  void dispose() {
    _meals.dispose();
    _duties.dispose();
    super.dispose();
  }

  List<String> _lines(TextEditingController controller) => controller.text
      .split('\n')
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();

  Map<String, List<MealDuties>> get _roster => DutyRosterService.generate(
    patrols: widget.patrols,
    meals: _lines(_meals),
    duties: _lines(_duties),
    seed: _seed,
  );

  Future<void> _print() async {
    try {
      final bytes = await DutyRosterService.buildPdf(
        group: widget.group,
        roster: _roster,
        duties: _lines(_duties),
        troopName: await BrandingService.loadTroopName() ?? '',
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'duty_roster.pdf',
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Printing failed: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final roster = _roster;
    final duties = DutyRosterService.jobsOf(_lines(_duties));
    return Scaffold(
      appBar: AppBar(
        title: LogoTitle('Duty Roster'),
        actions: [
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Print duty roster',
            onPressed: roster.isEmpty ? null : _print,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(8),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${widget.group.first.title}: ${widget.group.dateLabel}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.scoutingDarkBlue,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Jobs rotate through each patrol so everyone gets about the '
                    'same number. Edit the meals or jobs, one per line.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.scoutingWarmGray,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _meals,
                    minLines: 2,
                    maxLines: 8,
                    decoration: const InputDecoration(labelText: 'Meals'),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _duties,
                    minLines: 2,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: 'Jobs',
                      helperText:
                          'One per line. List a job twice for two '
                          'scouts, like Cleanup.',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => setState(
                      () => _seed = DateTime.now().millisecondsSinceEpoch,
                    ),
                    icon: const Icon(Icons.shuffle),
                    label: const Text('Shuffle'),
                  ),
                ],
              ),
            ),
          ),
          if (roster.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No scouts to put on the roster. Add scouts, or tick who is '
                'coming on the event\'s page.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.scoutingWarmGray),
              ),
            ),
          for (final entry in roster.entries)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.key} (${widget.patrols[entry.key]!.length})',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.scoutingDarkBlue,
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        columnSpacing: 18,
                        columns: [
                          const DataColumn(label: Text('Meal')),
                          for (final duty in duties)
                            DataColumn(label: Text(duty)),
                        ],
                        rows: [
                          for (final meal in entry.value)
                            DataRow(
                              cells: [
                                DataCell(Text(meal.meal)),
                                for (final duty in duties)
                                  DataCell(Text(meal.duties[duty] ?? '')),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
