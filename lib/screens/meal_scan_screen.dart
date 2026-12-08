import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../services/cloud/ai_relay.dart';
import '../services/meal_plan_service.dart';
import '../services/meal_worksheet_service.dart';
import '../services/scan_sheet.dart';
import '../widgets/logo_title.dart';
import 'scan_test_screen.dart';

/// What to put in the meal plan: the patrol, and the meals as checked.
typedef ScannedMeals = ({String patrol, List<PlannedMeal> meals});

/// Reads photos of filled-in meal worksheets with the AI, then shows what
/// it read so a leader can fix it before it goes in the meal plan.
class MealScanScreen extends StatefulWidget {
  const MealScanScreen({
    super.key,
    required this.patrols,
    required this.meals,
    required this.patrol,
    this.pickPhotos,
    this.readPhoto,
  });

  /// The patrols planning meals.
  final List<String> patrols;

  /// The campout's meals, in order.
  final List<String> meals;

  /// The patrol whose tab was open.
  final String patrol;

  /// For tests: photos instead of the file picker.
  final Future<List<Uint8List>> Function()? pickPhotos;

  /// For tests: reading a photo instead of the AI.
  final Future<({WorksheetScan? scan, AiTrouble trouble})> Function(
    Uint8List photo,
  )?
  readPhoto;

  @override
  State<MealScanScreen> createState() => _MealScanScreenState();
}

class _MealScanScreenState extends State<MealScanScreen> {
  final List<Uint8List> _photos = [];
  String? _status;
  String? _problem;
  bool _reading = false;
  late String _patrol = widget.patrol;
  List<_MealForm>? _forms;

  @override
  void dispose() {
    for (final form in _forms ?? const <_MealForm>[]) {
      form.dispose();
    }
    super.dispose();
  }

  Future<List<Uint8List>> _pick() async {
    if (widget.pickPhotos != null) return widget.pickPhotos!();
    ScanSheet.warmUp();
    final files = await FilePicker.pickFiles(
      type: FileType.image,
      dialogTitle: 'Photos of the worksheet',
    );
    return [for (final file in files) await file.readAsBytes()];
  }

  Future<({WorksheetScan? scan, AiTrouble trouble})> _read(Uint8List photo) =>
      widget.readPhoto?.call(photo) ??
      MealWorksheetService.readPage(
        photo,
        meals: widget.meals,
        patrols: widget.patrols,
      );

