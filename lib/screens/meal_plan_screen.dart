import 'dart:math';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../models/event_group.dart';
import '../services/branding_service.dart';
import '../services/duty_roster_service.dart';
import '../services/meal_plan_service.dart';
import '../services/meal_worksheet_service.dart';
import '../services/paperwork_service.dart';
import '../services/permission_service.dart';
import '../theme/app_theme.dart';
import '../widgets/logo_title.dart';
import 'meal_scan_screen.dart';

/// Plans each patrol's campout meals: the menu, what to buy and what it
/// costs, with a fair duty roster, and prints it all.
class MealPlanScreen extends StatefulWidget {
  const MealPlanScreen({super.key, required this.group, required this.patrols});

  final EventGroup group;

  /// Patrol name to the scouts going.
  final Map<String, List<String>> patrols;

  @override
  State<MealPlanScreen> createState() => _MealPlanScreenState();
}

class _MealPlanScreenState extends State<MealPlanScreen> {
  Map<String, PatrolMealPlan> _plans = {};
  bool _loading = true;

  /// Goes up when a scan fills in meals, so their boxes show it.
  int _revision = 0;

  List<String> get _patrols => widget.patrols.keys.toList()..sort();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final plans = await MealPlanService.load(
      widget.group.id,
      patrols: _patrols,
      meals: DutyRosterService.defaultMeals(widget.group),
    );
    if (!mounted) return;
    setState(() {
      _plans = plans;
      _loading = false;
    });
  }

  Future<void> _update(String patrol, PatrolMealPlan plan) async {
    setState(() => _plans = {..._plans, patrol: plan});
    await MealPlanService.save(widget.group.id, {patrol: plan});
  }

  Future<void> _print() async {
    try {
      final logo = await BrandingService.loadTroopLogo();
      final bytes = await MealPlanService.buildPdf(
        group: widget.group,
        plans: {for (final patrol in _patrols) patrol: _plans[patrol]!},
        patrols: widget.patrols,
        troopName: await BrandingService.loadTroopName() ?? '',
        logoBytes: logo?.bytes,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'meal_plan.pdf',
      );
    } catch (error) {
      _snack('Printing failed: $error');
    }
  }

  /// Blank worksheets for each patrol to plan its meals on paper.
  Future<void> _printWorksheets() async {
    try {
      final logo = await BrandingService.loadTroopLogo();
      final bytes = await MealWorksheetService.buildPdf(
        group: widget.group,
        patrols: {
          for (final patrol in _patrols) patrol: widget.patrols[patrol]!,
        },
        meals: DutyRosterService.defaultMeals(widget.group),
        troopName: await BrandingService.loadTroopName() ?? '',
        logoBytes: logo?.bytes,
      );
      await Printing.layoutPdf(
        onLayout: (_) async => bytes,
        name: 'meal_worksheets.pdf',
      );
    } catch (error) {
      _snack('Printing failed: $error');
    }
  }

  /// Reads photos of a filled-in worksheet into a patrol's plan.
  Future<void> _scan(String patrol) async {
    final result = await Navigator.of(context).push<ScannedMeals>(
      MaterialPageRoute(
        builder: (_) => MealScanScreen(
          patrols: _patrols,
          meals: [for (final meal in _plans[patrol]!.meals) meal.name],
          patrol: patrol,
        ),
      ),
    );
    if (result == null || result.meals.isEmpty || !mounted) return;
    final plan = _plans[result.patrol]!;
    final read = {for (final meal in result.meals) meal.name: meal};
    await _update(
      result.patrol,
      plan.copyWith(
        meals: [
          for (final meal in plan.meals)
            if (read[meal.name] case final scanned?)
              meal.copyWith(
                main: scanned.main,
                side: scanned.side,
                vegetable: scanned.vegetable,
                fruit: scanned.fruit,
                ingredients: scanned.ingredients,
              )
            else
              meal,
        ],
      ),
    );
    setState(() => _revision++);
    final count = result.meals.length;
    _snack(
      'Put $count ${count == 1 ? 'meal' : 'meals'} in the '
      '${result.patrol} meal plan.',
    );
  }

  /// Puts the highest cost per scout into the event's permission slips and
  /// payments card, rounded up to the dollar.
  Future<void> _useAsCost() async {
    var highest = 0.0;
    for (final patrol in _patrols) {
      highest = max(
        highest,
        MealPlanService.perScout(
          _plans[patrol]!,
          widget.patrols[patrol]!.length,
        ),
      );
    }
    if (highest == 0) {
      _snack('Add ingredient costs first.');
      return;
    }
    final cost = highest.ceil();
    final paperwork = await PaperworkService.load(widget.group.id);
    await PaperworkService.save(widget.group.id, paperwork.withCost('$cost'));
    _snack('Cost per scout set to \$$cost on the event.');
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = PermissionService.state.value.canEdit;
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const LogoTitle('Meal Plan')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final patrols = _patrols;
    return DefaultTabController(
      length: patrols.length,
      child: Scaffold(
        appBar: AppBar(
          title: LogoTitle('Meal Plan: ${widget.group.first.title}'),
          actions: [
            if (canEdit)
              IconButton(
                icon: const Icon(Icons.request_quote_outlined),
                tooltip: 'Use as the event\'s cost per scout',
                onPressed: _useAsCost,
              ),
            if (canEdit && patrols.isNotEmpty)
              // Below the tab controller, to know which patrol is open.
              Builder(
                builder: (context) => IconButton(
                  icon: const Icon(Icons.document_scanner_outlined),
                  tooltip: 'Scan a filled-in worksheet',
                  onPressed: () =>
                      _scan(patrols[DefaultTabController.of(context).index]),
                ),
              ),
            PopupMenuButton<void Function()>(
              icon: const Icon(Icons.print_outlined),
              tooltip: 'Print',
              onSelected: (print) => print(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _print,
                  child: const ListTile(
                    leading: Icon(Icons.restaurant_menu),
                    title: Text('Meal plan and duty roster'),
                  ),
                ),
                PopupMenuItem(
                  value: _printWorksheets,
                  child: const ListTile(
                    leading: Icon(Icons.edit_note),
                    title: Text('Blank worksheets'),
                    subtitle: Text('For each patrol to plan on paper'),
                  ),
                ),
              ],
            ),
          ],
          bottom: patrols.length > 1
              ? TabBar(
                  isScrollable: true,
                  // White on the dark blue bar, the chosen patrol in bold.
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white.withValues(alpha: 0.85),
                  indicatorColor: Colors.white,
                  labelStyle: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                  unselectedLabelStyle: const TextStyle(fontSize: 15),
                  tabs: [for (final patrol in patrols) Tab(text: patrol)],
                )
              : null,
        ),
        body: patrols.isEmpty
            ? const Center(child: Text('No scouts to plan for yet.'))
            : TabBarView(
                children: [
                  for (final patrol in patrols)
                    _PatrolPlan(
                      key: ValueKey(patrol),
                      revision: _revision,
                      patrol: patrol,
                      members: widget.patrols[patrol]!,
                      plan: _plans[patrol]!,
                      canEdit: canEdit,
                      onChanged: (plan) => _update(patrol, plan),
                    ),
                ],
              ),
      ),
    );
  }
}

