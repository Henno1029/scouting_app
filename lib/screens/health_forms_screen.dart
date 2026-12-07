import 'package:flutter/material.dart';

import '../services/health_form_service.dart';
import '../services/permission_service.dart';
import '../services/scout_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// When each Scout's health form parts were done, and which run out soon.
class HealthFormsScreen extends StatefulWidget {
  const HealthFormsScreen({super.key, this.now});

  /// For tests: today.
  final DateTime? now;

  @override
  State<HealthFormsScreen> createState() => _HealthFormsScreenState();
}

class _HealthFormsScreenState extends State<HealthFormsScreen> {
  Map<String, HealthForms> _forms = {};
  List<String> _scouts = [];
  bool _loading = true;
  bool _onlyAttention = false;

  DateTime get _today => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final scouts = [
      for (final scout in await ScoutService.load())
        if ((scout['name'] ?? '').isNotEmpty) scout['name']!,
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final forms = await HealthFormService.load();
    if (!mounted) return;
    setState(() {
      _scouts = scouts;
      _forms = forms;
      _loading = false;
    });
  }

  Future<void> _pick(String scout, {required bool partC}) async {
    final current = _forms[scout] ?? const HealthForms();
    final was = partC ? current.partC : current.partsAB;
    final picked = await showDatePicker(
      context: context,
      initialDate: was ?? _today,
      firstDate: DateTime(_today.year - 3),
      lastDate: _today,
      helpText: partC
          ? 'Date of the Part C physical for $scout'
          : 'Date Parts A and B were signed for $scout',
    );
    if (picked == null) return;
    final updated = partC
        ? HealthForms(partsAB: current.partsAB, partC: picked)
        : HealthForms(partsAB: picked, partC: current.partC);
    setState(() => _forms = {..._forms, scout: updated});
    await HealthFormService.save(_forms);
  }

  Color _color(FormStatus status) => switch (status) {
    FormStatus.ok => const Color(0xFF2E7D32),
    FormStatus.expiring => const Color(0xFFB26A00),
    FormStatus.expired => AppTheme.scoutingRed,
    FormStatus.missing => AppTheme.scoutingWarmGray,
  };

  String _date(DateTime date) => '${date.month}/${date.day}/${date.year}';

  Widget _chip(String scout, String part, DateTime? date, bool canEdit) {
    final status = HealthFormService.status(date, _today);
    final color = _color(status);
    return ActionChip(
      avatar: Icon(
        status == FormStatus.ok
            ? Icons.check_circle
            : status == FormStatus.missing
            ? Icons.help_outline
            : Icons.warning_amber,
        color: color,
        size: 18,
      ),
      label: Text(
        date == null
            ? '$part: none'
            : '$part: ${status == FormStatus.expired ? 'ran out' : 'good to'} '
                  '${_date(HealthFormService.expiresOn(date))}',
        style: TextStyle(color: color),
      ),
      side: BorderSide(color: color.withValues(alpha: 0.5)),
      tooltip: canEdit ? 'Set the date for $part' : null,
      onPressed: canEdit ? () => _pick(scout, partC: part == 'Part C') : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = PermissionService.state.value.canEdit;
    final counts = HealthFormService.counts(_scouts, _forms, _today);
    bool attention(String scout) =>
        HealthFormService.status(
          _forms[scout]?.partsAB,
          _today,
        ).needsAttention ||
        HealthFormService.status(_forms[scout]?.partC, _today).needsAttention;
    final shown = _onlyAttention ? _scouts.where(attention).toList() : _scouts;
    return Scaffold(
      appBar: AppBar(title: const LogoTitle('Health Forms')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              counts.expired == 0 && counts.expiring == 0
                                  ? 'No forms have run out.'
                                  : [
                                      if (counts.expired > 0)
                                        '${counts.expired} Scout'
                                            '${counts.expired == 1 ? ' has' : 's have'} '
                                            'a form that ran out.',
                                      if (counts.expiring > 0)
                                        '${counts.expiring} '
                                            '${counts.expiring == 1 ? 'runs' : 'run'} '
                                            'out within 30 days.',
                                    ].join(' '),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Parts A and B are needed for every event; '
                              'Part C (the physical) for events over 72 '
                              'hours. Each is good for 12 months. Enter the '
                              'date on the form: the forms themselves stay '
                              'with the leaders.',
                              style: TextStyle(
                                color: AppTheme.scoutingWarmGray,
                              ),
                            ),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: _onlyAttention,
                              onChanged: (value) =>
                                  setState(() => _onlyAttention = value),
                              title: const Text('Only show ones to fix'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (shown.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          _scouts.isEmpty
                              ? 'Add Scouts on the Scout Page first.'
                              : 'Every form is up to date.',
                        ),
                      ),
                    for (final scout in shown)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                scout,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  _chip(
                                    scout,
                                    'Parts A & B',
                                    _forms[scout]?.partsAB,
                                    canEdit,
                                  ),
                                  _chip(
                                    scout,
                                    'Part C',
                                    _forms[scout]?.partC,
                                    canEdit,
                                  ),
                                ],
                              ),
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
