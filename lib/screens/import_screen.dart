import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/backup_service.dart';
import '../services/csv_import_service.dart';
import '../services/event_service.dart';
import '../services/iar_parser.dart';
import '../services/permission_service.dart';
import '../services/ollama_classifier.dart';
import '../services/program_grid_parser.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

class ImportScreen extends StatefulWidget {
  const ImportScreen({super.key});

  @override
  _ImportScreenState createState() => _ImportScreenState();
}

class _ImportScreenState extends State<ImportScreen> {
  ImportTarget _target = CsvImportService.offered.first;
  String? _fileName;
  CsvTable _parsed = CsvTable.empty;
  CsvTable _table = CsvTable.empty;
  Map<String, String> _mapping = {};

  // Program Grid state.
  List<List<String>> _gridRows = const [];
  ProgramGridLayout _gridLayout = const ProgramGridLayout();
  List<ProgramEventDraft> _gridDrafts = const [];
  bool _useAi = false;
  bool _aiBusy = false;
  String _aiModel = 'qwen3:8b';
  String _classifyStatus = '';

  /// The file picked, kept so changing the report type re-reads it.
  String? _content;

  /// True when a Program Calendar file is a plain list of dates and titles
  /// rather than the planning grid, so it uses the column mapper.
  bool _flatCalendar = false;

  bool get _isGrid => _target.isGridLayout && !_flatCalendar;

  static const List<String> _models = [
    'qwen3:8b',
    'qwen3:14b',
    'llama3.1',
    'gemma3:12b',
    'deepseek-r1:14b',
  ];

  void _setTarget(ImportTarget target) {
    setState(() {
      _target = target;
      _readContent();
    });
  }