  Future<void> _scan() async {
    final List<Uint8List> picked;
    try {
      picked = await _pick();
    } catch (error) {
      setState(() => _problem = "Couldn't open the photos: $error");
      return;
    }
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _reading = true;
      _problem = null;
      _photos.clear();
    });

    final pages = <WorksheetScan>[];
    final notes = <String>[];
    for (var i = 0; i < picked.length; i++) {
      final page = picked.length == 1 ? 'the page' : 'page ${i + 1}';
      setState(
        () => _status =
            'Reading ${picked.length == 1 ? 'the page' : 'page ${i + 1} of ${picked.length}'}. '
            'This takes a few seconds a page.',
      );
      Uint8List photo;
      try {
        photo = widget.pickPhotos != null
            ? picked[i]
            : await ScanSheet.preparePhoto(picked[i]);
      } catch (_) {
        notes.add("Couldn't open $page as a picture.");
        continue;
      }
      _photos.add(photo);
      final result = await _read(photo);
      if (!mounted) return;
      switch (result.trouble) {
        case AiTrouble.none:
          pages.add(result.scan!);
        case AiTrouble.helperOff:
          _finish(
            'This device has no AI, and the troop computer is off, so the '
            "photos can't be read right now. Try again when it's on.",
          );
          return;
        case AiTrouble.noHelper:
          _finish(
            "This device has no AI, and the troop hasn't set up a computer "
            'to read for it. Scan from the computer with Ollama instead.',
          );
          return;
        case AiTrouble.tooSlow:
          notes.add('Reading $page took too long.');
        case AiTrouble.failed:
          notes.add("Couldn't read $page. A clearer, flatter photo may help.");
      }
    }

    final scan = MealWorksheetService.combine(pages);
    if (scan.meals.isEmpty) {
      _finish(
        [
          ...notes,
          if (notes.isEmpty) 'Nothing written on the worksheet was found.',
        ].join(' '),
      );
      return;
    }
    for (final form in _forms ?? const <_MealForm>[]) {
      form.dispose();
    }
    setState(() {
      _reading = false;
      _status = null;
      _problem = notes.isEmpty ? null : notes.join(' ');
      if (scan.patrol.isNotEmpty) _patrol = scan.patrol;
      _forms = [for (final meal in scan.meals) _MealForm(meal)];
    });
  }

  void _finish(String problem) {
    setState(() {
      _reading = false;
      _status = null;
      _problem = problem;
    });
  }

  void _showPhoto(Uint8List photo) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(maxScale: 5, child: Image.memory(photo)),
      ),
    );
  }

  void _save() {
    final meals = [
      for (final form in _forms!)
        if (form.use) form.toMeal(),
    ];
    Navigator.of(context).pop<ScannedMeals>((patrol: _patrol, meals: meals));
  }

  @override
  Widget build(BuildContext context) {
    final forms = _forms;
    return Scaffold(
      appBar: AppBar(title: const LogoTitle('Scan Meal Worksheet')),
      bottomNavigationBar: forms == null || _reading
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton.icon(
                  onPressed: forms.any((form) => form.use) ? _save : null,
                  icon: const Icon(Icons.check),
                  label: Text('Put in the $_patrol meal plan'),
                ),
              ),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (forms == null && !_reading) _intro(),
              if (_reading) ...[
                const SizedBox(height: 40),
                const Center(child: CircularProgressIndicator()),
                const SizedBox(height: 16),
                Text(_status ?? '', textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(
                  'Read by the AI on this computer, or the troop computer. '
                  'The photos go nowhere else.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              if (_problem != null)
                Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(_problem!),
                  ),
                ),
              if (forms != null && !_reading) ..._review(forms),
            ],
          ),
        ),
      ),
    );
  }

  Widget _intro() => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(
            Icons.document_scanner_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 12),
          const Text(
            'Take a photo of each page of a filled-in worksheet: flat, in '
            'good light, with all four corner marks showing. The AI reads '
            "what's written, then you check it before it goes in the meal "
            'plan.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _scan,
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Take or choose photos'),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ScanTestScreen()),
            ),
            icon: const Icon(Icons.emoji_events_outlined),
            label: const Text('First time? Try the Scanner Challenge'),
          ),
        ],
      ),
    ),
  );

  List<Widget> _review(List<_MealForm> forms) => [
    Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Check what was read against the paper and fix anything '
              "that's wrong. Tap a photo to zoom in. Checked meals replace "
              "what's planned for them now; the head cook stays.",
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _patrol,
              decoration: const InputDecoration(
                labelText: 'Patrol',
                isDense: true,
              ),
              items: [
                for (final patrol in widget.patrols)
                  DropdownMenuItem(value: patrol, child: Text(patrol)),
              ],
              onChanged: (patrol) =>
                  setState(() => _patrol = patrol ?? _patrol),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 110,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final photo in _photos)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: InkWell(
                        onTap: () => _showPhoto(photo),
                        child: Image.memory(
                          photo,
                          height: 110,
                          errorBuilder: (_, _, _) => const SizedBox(
                            width: 80,
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.refresh),
                label: const Text('Scan again'),
              ),
            ),
          ],
        ),
      ),
    ),
    for (final form in forms)
      _MealReview(
        key: ObjectKey(form),
        form: form,
        onChanged: () => setState(() {}),
      ),
  ];
}

/// One scanned meal being checked, with a box for everything read.
class _MealForm {
  _MealForm(PlannedMeal meal)
    : name = meal.name,
      main = TextEditingController(text: meal.main),
      side = TextEditingController(text: meal.side),
      vegetable = TextEditingController(text: meal.vegetable),
      fruit = TextEditingController(text: meal.fruit),
      rows = [for (final item in meal.ingredients) _RowForm(item)];

