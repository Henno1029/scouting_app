import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../services/branding_service.dart';
import '../services/gear_label_service.dart';

import '../services/gear_service.dart';
import '../services/permission_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';

/// The troop's gear and trailer: what there is, who has it, and what needs
/// fixing.
class GearScreen extends StatefulWidget {
  const GearScreen({super.key, this.pickPhoto});

  /// For tests: a photo instead of the camera.
  final Future<Uint8List?> Function()? pickPhoto;

  @override
  State<GearScreen> createState() => _GearScreenState();
}

enum _Show { all, out, repair }

class _GearScreenState extends State<GearScreen> {
  List<GearItem> _items = [];
  bool _loading = true;
  String _search = '';
  _Show _show = _Show.all;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await GearService.load();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _put(GearItem item) async {
    await GearService.put(item);
    await _load();
  }

  Future<void> _edit([GearItem? item]) async {
    final saved = await showDialog<GearItem>(
      context: context,
      builder: (_) => GearDialog(item: item),
    );
    if (saved != null) await _put(saved);
  }

  Future<void> _checkOut(GearItem item) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _CheckOutDialog(item: item.name),
    );
    if (name == null || name.trim().isEmpty) return;
    await _put(item.copyWith(checkedOutTo: name.trim()));
  }

  Future<void> _printLabels() async {
    final items = _items
        .where((item) => item.condition != GearCondition.retired)
        .toList();
    if (items.isEmpty) {
      _snack('Add gear first.');
      return;
    }
    try {
      final bytes = await GearLabelService.buildPdf(
        items: items,
        troopName: await BrandingService.loadTroopName() ?? '',
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'gear_labels.pdf',
      );
    } catch (error) {
      _snack('Printing failed: $error');
    }
  }

  /// Reads a gear label's QR code from a photo, then offers what to do.
  Future<void> _scanLabel() async {
    Uint8List? photo;
    try {
      if (widget.pickPhoto != null) {
        photo = await widget.pickPhoto!();
      } else {
        final file = await FilePicker.pickFile(
          type: FileType.image,
          dialogTitle: 'Photo of a gear label',
        );
        photo = file == null ? null : await file.readAsBytes();
      }
    } catch (error) {
      _snack("Couldn't open the photo: $error");
      return;
    }
    if (photo == null || !mounted) return;
    String? code;
    try {
      code = await GearLabelService.readCode(photo);
    } catch (_) {
      code = null;
    }
    if (!mounted) return;
    if (code == null) {
      _snack(
        "Couldn't find a QR code. Get closer, so the label fills most of the "
        'photo, in good light.',
      );
      return;
    }
    final id = GearLabelService.idIn(code);
    final item = _items.where((item) => item.id == id).firstOrNull;
    if (item == null) {
      _snack(
        id == null
            ? "That QR code isn't a Troop Manager gear label."
            : 'That gear is no longer in the inventory.',
      );
      return;
    }
    await _scanned(item);
  }

  /// What to do with a scanned piece of gear.
  Future<void> _scanned(GearItem item) async {
    final canEdit = PermissionService.state.value.canEdit;
    final repair = item.condition == GearCondition.needsRepair;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: const Icon(
                Icons.qr_code_2,
                size: 36,
                color: AppTheme.scoutingBlue,
              ),
              title: Text(
                item.name,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                [
                  if (item.category.isNotEmpty) item.category,
                  item.isOut
                      ? 'Checked out to ${item.checkedOutTo}'
                      : 'In the trailer',
                  if (item.condition != GearCondition.good)
                    item.condition.label,
                ].join(' - '),
              ),
            ),
            if (canEdit) ...[
              if (item.isOut)
                ListTile(
                  leading: const Icon(Icons.move_to_inbox_outlined),
                  title: const Text('Check it back in'),
                  onTap: () => Navigator.pop(context, 'return'),
                )
              else
                ListTile(
                  leading: const Icon(Icons.outbox_outlined),
                  title: const Text('Check it out'),
                  onTap: () => Navigator.pop(context, 'out'),
                ),
              ListTile(
                leading: Icon(
                  repair ? Icons.check_circle_outline : Icons.build_outlined,
                ),
                title: Text(repair ? "It's fixed" : 'It needs repair'),
                onTap: () =>
                    Navigator.pop(context, repair ? 'fixed' : 'repair'),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('An Editor or Admin can check gear in and out.'),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    switch (choice) {
      case 'out':
        await _checkOut(item);
      case 'return':
        await _put(item.copyWith(checkedOutTo: ''));
        _snack('${item.name} is back in the trailer.');
      case 'repair':
        await _put(item.copyWith(condition: GearCondition.needsRepair));
      case 'fixed':
        await _put(item.copyWith(condition: GearCondition.good));
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _remove(GearItem item) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${item.name}?'),
        content: const Text('It comes off the inventory.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await GearService.remove(item.id);
    await _load();
  }

  List<GearItem> get _shown {
    final query = _search.trim().toLowerCase();
    return _items.where((item) {
      if (_show == _Show.out && !item.isOut) return false;
      if (_show == _Show.repair &&
          item.condition != GearCondition.needsRepair) {
        return false;
      }
      if (query.isEmpty) return true;
      return [
        item.name,
        item.category,
        item.checkedOutTo,
        item.notes,
      ].any((text) => text.toLowerCase().contains(query));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = PermissionService.state.value.canEdit;
    final out = _items.where((item) => item.isOut).length;
    final repair = _items
        .where((item) => item.condition == GearCondition.needsRepair)
        .length;
    final byCategory = <String, List<GearItem>>{};
    for (final item in _shown) {
      byCategory
          .putIfAbsent(
            item.category.isEmpty ? 'Other' : item.category,
            () => [],
          )
          .add(item);
    }
    final categories = byCategory.keys.toList()..sort();
    return Scaffold(
      appBar: AppBar(
        title: const LogoTitle('Gear & Trailer'),
        actions: [
          IconButton(
            icon: const Icon(Icons.qr_code_scanner),
            tooltip: 'Scan a gear label',
            onPressed: _loading ? null : _scanLabel,
          ),
          if (canEdit)
            IconButton(
              icon: const Icon(Icons.print_outlined),
              tooltip: 'Print QR labels',
              onPressed: _loading ? null : _printLabels,
            ),
        ],
      ),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              onPressed: _edit,
              icon: const Icon(Icons.add),
              label: const Text('Add gear'),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: TextField(
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Find gear, or who has it',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (value) => setState(() => _search = value),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            label: Text('All (${_items.length})'),
                            selected: _show == _Show.all,
                            onSelected: (_) =>
                                setState(() => _show = _Show.all),
                          ),
                          ChoiceChip(
                            label: Text('Checked out ($out)'),
                            selected: _show == _Show.out,
                            onSelected: (_) =>
                                setState(() => _show = _Show.out),
                          ),
                          ChoiceChip(
                            label: Text('Needs repair ($repair)'),
                            selected: _show == _Show.repair,
                            onSelected: (_) =>
                                setState(() => _show = _Show.repair),
                          ),
                        ],
                      ),
                    ),
                    if (_items.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'No gear yet. Add the tents, stoves, lanterns and '
                          'everything else in the trailer.',
                          textAlign: TextAlign.center,
                        ),
                      )
                    else if (_shown.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'Nothing matches.',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    for (final category in categories) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
                        child: Text(
                          category,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.scoutingDarkBlue,
                          ),
                        ),
                      ),
                      for (final item in byCategory[category]!)
                        _tile(item, canEdit),
                    ],
                  ],
                ),
              ),
            ),
    );
  }

  Widget _tile(GearItem item, bool canEdit) {
    final repair = item.condition == GearCondition.needsRepair;
    final retired = item.condition == GearCondition.retired;
    return Card(
      child: ListTile(
        leading: Icon(
          retired
              ? Icons.block
              : repair
              ? Icons.build_circle_outlined
              : item.isOut
              ? Icons.outbox_outlined
              : Icons.inventory_2_outlined,
          color: retired
              ? AppTheme.scoutingWarmGray
              : repair
              ? AppTheme.scoutingRed
              : AppTheme.scoutingBlue,
        ),
        title: Text(
          item.quantity > 1 ? '${item.name} (x${item.quantity})' : item.name,
          style: TextStyle(
            decoration: retired ? TextDecoration.lineThrough : null,
          ),
        ),
        subtitle: Text(
          [
            item.isOut
                ? 'Checked out to ${item.checkedOutTo}'
                : 'In the trailer',
            if (item.condition != GearCondition.good) item.condition.label,
            if (item.notes.isNotEmpty) item.notes,
          ].join(' - '),
        ),
        trailing: canEdit
            ? PopupMenuButton<String>(
                tooltip: 'Gear options',
                onSelected: (choice) {
                  switch (choice) {
                    case 'out':
                      _checkOut(item);
                    case 'return':
                      _put(item.copyWith(checkedOutTo: ''));
                    case 'repair':
                      _put(item.copyWith(condition: GearCondition.needsRepair));
                    case 'fixed':
                      _put(item.copyWith(condition: GearCondition.good));
                    case 'edit':
                      _edit(item);
                    case 'remove':
                      _remove(item);
                  }
                },
                itemBuilder: (_) => [
                  if (item.isOut)
                    const PopupMenuItem(
                      value: 'return',
                      child: Text('Returned'),
                    )
                  else
                    const PopupMenuItem(value: 'out', child: Text('Check out')),
                  if (repair)
                    const PopupMenuItem(value: 'fixed', child: Text('Fixed'))
                  else
                    const PopupMenuItem(
                      value: 'repair',
                      child: Text('Needs repair'),
                    ),
                  const PopupMenuItem(value: 'edit', child: Text('Edit')),
                  const PopupMenuItem(value: 'remove', child: Text('Remove')),
                ],
              )
            : null,
      ),
    );
  }
}

