import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models/event_group.dart';
import '../services/branding_service.dart';
import '../services/packing_list_service.dart';
import '../services/permission_service.dart';
import '../services/weather_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// What each Scout should bring to an event, to change and print.
class PackingListScreen extends StatefulWidget {
  const PackingListScreen({super.key, required this.group});

  final EventGroup group;

  @override
  State<PackingListScreen> createState() => _PackingListScreenState();
}

class _PackingListScreenState extends State<PackingListScreen> {
  PackingChanges _changes = const PackingChanges();
  EventWeather? _weather;
  bool _loading = true;

  bool get _canEdit => PermissionService.state.value.canEdit;

  List<DayForecast> get _forecast => _weather?.days ?? const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final changes = await PackingListService.load(widget.group.id);
    if (!mounted) return;
    setState(() {
      _changes = changes;
      _loading = false;
    });
    // The forecast can add rain or cold-weather things when it arrives.
    final weather = await WeatherService.forEvent(widget.group);
    if (mounted) setState(() => _weather = weather);
  }

  Future<void> _save(PackingChanges changes) async {
    setState(() => _changes = changes);
    await PackingListService.save(widget.group.id, changes);
  }

  Future<void> _add() async {
    final name = TextEditingController();
    var category = PackingListService.extras;
    final added = await showDialog<PackItem>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Add to the list'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'What to bring'),
              ),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: const InputDecoration(labelText: 'Section'),
                items: [
                  for (final section in PackingListService.categories)
                    DropdownMenuItem(value: section, child: Text(section)),
                ],
                onChanged: (value) =>
                    setDialog(() => category = value ?? category),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                name.text.trim().isEmpty
                    ? null
                    : (category: category, name: name.text.trim()),
              ),
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );
    name.dispose();
    if (added == null) return;
    await _save(
      PackingChanges(
        added: [..._changes.added, added],
        removed: _changes.removed,
      ),
    );
  }

  Future<void> _remove(PackItem item) async {
    final wasAdded = _changes.added.contains(item);
    await _save(
      PackingChanges(
        added: [
          for (final other in _changes.added)
            if (other != item) other,
        ],
        removed: wasAdded ? _changes.removed : {..._changes.removed, item.name},
      ),
    );
  }

  Future<void> _print() async {
    try {
      final logo = await BrandingService.loadTroopLogo();
      final bytes = await PackingListService.buildPdf(
        group: widget.group,
        items: PackingListService.listFor(
          widget.group,
          _changes,
          forecast: _forecast,
        ),
        warnings: _weather?.warnings ?? const [],
        troopName: await BrandingService.loadTroopName() ?? '',
        logoBytes: logo?.bytes,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'packing_list.pdf',
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Printing failed: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = _canEdit;
    final items = PackingListService.listFor(
      widget.group,
      _changes,
      forecast: _forecast,
    );
    final nights = PackingListService.nightsOf(widget.group);
    final sections = <String, List<PackItem>>{};
    for (final item in items) {
      sections.putIfAbsent(item.category, () => []).add(item);
    }
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Packing List'),
        actions: [
          IconButton(
            icon: const Icon(Icons.print_outlined),
            tooltip: 'Print the packing list',
            onPressed: _loading ? null : _print,
          ),
          if (canEdit && _changes.removed.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.restore),
              tooltip: 'Put back what was taken off',
              onPressed: () => _save(PackingChanges(added: _changes.added)),
            ),
        ],
      ),
      floatingActionButton: canEdit && !_loading
          ? FloatingActionButton.extended(
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
                  children: [
                    Text(
                      [
                        '${widget.group.first.title}, '
                            '${nights == 0
                                ? 'a day trip'
                                : nights == 1
                                ? '1 night'
                                : '$nights nights'}.',
                        if (_weather == null)
                          'Checking the forecast...'
                        else if (_forecast.isEmpty)
                          'No forecast yet, so this guesses from the time of year.'
                        else
                          'Uses the forecast: '
                              '${_forecast.map((d) => d.low).reduce((a, b) => a < b ? a : b).round()}° to '
                              '${_forecast.map((d) => d.high).reduce((a, b) => a > b ? a : b).round()}°.',
                      ].join(' '),
                      style: const TextStyle(color: AppTheme.scoutingWarmGray),
                    ),
                    for (final warning
                        in _weather?.warnings ?? const <WeatherWarning>[])
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          warning.text,
                          style: TextStyle(
                            color: warning.serious
                                ? AppTheme.scoutingRed
                                : AppTheme.scoutingBlue,
                          ),
                        ),
                      ),
                    for (final entry in sections.entries)
                      Card(
                        margin: const EdgeInsets.only(top: 10),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  6,
                                  16,
                                  2,
                                ),
                                child: Text(
                                  entry.key,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.scoutingBlue,
                                  ),
                                ),
                              ),
                              for (final item in entry.value)
                                ListTile(
                                  dense: true,
                                  leading: const Icon(
                                    Icons.check_box_outline_blank,
                                    size: 20,
                                  ),
                                  title: Text(item.name),
                                  trailing: canEdit
                                      ? IconButton(
                                          tooltip: 'Take off the list',
                                          icon: const Icon(
                                            Icons.close,
                                            size: 18,
                                          ),
                                          onPressed: () => _remove(item),
                                        )
                                      : null,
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
