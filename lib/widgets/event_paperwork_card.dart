import 'package:flutter/material.dart';

import '../services/paperwork_service.dart';
import '../theme/app_theme.dart';

/// Permission slips and payments for one event: the cost per scout, and a
/// Slip and Paid box for each scout. Changes save as they're made.
class EventPaperworkCard extends StatefulWidget {
  const EventPaperworkCard({
    super.key,
    required this.eventId,
    required this.scouts,
    required this.canEdit,
    this.going = const {},
  });

  final String eventId;

  /// Everyone on the roster, in order.
  final List<String> scouts;

  /// Scouts ticked as coming; they're listed first.
  final Set<String> going;

  final bool canEdit;

  @override
  State<EventPaperworkCard> createState() => _EventPaperworkCardState();
}

class _EventPaperworkCardState extends State<EventPaperworkCard> {
  EventPaperwork _paperwork = const EventPaperwork();
  final TextEditingController _cost = TextEditingController();
  bool _loaded = false;
  bool _showAll = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cost.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final paperwork = await PaperworkService.load(widget.eventId);
    if (!mounted) return;
    setState(() {
      _paperwork = paperwork;
      _cost.text = paperwork.cost;
      _loaded = true;
    });
  }

  Future<void> _update(EventPaperwork paperwork) async {
    setState(() => _paperwork = paperwork);
    await PaperworkService.save(widget.eventId, paperwork);
  }

  /// Scouts coming, plus anyone with paperwork in; or everyone, if asked or
  /// if nobody is ticked as coming yet.
  List<String> get _listed {
    final relevant = widget.scouts
        .where(
          (name) => widget.going.contains(name) || !_paperwork.of(name).isEmpty,
        )
        .toList();
    if (_showAll || relevant.isEmpty) return widget.scouts;
    return relevant;
  }

  String _money(double amount) => amount == amount.roundToDouble()
      ? '\$${amount.toStringAsFixed(0)}'
      : '\$${amount.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final listed = _listed;
    final cost = _paperwork.costAmount;
    final count = listed.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Permission slips & payments',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.scoutingDarkBlue,
              ),
            ),
            if (!_loaded)
              const Padding(
                padding: EdgeInsets.all(12),
                child: LinearProgressIndicator(),
              )
            else ...[
              const SizedBox(height: 8),
              TextField(
                controller: _cost,
                enabled: widget.canEdit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Cost per scout',
                  prefixText: '\$ ',
                  hintText: 'Leave blank if free',
                  isDense: true,
                ),
                onChanged: (value) => _update(_paperwork.withCost(value)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  Chip(
                    avatar: const Icon(Icons.description_outlined, size: 18),
                    label: Text('Slips: ${_paperwork.slips} of $count'),
                  ),
                  Chip(
                    avatar: const Icon(Icons.payments_outlined, size: 18),
                    label: Text('Paid: ${_paperwork.paid} of $count'),
                  ),
                  if (cost != null && cost > 0)
                    Chip(
                      label: Text(
                        '${_money(cost * _paperwork.paid)} of '
                        '${_money(cost * count)} collected',
                      ),
                    ),
                ],
              ),
              if (widget.scouts.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('No scouts yet. Add them on the Scout Page.'),
                )
              else ...[
                const SizedBox(height: 4),
                const Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Scout',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        'Slip',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        'Paid',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                for (final name in listed) _row(name),
                if (listed.length != widget.scouts.length || _showAll)
                  TextButton(
                    onPressed: () => setState(() => _showAll = !_showAll),
                    child: Text(
                      _showAll
                          ? 'Show only scouts coming or with paperwork in'
                          : 'Show all ${widget.scouts.length} scouts',
                    ),
                  ),
              ],
              const SizedBox(height: 4),
              const Text(
                'Lists the scouts ticked as coming, and anyone with a slip '
                'or payment in. Changes save as you tick them.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.scoutingWarmGray,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(String name) {
    final paperwork = _paperwork.of(name);
    return Row(
      children: [
        Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
        SizedBox(
          width: 52,
          child: Checkbox(
            value: paperwork.slip,
            semanticLabel: 'Permission slip from $name',
            onChanged: widget.canEdit
                ? (value) => _update(
                    _paperwork.withScout(
                      name,
                      paperwork.copyWith(slip: value ?? false),
                    ),
                  )
                : null,
          ),
        ),
        SizedBox(
          width: 52,
          child: Checkbox(
            value: paperwork.paid,
            semanticLabel: '$name paid',
            onChanged: widget.canEdit
                ? (value) => _update(
                    _paperwork.withScout(
                      name,
                      paperwork.copyWith(paid: value ?? false),
                    ),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}