/// Adds or edits one piece of gear.
class GearDialog extends StatefulWidget {
  const GearDialog({super.key, this.item});

  final GearItem? item;

  @override
  State<GearDialog> createState() => _GearDialogState();
}

class _GearDialogState extends State<GearDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.item?.name,
  );
  late final TextEditingController _category = TextEditingController(
    text: widget.item?.category ?? GearService.categories.first,
  );
  late final TextEditingController _quantity = TextEditingController(
    text: '${widget.item?.quantity ?? 1}',
  );
  late final TextEditingController _notes = TextEditingController(
    text: widget.item?.notes,
  );
  late GearCondition _condition = widget.item?.condition ?? GearCondition.good;

  @override
  void dispose() {
    for (final controller in [_name, _category, _quantity, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    final item = widget.item;
    Navigator.pop(
      context,
      GearItem(
        id: item?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        name: name,
        category: _category.text.trim(),
        quantity: (int.tryParse(_quantity.text.trim()) ?? 1).clamp(1, 9999),
        condition: _condition,
        checkedOutTo: item?.checkedOutTo ?? '',
        notes: _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.item == null ? 'Add gear' : 'Edit gear'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Name'),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _category,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Category'),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final category in GearService.categories)
                    ActionChip(
                      label: Text(category),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          setState(() => _category.text = category),
                    ),
                ],
              ),
              TextField(
                controller: _quantity,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'How many'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<GearCondition>(
                initialValue: _condition,
                decoration: const InputDecoration(labelText: 'Condition'),
                items: [
                  for (final condition in GearCondition.values)
                    DropdownMenuItem(
                      value: condition,
                      child: Text(condition.label),
                    ),
                ],
                onChanged: (value) =>
                    setState(() => _condition = value ?? _condition),
              ),
              TextField(
                controller: _notes,
                decoration: const InputDecoration(
                  labelText: 'Notes',
                  hintText: 'Such as "missing two stakes"',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _name.text.trim().isEmpty ? null : _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Asks who is taking a piece of gear.
class _CheckOutDialog extends StatefulWidget {
  const _CheckOutDialog({required this.item});

  final String item;

  @override
  State<_CheckOutDialog> createState() => _CheckOutDialogState();
}

class _CheckOutDialogState extends State<_CheckOutDialog> {
  final TextEditingController _who = TextEditingController();

  @override
  void dispose() {
    _who.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Check out ${widget.item}'),
      content: TextField(
        controller: _who,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(labelText: 'Who has it?'),
        onSubmitted: (value) => Navigator.pop(context, value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _who.text),
          child: const Text('Check out'),
        ),
      ],
    );
  }
}