class _PatrolPlan extends StatelessWidget {
  const _PatrolPlan({
    super.key,
    required this.revision,
    required this.patrol,
    required this.members,
    required this.plan,
    required this.canEdit,
    required this.onChanged,
  });

  final int revision;
  final String patrol;
  final List<String> members;
  final PatrolMealPlan plan;
  final bool canEdit;
  final ValueChanged<PatrolMealPlan> onChanged;

  void _setMeal(int index, PlannedMeal meal) {
    final meals = [...plan.meals]..[index] = meal;
    onChanged(plan.copyWith(meals: meals));
  }

  @override
  Widget build(BuildContext context) {
    final roster = MealPlanService.roster(plan, members);
    final duties = DutyRosterService.jobsOf(DutyRosterService.defaultDuties);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ListView(
          padding: const EdgeInsets.all(8),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    _stat('${members.length}', 'scouts'),
                    _stat('${plan.meals.length}', 'meals'),
                    _stat(MealPlanService.money(plan.cost), 'food cost'),
                    _stat(
                      MealPlanService.money(
                        MealPlanService.perScout(plan, members.length),
                      ),
                      'per scout',
                    ),
                  ],
                ),
              ),
            ),
            _heading('Menu'),
            for (var i = 0; i < plan.meals.length; i++)
              _MealCard(
                key: ValueKey('$patrol-${plan.meals[i].name}-$revision'),
                meal: plan.meals[i],
                members: members,
                canEdit: canEdit,
                onChanged: (meal) => _setMeal(i, meal),
              ),
            Row(
              children: [
                Expanded(child: _heading('Duty roster')),
                if (canEdit && roster.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => onChanged(
                      plan.copyWith(seed: () => Random().nextInt(1 << 30)),
                    ),
                    icon: const Icon(Icons.shuffle),
                    label: const Text('Shuffle'),
                  ),
              ],
            ),
            Card(
              child: roster.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Nobody in this patrol is going yet.'),
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: DataTable(
                        headingRowColor: WidgetStateProperty.all(
                          AppTheme.scoutingBlue.withValues(alpha: 0.1),
                        ),
                        columns: [
                          const DataColumn(label: Text('Meal')),
                          for (final duty in duties)
                            DataColumn(label: Text(duty)),
                        ],
                        rows: [
                          for (final meal in roster)
                            DataRow(
                              cells: [
                                DataCell(
                                  Text(
                                    meal.meal,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                for (final duty in duties)
                                  DataCell(Text(meal.duties[duty] ?? '')),
                              ],
                            ),
                        ],
                      ),
                    ),
            ),
            _heading('Shopping list'),
            Card(
              child: plan.shoppingList.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'Add ingredients to the meals above and they '
                        'collect here.',
                      ),
                    )
                  : Column(
                      children: [
                        for (final item in plan.shoppingList)
                          ListTile(
                            dense: true,
                            title: Text(item.item),
                            subtitle: Text(
                              [
                                if (item.amounts.isNotEmpty)
                                  item.amounts.join(' + '),
                                item.meals.toSet().join(', '),
                              ].join(' - '),
                            ),
                            trailing: item.cost > 0
                                ? Text(MealPlanService.money(item.cost))
                                : null,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _stat(String value, String label) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: const TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: AppTheme.scoutingBlue,
        ),
      ),
      Text(label, style: const TextStyle(color: AppTheme.scoutingWarmGray)),
    ],
  );

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: AppTheme.scoutingDarkBlue,
      ),
    ),
  );
}