  final String name;
  final TextEditingController main;
  final TextEditingController side;
  final TextEditingController vegetable;
  final TextEditingController fruit;
  final List<_RowForm> rows;
  bool use = true;

  bool get isCrackerBarrel => name.toLowerCase().contains('cracker barrel');

  PlannedMeal toMeal() => PlannedMeal(
    name: name,
    main: main.text.trim(),
    side: isCrackerBarrel ? '' : side.text.trim(),
    vegetable: isCrackerBarrel ? '' : vegetable.text.trim(),
    fruit: isCrackerBarrel ? '' : fruit.text.trim(),
    ingredients: [
      for (final row in rows)
        if (row.item.text.trim().isNotEmpty) row.toIngredient(),
    ],
  );

  void dispose() {
    for (final controller in [main, side, vegetable, fruit]) {
      controller.dispose();
    }
    for (final row in rows) {
      row.dispose();
    }
  }
}

class _RowForm {
  _RowForm(Ingredient item)
    : item = TextEditingController(text: item.item),
      amount = TextEditingController(text: item.amount),
      cost = TextEditingController(
        text: item.cost == 0 ? '' : item.cost.toStringAsFixed(2),
      );

  final TextEditingController item;
  final TextEditingController amount;
  final TextEditingController cost;

  Ingredient toIngredient() => Ingredient(
    item: item.text.trim(),
    amount: amount.text.trim(),
    cost: MealWorksheetService.parseCost(cost.text),
  );

  void dispose() {
    item.dispose();
    amount.dispose();
    cost.dispose();
  }
}

class _MealReview extends StatelessWidget {
  const _MealReview({super.key, required this.form, required this.onChanged});

  final _MealForm form;
  final VoidCallback onChanged;

  Widget _box(TextEditingController controller, String label) => TextField(
    controller: controller,
    enabled: form.use,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(labelText: label, isDense: true),
  );

  @override
  Widget build(BuildContext context) {
    final color = Color(MealPlanService.mealColor(form.name).toInt())
        .withValues(alpha: 1);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CheckboxListTile(
              value: form.use,
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              title: Text(
                form.name,
                style: TextStyle(fontWeight: FontWeight.bold, color: color),
              ),
              subtitle: form.use ? null : const Text('Left as it is'),
              onChanged: (value) {
                form.use = value ?? false;
                onChanged();
              },
            ),
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (form.isCrackerBarrel)
                    _box(form.main, 'Snack')
                  else
                    LayoutBuilder(
                      builder: (context, box) {
                        final width = box.maxWidth >= 480
                            ? (box.maxWidth - 16) / 2
                            : box.maxWidth;
                        return Wrap(
                          spacing: 16,
                          children: [
                            for (final (controller, label) in [
                              (form.main, 'Main'),
                              (form.side, 'Side'),
                              (form.vegetable, 'Vegetables (if any)'),
                              (form.fruit, 'Fruit'),
                            ])
                              SizedBox(
                                width: width,
                                child: _box(controller, label),
                              ),
                          ],
                        );
                      },
                    ),
                  const SizedBox(height: 10),
                  Text(
                    'Ingredients',
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  for (final row in form.rows)
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: row.item,
                            enabled: form.use,
                            decoration: const InputDecoration(
                              hintText: 'Ingredient',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: row.amount,
                            enabled: form.use,
                            decoration: const InputDecoration(
                              hintText: 'How much',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 76,
                          child: TextField(
                            controller: row.cost,
                            enabled: form.use,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              prefixText: '\$',
                              hintText: '0.00',
                              isDense: true,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: form.use
                              ? () {
                                  form.rows.remove(row);
                                  onChanged();
                                }
                              : null,
                        ),
                      ],
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: form.use
                          ? () {
                              form.rows.add(
                                _RowForm(const Ingredient(item: '')),
                              );
                              onChanged();
                            }
                          : null,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add ingredient'),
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
}