  Future<void> _pickFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['csv', 'txt', 'tsv'],
      dialogTitle: 'Select report CSV',
    );
    if (file == null) return;
    final content = utf8.decode(await file.readAsBytes(), allowMalformed: true);
    _parse(file.name, content);
  }

  void _parse(String name, String content) {
    setState(() {
      _fileName = name;
      _content = content;
      _readContent();
    });
  }

  /// Reads the picked file for the chosen report type.
  void _readContent() {
    _gridRows = const [];
    _gridDrafts = const [];
    _classifyStatus = '';
    _flatCalendar = false;
    final content = _content;
    if (content == null) {
      _parsed = CsvTable.empty;
      _table = CsvTable.empty;
      _mapping = {};
      return;
    }
    final rows = CsvImportService.decodeRows(content);
    if (_target.id == 'iar') {
      // One scout's Individual Advancement Record, turned into rows.
      final converted = IarParser.toRows(rows);
      _parsed = CsvTable(
        headers: converted.first,
        rows: converted.skip(1).toList(),
      );
    } else {
      _parsed = CsvImportService.parse(content);
    }
    if (_target.isGridLayout) {
      final plainList =
          !ProgramGridParser.hasGridHeader(rows) &&
          CsvImportService.missingRequired(
            _target,
            CsvImportService.autoMap(_target, _parsed.headers),
          ).isEmpty;
      if (plainList) {
        _flatCalendar = true;
      } else {
        _gridRows = rows;
        _gridLayout = ProgramGridParser.detect(rows);
      }
    }
    _applyTargetRows();
  }

  void _applyTargetRows() {
    if (_isGrid) {
      if (_gridRows.isNotEmpty) {
        _applyGrid();
      } else {
        _table = CsvTable.empty;
      }
    } else {
      _table = _parsed;
    }
    _mapping = CsvImportService.autoMap(_target, _table.headers);
  }

  void _applyGrid() {
    final drafts = ProgramTypeClassifier.applyKeywords(
      ProgramGridParser.parse(_gridRows, layout: _gridLayout),
    );
    _gridDrafts = drafts;
    _table = _draftsTable(drafts);
  }

  CsvTable _draftsTable(List<ProgramEventDraft> drafts) {
    return CsvTable(
      headers: const ['Date', 'Title', 'Type', 'Location', 'Notes'],
      rows: drafts
          .map(
            (d) => [
              d.date == null
                  ? ''
                  : '${d.date!.month}/${d.date!.day}/${d.date!.year}',
              d.title,
              d.type,
              d.location,
              d.notes,
            ],
          )
          .toList(),
    );
  }

  List<MapEntry<String, int>> _gridTypeCounts() {
    final counts = <String, int>{};
    for (final draft in _gridDrafts) {
      counts[draft.type] = (counts[draft.type] ?? 0) + 1;
    }
    final entries = counts.entries.toList()
      ..sort((a, b) {
        final byCount = b.value.compareTo(a.value);
        return byCount != 0 ? byCount : a.key.compareTo(b.key);
      });
    return entries;
  }

  /// Preview rows sampled across every detected type so the table never looks
  /// like it only contains meetings.
  List<List<String>> _gridPreviewRows({int perType = 2}) {
    final typeIndex = _table.headers.indexOf('Type');
    final seen = <String, int>{};
    final rows = <List<String>>[];
    for (final row in _table.rows) {
      final type = typeIndex >= 0 && typeIndex < row.length
          ? row[typeIndex]
          : '';
      final count = seen[type] ?? 0;
      if (count >= perType) continue;
      seen[type] = count + 1;
      rows.add(row);
    }
    return rows;
  }

  Widget _typeSummary() {
    final counts = _gridTypeCounts();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final entry in counts)
          Chip(
            label: Text('${entry.key} ${entry.value}'),
            backgroundColor: AppTheme.eventTypeColor(entry.key),
            side: BorderSide(
              color: AppTheme.scoutingWarmGray.withValues(alpha: 0.3),
            ),
            labelStyle: const TextStyle(
              fontSize: 12,
              color: AppTheme.scoutingDarkBlue,
              fontWeight: FontWeight.w600,
            ),
            visualDensity: VisualDensity.compact,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
      ],
    );
  }

  List<String> _gridHeaders() {
    if (_gridRows.isNotEmpty &&
        _gridLayout.headerRow >= 0 &&
        _gridLayout.headerRow < _gridRows.length) {
      return _gridRows[_gridLayout.headerRow];
    }
    return _parsed.headers;
  }

  List<String> _mappedHeaders() {
    final headers = <String>[];
    for (final field in _target.fields) {
      final header = _mapping[field.key];
      if (header != null && header.isNotEmpty && !headers.contains(header)) {
        headers.add(header);
      }
    }
    return headers;
  }

  Future<void> _runAiClassification() async {
    if (_gridDrafts.isEmpty) return;
    setState(() {
      _aiBusy = true;
      _classifyStatus = 'Asking local Ollama (${_aiModel})…';
    });
    final classifier = OllamaTypeClassifier(model: _aiModel);
    final seen = <String>{};
    final uniqueTitles = <String>[
      for (final d in _gridDrafts)
        if (d.title.trim().isNotEmpty && seen.add(d.title.trim()))
          d.title.trim(),
    ];
    final types = await classifier.classifyTitles(uniqueTitles);
    if (!mounted) return;
    setState(() {
      _aiBusy = false;
      if (types.isEmpty) {
        _classifyStatus =
            "Couldn't reach the AI on this computer or the troop's computer "
            '— kept keyword-based types.';
      } else {
        _gridDrafts = ProgramTypeClassifier.applyKeywords([
          for (final d in _gridDrafts)
            d.copyWith(type: types[d.title] ?? d.type),
        ]);
        _table = _draftsTable(_gridDrafts);
        _mapping = CsvImportService.autoMap(_target, _table.headers);
        _classifyStatus = 'Refined ${types.length} types with local AI.';
      }
    });
  }

  Future<void> _import() async {
    if (_table.isEmpty) {
      _showSnack('Choose a CSV file first.');
      return;
    }
    final missing = CsvImportService.missingRequired(_target, _mapping);
    if (missing.isNotEmpty) {
      _showSnack('Missing required columns: ${missing.join(', ')}');
      return;
    }
    final records = CsvImportService.apply(_table, _mapping);
    if (records.isEmpty) {
      _showSnack('No data rows found in the file.');
      return;
    }
    final result = await CsvImportService.save(
      _target,
      _fileName ?? 'untitled.csv',
      records,
    );

    if (_target.isGridLayout) {
      await EventService.clearDeletedImports(_target.storageKey);
    }
    var message = result.added == result.total
        ? 'Imported ${result.added} ${_target.label} records'
        : 'Imported ${result.added} new ${_target.label} records (${result.total} total)';
    if (result.scoutsAdded > 0) {
      message +=
          ' • Created ${result.scoutsAdded} '
          '${result.scoutsAdded == 1 ? 'scout' : 'scouts'} from the roster';
    }
    if (_isGrid) {
      final breakdown = _gridTypeCounts()
          .map((entry) => '${entry.key} ${entry.value}')
          .join(', ');
      if (breakdown.isNotEmpty) {
        message += ' • $breakdown';
      }
    }
    _showSnack(message);
  }

  Future<void> _saveBackup() async {
    try {
      final now = DateTime.now();
      final saved = await FilePicker.saveFile(
        fileName: BackupService.fileName(now),
        bytes: await BackupService.export(now: now),
        mimeType: 'application/json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        dialogTitle: 'Save backup',
      );
      if (saved != null) _showSnack('Backup saved.');
    } catch (error) {
      _showSnack('Could not save the backup: $error');
    }
  }

  Future<void> _restoreBackup() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['json'],
      dialogTitle: 'Choose a backup',
    );
    if (file == null || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(
          'Everything in the app now, including scouts, imports, events, '
          'plans and branding, will be replaced with what is in '
          '"${file.name}". Save a backup first if you might want it back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Replace everything',
              style: TextStyle(color: AppTheme.scoutingRed),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final count = await BackupService.restore(await file.readAsBytes());
      // The backup brings its own users and permissions.
      await PermissionService.load();
      _showSnack('Restored $count saved items. Go back to see them.');
    } on FormatException catch (error) {
      _showSnack(error.message);
    } catch (error) {
      _showSnack('Could not restore the backup: $error');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  bool _isKnownHeader(String? value) =>
      value == null || value.isEmpty || _table.headers.contains(value);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: LogoTitle('Upload Data')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '1. What are you uploading?',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.scoutingDarkBlue,
                    ),
                  ),
                  const SizedBox(height: 4),
                  RadioGroup<String>(
                    groupValue: _target.id,
                    onChanged: (id) {
                      if (id != null) {
                        _setTarget(CsvImportService.targetById(id));
                      }
                    },
                    child: Column(
                      children: [
                        for (final target in CsvImportService.offered)
                          RadioListTile<String>(
                            value: target.id,
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            title: Text(
                              target.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(target.description),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '2. Choose the file',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.scoutingDarkBlue,
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _pickFile,
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Choose CSV file'),
                  ),
                  if (_fileName != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'File: $_fileName',
                      style: const TextStyle(color: AppTheme.scoutingWarmGray),
                    ),
                    if (!_isGrid) ...[
                      const SizedBox(height: 4),
                      const Text(
                        'Imports are merged by year — the calendar and PDF '
                        'filter by year.',
                        style: TextStyle(color: AppTheme.scoutingWarmGray),
                      ),
                    ],
                  ],
                  if (_isGrid && _gridRows.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Planning-calendar grid detected: '
                      '${_gridDrafts.length} events across '
                      '${_gridTypeCounts().length} types.',
                      style: const TextStyle(color: AppTheme.scoutingWarmGray),
                    ),
                    const SizedBox(height: 8),
                    _typeSummary(),
                  ],
                ],
              ),
            ),
          ),
          if (_table.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'Choose a file above to start. '
                  'Columns can be remapped after the file loads.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppTheme.scoutingWarmGray),
                ),
              ),
            ),
          if (_isGrid && _gridRows.isNotEmpty && _table.rows.isNotEmpty) ...[
            _buildGridLayoutCard(),
            _buildAiCard(),
          ],
          if (!_isGrid && _table.rows.isNotEmpty) ...[
            _buildMappingCard(),
            _buildPreviewCard(),
          ],
          if (_isGrid && _table.rows.isNotEmpty) ...[_buildGridPreviewCard()],
          if (_table.rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  onPressed: PermissionService.state.value.canEdit
                      ? _import
                      : null,
                  icon: const Icon(Icons.download_done),
                  label: Text('Import ${_target.label}'),
                ),
              ),
            ),
          _buildBackupCard(),
        ],
      ),
    );
  }

  Widget _buildBackupCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Backup and restore',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.scoutingDarkBlue,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Everything is stored in this browser, so clearing browser data '
              'erases it. Save a backup file now and then, and keep it safe: it '
              'holds every scout\'s records. Saving needs an Editor and '
              'restoring needs an Admin.',
              style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: PermissionService.state.value.canEdit
                      ? _saveBackup
                      : null,
                  icon: const Icon(Icons.save_alt),
                  label: const Text('Save backup'),
                ),
                OutlinedButton.icon(
                  onPressed: PermissionService.state.value.canAdmin
                      ? _restoreBackup
                      : null,
                  icon: const Icon(Icons.restore),
                  label: const Text('Restore backup'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _roleRow(String label, int index, void Function(int) onChanged) {
    final headers = _gridHeaders();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.scoutingDarkBlue,
            ),
          ),
        ),
        DropdownButtonFormField<int>(
          isExpanded: true,
          initialValue: index,
          decoration: const InputDecoration(isDense: true),
          items: [
            const DropdownMenuItem<int>(value: -1, child: Text('— Auto —')),
            for (var i = 0; i < headers.length; i++)
              DropdownMenuItem<int>(
                value: i,
                child: Text(headers[i].isNotEmpty ? headers[i] : 'Column $i'),
              ),
          ],
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
      ],
    );
  }

  void _setLayout(ProgramGridLayout layout) {
    setState(() {
      _gridLayout = layout;
      _applyGrid();
      _mapping = CsvImportService.autoMap(_target, _table.headers);
    });
  }

  void _setColumn(String role, int value) {
    switch (role) {
      case 'month':
        _setLayout(_gridLayout.copyWith(monthCol: value));
      case 'feature':
        _setLayout(_gridLayout.copyWith(featureCol: value));
      case 'camping':
        _setLayout(_gridLayout.copyWith(campingCol: value));
      case 'event':
        _setLayout(_gridLayout.copyWith(eventCol: value));
      case 'holiday':
        _setLayout(_gridLayout.copyWith(holidayCol: value));
      case 'service':
        _setLayout(_gridLayout.copyWith(serviceProjectCol: value));
      case 'special':
        _setLayout(_gridLayout.copyWith(specialEventCol: value));
      case 'tasks':
        _setLayout(_gridLayout.copyWith(tasksCol: value));
      case 'council':
        _setLayout(_gridLayout.copyWith(councilCol: value));
      case 'plc':
        _setLayout(_gridLayout.copyWith(plcCol: value));
      case 'committee':
        _setLayout(_gridLayout.copyWith(committeeCol: value));
      case 'roundtable':
        _setLayout(_gridLayout.copyWith(roundtableCol: value));
      case 'other':
        _setLayout(_gridLayout.copyWith(otherCol: value));
      case 'hunting':
        _setLayout(_gridLayout.copyWith(huntingCol: value));
      case 'oa':
        _setLayout(_gridLayout.copyWith(oaCol: value));
    }
  }

  void _setOffset(String role, int value) {
    if (role == 'dates') {
      _setLayout(_gridLayout.copyWith(dateRowOffset: value));
    } else {
      _setLayout(_gridLayout.copyWith(detailRowOffset: value));
    }
  }

  Widget _buildGridLayoutCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Program Grid layout',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.scoutingDarkBlue,
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    _setLayout(ProgramGridParser.detect(_gridRows));
                  },
                  icon: const Icon(Icons.autorenew, size: 18),
                  label: const Text('Auto-detect'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Choose what each column means in the sheet, then pick which '
              'row below each month name holds the week dates and which row '
              'holds the activity names.',
              style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
            ),
            const SizedBox(height: 12),
            _roleRow(
              'Month column',
              _gridLayout.monthCol,
              (value) => _setColumn('month', value),
            ),
            _roleRow(
              'Program Feature column',
              _gridLayout.featureCol,
              (value) => _setColumn('feature', value),
            ),
            for (var w = 0; w < _gridLayout.weekCols.length; w++)
              _roleRow('Week ${w + 1} date column', _gridLayout.weekCols[w], (
                value,
              ) {
                final cols = List<int>.from(_gridLayout.weekCols);
                cols[w] = value;
                _setLayout(_gridLayout.copyWith(weekCols: cols));
              }),
            _roleRow(
              'Camping column',
              _gridLayout.campingCol,
              (value) => _setColumn('camping', value),
            ),
            _roleRow(
              'Event column',
              _gridLayout.eventCol,
              (value) => _setColumn('event', value),
            ),
            _roleRow(
              'Holiday column',
              _gridLayout.holidayCol,
              (value) => _setColumn('holiday', value),
            ),
            _roleRow(
              'Service Project column',
              _gridLayout.serviceProjectCol,
              (value) => _setColumn('service', value),
            ),
            _roleRow(
              'Special Event column',
              _gridLayout.specialEventCol,
              (value) => _setColumn('special', value),
            ),
            _roleRow(
              'Tasks column',
              _gridLayout.tasksCol,
              (value) => _setColumn('tasks', value),
            ),
            _roleRow(
              'Council Activity column',
              _gridLayout.councilCol,
              (value) => _setColumn('council', value),
            ),
            _roleRow(
              'PLC column',
              _gridLayout.plcCol,
              (value) => _setColumn('plc', value),
            ),
            _roleRow(
              'Committee column',
              _gridLayout.committeeCol,
              (value) => _setColumn('committee', value),
            ),
            _roleRow(
              'Roundtable column',
              _gridLayout.roundtableCol,
              (value) => _setColumn('roundtable', value),
            ),
            _roleRow(
              'Other column',
              _gridLayout.otherCol,
              (value) => _setColumn('other', value),
            ),
            _roleRow(
              'Hunting column',
              _gridLayout.huntingCol,
              (value) => _setColumn('hunting', value),
            ),
            _roleRow(
              'OA column',
              _gridLayout.oaCol,
              (value) => _setColumn('oa', value),
            ),
            const SizedBox(height: 8),
            _offsetRow(
              'Week dates row (below the month row)',
              _gridLayout.dateRowOffset,
              (value) => _setOffset('dates', value),
              options: const [0, 1, 2],
              labels: const ['Same row', '1 row below', '2 rows below'],
            ),
            _offsetRow(
              'Activity names row (below the month row)',
              _gridLayout.detailRowOffset,
              (value) => _setOffset('activity', value),
              options: const [1, 2],
              labels: const ['1 row below', '2 rows below'],
            ),
          ],
        ),
      ),
    );
  }

  Widget _offsetRow(
    String label,
    int value,
    void Function(int) onChanged, {
    required List<int> options,
    required List<String> labels,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: DropdownButtonFormField<int>(
        isExpanded: true,
        initialValue: value,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          for (var i = 0; i < options.length; i++)
            DropdownMenuItem<int>(value: options[i], child: Text(labels[i])),
        ],
        onChanged: (selected) {
          if (selected != null) onChanged(selected);
        },
      ),
    );
  }

  Widget _buildAiCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Event type detection',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.scoutingDarkBlue,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Types are detected from the sheet columns with smart keywords '
              '(Court of Honor, Campout, Service, Fundraiser, Swim, …). '
              'You can also refine them with your local Ollama model — scout '
              'data never leaves this machine.',
              style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Refine types with local Ollama'),
              value: _useAi,
              onChanged: (value) => setState(() => _useAi = value),
            ),
            if (_useAi) ...[
              DropdownButtonFormField<String>(
                initialValue: _aiModel,
                decoration: const InputDecoration(
                  labelText: 'Model',
                  isDense: true,
                ),
                items: [
                  for (final model in _models)
                    DropdownMenuItem<String>(value: model, child: Text(model)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _aiModel = value);
                },
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: _aiBusy ? null : _runAiClassification,
                  icon: _aiBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(_aiBusy ? 'Classifying…' : 'Classify types now'),
                ),
              ),
              if (_classifyStatus.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  _classifyStatus,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.scoutingWarmGray,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildMappingCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Column mapping',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.scoutingDarkBlue,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Map each field to the matching column in the file.',
              style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
            ),
            const SizedBox(height: 12),
            for (final field in _target.fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 150,
                      child: Text(
                        field.required ? '${field.label} *' : field.label,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.scoutingDarkBlue,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _mapping[field.key] ?? '',
                            icon: const Icon(Icons.arrow_drop_down),
                            isExpanded: true,
                            isDense: true,
                            items: [
                              const DropdownMenuItem<String>(
                                value: '',
                                child: Text(
                                  '— Ignore —',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ..._table.headers.map((header) {
                                return DropdownMenuItem<String>(
                                  value: header,
                                  child: Text(
                                    header,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              }),
                            ],
                            onChanged: (value) {
                              if (value == '' || _isKnownHeader(value)) {
                                setState(() {
                                  _mapping[field.key] = value ?? '';
                                });
                              }
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildGridPreviewCard() {
    final headers = _mappedHeaders();
    if (headers.isEmpty) return const SizedBox.shrink();
    final previewRows = _gridPreviewRows();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Preview',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.scoutingDarkBlue,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Every event type found in the sheet is imported to the calendar.',
              style: TextStyle(fontSize: 12, color: AppTheme.scoutingWarmGray),
            ),
            const SizedBox(height: 8),
            _typeSummary(),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: headers
                    .map((header) => DataColumn(label: Text(header)))
                    .toList(),
                rows: previewRows.map((row) {
                  return DataRow(
                    cells: headers.map((header) {
                      final index = _table.headers.indexOf(header);
                      final value = index >= 0 && index < row.length
                          ? row[index]
                          : '';
                      final shown = value.length > 30
                          ? '${value.substring(0, 30)}…'
                          : value;
                      return DataCell(Text(shown));
                    }).toList(),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Showing ${previewRows.length} sampled rows (2 per type) of '
              '${_table.rows.length} total events',
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.scoutingWarmGray,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPreviewCard() {
    final headers = _mappedHeaders();
    final previewRows = _table.rows.take(5).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Preview',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.scoutingDarkBlue,
              ),
            ),
            const SizedBox(height: 8),
            if (headers.isEmpty)
              const Text(
                'No columns mapped yet',
                style: TextStyle(color: AppTheme.scoutingWarmGray),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: headers
                      .map((header) => DataColumn(label: Text(header)))
                      .toList(),
                  rows: previewRows.map((row) {
                    return DataRow(
                      cells: headers.map((header) {
                        final index = _table.headers.indexOf(header);
                        final value = index >= 0 && index < row.length
                            ? row[index]
                            : '';
                        final shown = value.length > 30
                            ? '${value.substring(0, 30)}…'
                            : value;
                        return DataCell(Text(shown));
                      }).toList(),
                    );
                  }).toList(),
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'Showing first ${previewRows.length} of ${_table.rows.length} rows',
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.scoutingWarmGray,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