/// One meal: what's on the menu and what to buy for it.
class _MealCard extends StatefulWidget {
  const _MealCard({
    super.key,
    required this.meal,
    required this.members,
    required this.canEdit,
    required this.onChanged,
  });

  final PlannedMeal meal;

  /// The patrol's scouts, to pick the head cook from.
  final List<String> members;
  final bool canEdit;
  final ValueChanged<PlannedMeal> onChanged;

  @override
  State<_MealCard> createState() => _MealCardState();
}

class _MealCardState extends State<_MealCard> {
  late final TextEditingController _main = TextEditingController(
    text: widget.meal.main,
  );
  late final TextEditingController _side = TextEditingController(
    text: widget.meal.side,
  );
  late final TextEditingController _vegetable = TextEditingController(
    text: widget.meal.vegetable,
  );
  late final TextEditingController _fruit = TextEditingController(
    text: widget.meal.fruit,
  );

  @override
  void dispose() {
    for (final controller in [_main, _side, _vegetable, _fruit]) {
      controller.dispose();
    }
    super.dispose();
  }

  /// One part of the menu.
  Widget _part(
    TextEditingController controller,
    String label,
    String hint,
    PlannedMeal Function(String) change,
  ) => TextField(
    controller: controller,
    enabled: widget.canEdit,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint,
      isDense: true,
    ),
    onChanged: (value) => widget.onChanged(change(value.trim())),
  );

  Future<void> _addIngredient([int? index]) async {
    final existing = index == null ? null : widget.meal.ingredients[index];
    final saved = await showDialog<Ingredient>(
      context: context,
      builder: (_) => _IngredientDialog(existing: existing),
    );
    if (saved == null) return;
    final ingredients = [...widget.meal.ingredients];
    if (index == null) {
      ingredients.add(saved);
    } else {
      ingredients[index] = saved;
    }
    widget.onChanged(widget.meal.copyWith(ingredients: ingredients));
  }

  @override
  Widget build(BuildContext context) {
    final meal = widget.meal;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    meal.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (meal.cost > 0) Text(MealPlanService.money(meal.cost)),
                const SizedBox(width: 8),
              ],
            ),
            // Two boxes a row on a wide screen, one on a phone.
            LayoutBuilder(
              builder: (context, box) {
                // Cracker Barrel is just a snack: one box.
                if (meal.isCrackerBarrel) {
                  return _part(
                    _main,
                    'Snack',
                    "Such as s'mores and hot cocoa",
                    (text) => widget.meal.copyWith(main: text),
                  );
                }
                final parts = [
                  _part(
                    _main,
                    'Main',
                    'Such as pancakes',
                    (text) => widget.meal.copyWith(main: text),
                  ),
                  _part(
                    _side,
                    'Side',
                    'Such as bacon',
                    (text) => widget.meal.copyWith(side: text),
                  ),
                  _part(
                    _vegetable,
                    'Vegetables (if any)',
                    'Such as green beans',
                    (text) => widget.meal.copyWith(vegetable: text),
                  ),
                  _part(
                    _fruit,
                    'Fruit',
                    'Such as oranges',
                    (text) => widget.meal.copyWith(fruit: text),
                  ),
                ];
                final width = box.maxWidth >= 480
                    ? (box.maxWidth - 16) / 2
                    : box.maxWidth;
                return Wrap(
                  spacing: 16,
                  children: [
                    for (final part in parts)
                      SizedBox(width: width, child: part),
                  ],
                );
              },
            ),
            const SizedBox(height: 4),
            // Only here is it called the head cook; the roster and printout
            // just show them as the cook.
            DropdownButtonFormField<String>(
              initialValue: widget.members.contains(meal.headCook)
                  ? meal.headCook
                  : '',
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Head cook',
                isDense: true,
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Pick at random'),
                ),
                for (final name in widget.members)
                  DropdownMenuItem(value: name, child: Text(name)),
              ],
              onChanged: widget.canEdit
                  ? (name) =>
                        widget.onChanged(meal.copyWith(headCook: name ?? ''))
                  : null,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (var i = 0; i < meal.ingredients.length; i++)
                  InputChip(
                    label: Text(
                      [
                        meal.ingredients[i].item,
                        if (meal.ingredients[i].amount.isNotEmpty)
                          meal.ingredients[i].amount,
                        if (meal.ingredients[i].cost > 0)
                          MealPlanService.money(meal.ingredients[i].cost),
                      ].join(' - '),
                    ),
                    onPressed: widget.canEdit ? () => _addIngredient(i) : null,
                    onDeleted: widget.canEdit
                        ? () => widget.onChanged(
                            meal.copyWith(
                              ingredients: [...meal.ingredients]..removeAt(i),
                            ),
                          )
                        : null,
                  ),
                if (widget.canEdit)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 18),
                    label: const Text('Ingredient'),
                    onPressed: _addIngredient,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Adds or edits one ingredient.
