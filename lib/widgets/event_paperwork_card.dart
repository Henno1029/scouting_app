import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models/event_group.dart';
import '../services/branding_service.dart';
import '../services/cloud/ai_relay.dart';
import '../services/permission_slip_service.dart';
import '../services/scan_sheet.dart';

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
    this.group,
    this.pickPhotos,
    this.readPhoto,
  });

  /// The event, for printing slips; without it there's no Print button.
  final EventGroup? group;

  /// For tests: photos instead of the file picker.
  final Future<List<Uint8List>> Function()? pickPhotos;

  /// For tests: reading a slip instead of the AI.
  final Future<({SlipReading? slip, AiTrouble trouble})> Function(
    Uint8List photo,
  )?
  readPhoto;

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

  /// While signed slips are being read: what's happening.
  String? _scanStatus;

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

  /// Who should hand in a slip: the Scouts going, or everyone until
  /// anyone is ticked.
  List<String> get _expected {
    final going = [
      for (final name in widget.scouts)
        if (widget.going.contains(name)) name,
    ];
    return going.isEmpty ? widget.scouts : going;
  }

  Future<void> _printSlips() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final logo = await BrandingService.loadTroopLogo();
      final bytes = await PermissionSlipService.buildPdf(
        group: widget.group!,
        scouts: _expected,
        cost: _paperwork.cost,
        troopName: await BrandingService.loadTroopName() ?? '',
        logoBytes: logo?.bytes,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'permission_slips.pdf',
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Printing failed: $error')),
      );
    }
  }

  /// Reads photos of signed slips and ticks Slip (and Paid, if the payment
  /// box is marked) for each one signed.
  Future<void> _scanSlips() async {
    ScanSheet.warmUp();
    final List<Uint8List> photos;
    try {
      photos = widget.pickPhotos != null
          ? await widget.pickPhotos!()
          : [
              for (final file in await FilePicker.pickFiles(
                type: FileType.image,
                dialogTitle: 'Photos of the signed slips',
              ))
                await file.readAsBytes(),
            ];
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Couldn't open the photos: $error")),
      );
      return;
    }
    if (photos.isEmpty || !mounted) return;
    final signed = <String>[];
    final unsigned = <String>[];
    final problems = <String>[];
    var paperwork = _paperwork;
    for (var i = 0; i < photos.length; i++) {
      setState(
        () => _scanStatus =
            'Reading slip ${i + 1} of ${photos.length}. '
            'This takes a few seconds a slip.',
      );
      Uint8List photo;
      try {
        photo = widget.pickPhotos != null
            ? photos[i]
            : await ScanSheet.preparePhoto(photos[i]);
      } catch (_) {
        problems.add("Photo ${i + 1} couldn't be opened.");
        continue;
      }
      final result = widget.readPhoto != null
          ? await widget.readPhoto!(photo)
          : await PermissionSlipService.readPage(photo, scouts: widget.scouts);
      if (!mounted) return;
      if (result.trouble == AiTrouble.helperOff ||
          result.trouble == AiTrouble.noHelper) {
        problems.add(
          result.trouble == AiTrouble.helperOff
              ? "This device has no AI and the troop computer is off. Try "
                    "again when it's on."
              : "This device has no AI and the troop hasn't set up a "
                    'computer for it. Scan from the computer with Ollama.',
        );
        break;
      }
      final slip = result.slip;
      if (slip == null) {
        problems.add("Couldn't read photo ${i + 1}.");
        continue;
      }
      if (!slip.signed) {
        unsigned.add(slip.scout);
        continue;
      }
      signed.add(slip.scout);
      final before = paperwork.of(slip.scout);
      paperwork = paperwork.withScout(
        slip.scout,
        before.copyWith(slip: true, paid: before.paid || slip.paid),
      );
    }
    setState(() => _scanStatus = null);
    if (signed.isNotEmpty) await _update(paperwork);
    if (!mounted) return;
    final missing = [
      for (final name in _expected)
        if (!paperwork.of(name).slip) name,
    ];
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permission slips scanned'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (signed.isNotEmpty)
                Text('Marked in (${signed.length}): ${signed.join(', ')}'),
              if (unsigned.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Not signed yet, so not marked: ${unsigned.join(', ')}',
                  style: const TextStyle(color: AppTheme.scoutingRed),
                ),
              ],
              for (final problem in problems) ...[
                const SizedBox(height: 8),
                Text(problem),
              ],
              const SizedBox(height: 8),
              Text(
                missing.isEmpty
                    ? 'Every slip is in.'
                    : 'Still missing (${missing.length}): ${missing.join(', ')}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Check the ticks against the slips; you can change any of '
                'them on the card.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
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
              if (widget.canEdit &&
                  widget.group != null &&
                  widget.scouts.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _printSlips,
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('Print slips'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _scanStatus == null ? _scanSlips : null,
                      icon: const Icon(Icons.document_scanner_outlined),
                      label: const Text('Scan signed slips'),
                    ),
                  ],
                ),
                if (_scanStatus != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const LinearProgressIndicator(),
                        const SizedBox(height: 4),
                        Text(_scanStatus!),
                      ],
                    ),
                  ),
              ],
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