class _IngredientDialog extends StatefulWidget {
  const _IngredientDialog({this.existing});

  final Ingredient? existing;

  @override
  State<_IngredientDialog> createState() => _IngredientDialogState();
}

class _IngredientDialogState extends State<_IngredientDialog> {
  late final TextEditingController _item = TextEditingController(
    text: widget.existing?.item,
  );
  late final TextEditingController _amount = TextEditingController(
    text: widget.existing?.amount,
  );
  late final TextEditingController _cost = TextEditingController(
    text: widget.existing == null || widget.existing!.cost == 0
        ? ''
        : widget.existing!.cost.toStringAsFixed(2),
  );

  @override
  void dispose() {
    for (final controller in [_item, _amount, _cost]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null ? 'Add ingredient' : 'Edit ingredient',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _item,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Item'),
          ),
          TextField(
            controller: _amount,
            decoration: const InputDecoration(
              labelText: 'How much',
              hintText: 'Such as 2 lb or 1 dozen',
            ),
          ),
          TextField(
            controller: _cost,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Estimated cost',
              prefixText: '\$ ',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (_item.text.trim().isEmpty) return;
            Navigator.pop(
              context,
              Ingredient(
                item: _item.text.trim(),
                amount: _amount.text.trim(),
                cost:
                    double.tryParse(
                      _cost.text.replaceAll(RegExp(r'[^0-9.]'), ''),
                    ) ??
                    0,
              ),
            );
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
