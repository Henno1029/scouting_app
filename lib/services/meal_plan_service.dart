import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/event_group.dart';
import '../utils/patrol_name.dart';
import 'duty_roster_service.dart';
import 'pdf_fonts.dart';
import 'pdf_style.dart';

/// One thing to buy for a meal.
class Ingredient {
  const Ingredient({required this.item, this.amount = '', this.cost = 0});

  final String item;

  /// How much, as typed: "2 lb", "1 dozen".
  final String amount;

  /// Estimated cost in dollars.
  final double cost;

  Map<String, dynamic> toJson() => {
    'item': item,
    'amount': amount,
    'cost': cost,
  };

  static Ingredient? fromJson(Object? json) {
    if (json is! Map) return null;
    final item = json['item']?.toString().trim() ?? '';
    if (item.isEmpty) return null;
    return Ingredient(
      item: item,
      amount: json['amount']?.toString() ?? '',
      cost: double.tryParse('${json['cost']}') ?? 0,
    );
  }
}

/// One meal on the campout.
class PlannedMeal {
  const PlannedMeal({
    required this.name,
    this.main = '',
    this.side = '',
    this.vegetable = '',
    this.fruit = '',
    this.ingredients = const [],
    this.headCook = '',
  });

  /// Such as "Saturday breakfast".
  final String name;

  /// What's being made, part by part: the main dish ("Pancakes"), a side
  /// ("Bacon"), vegetables if there are any, and fruit.
  final String main;
  final String side;
  final String vegetable;
  final String fruit;
  final List<Ingredient> ingredients;

  /// A campfire snack rather than a meal.
  bool get isCrackerBarrel => name.toLowerCase().contains('cracker barrel');

  /// Each part of the menu that's filled in, with its label.
  List<(String, String)> get menuParts => [
    if (main.isNotEmpty) (isCrackerBarrel ? 'Snack' : 'Main', main),
    if (side.isNotEmpty) ('Side', side),
    if (vegetable.isNotEmpty) ('Vegetables', vegetable),
    if (fruit.isNotEmpty) ('Fruit', fruit),
  ];

  /// The whole menu in one line: "Pancakes, bacon, oranges".
  String get menu => [for (final (_, text) in menuParts) text].join(', ');

  /// The scout who must cook this meal, such as for a rank requirement.
  /// Empty lets the roster pick.
  final String headCook;

  double get cost => ingredients.fold(0, (sum, item) => sum + item.cost);

  PlannedMeal copyWith({
    String? main,
    String? side,
    String? vegetable,
    String? fruit,
    List<Ingredient>? ingredients,
    String? headCook,
  }) => PlannedMeal(
    name: name,
    main: main ?? this.main,
    side: side ?? this.side,
    vegetable: vegetable ?? this.vegetable,
    fruit: fruit ?? this.fruit,
    ingredients: ingredients ?? this.ingredients,
    headCook: headCook ?? this.headCook,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'main': main,
    'side': side,
    'vegetable': vegetable,
    'fruit': fruit,
    'ingredients': [for (final item in ingredients) item.toJson()],
    if (headCook.isNotEmpty) 'headCook': headCook,
  };

  static PlannedMeal? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name']?.toString().trim() ?? '';
    if (name.isEmpty) return null;
    return PlannedMeal(
      name: name,
      // Plans saved before the menu had parts kept it all in one box.
      main: (json['main'] ?? json['menu'])?.toString() ?? '',
      side: json['side']?.toString() ?? '',
      vegetable: json['vegetable']?.toString() ?? '',
      fruit: json['fruit']?.toString() ?? '',
      headCook: json['headCook']?.toString() ?? '',
      ingredients: [
        for (final item in (json['ingredients'] as List?) ?? const [])
          ?Ingredient.fromJson(item),
      ],
    );
  }
}

/// A line on the shopping list: the same item from every meal, together.
class ShoppingItem {
  const ShoppingItem(this.item, this.amounts, this.cost, this.meals);

  final String item;
  final List<String> amounts;
  final double cost;

  /// Which meals need it.
  final List<String> meals;
}

/// One patrol's meals for an event.
class PatrolMealPlan {
  const PatrolMealPlan({this.meals = const [], this.seed});

  final List<PlannedMeal> meals;

  /// Shuffles who starts the duty rotation; null for name order.
  final int? seed;

  double get cost => meals.fold(0, (sum, meal) => sum + meal.cost);

  /// Every ingredient, the same item from different meals combined.
  List<ShoppingItem> get shoppingList {
    final byItem = <String, List<(Ingredient, String)>>{};
    for (final meal in meals) {
      for (final ingredient in meal.ingredients) {
        byItem.putIfAbsent(ingredient.item.trim().toLowerCase(), () => []).add((
          ingredient,
          meal.name,
        ));
      }
    }
    return [
      for (final entries in byItem.values)
        ShoppingItem(
          entries.first.$1.item.trim(),
          [
            for (final (ingredient, _) in entries)
              if (ingredient.amount.trim().isNotEmpty) ingredient.amount.trim(),
          ],
          entries.fold(0, (sum, entry) => sum + entry.$1.cost),
          [for (final (_, meal) in entries) meal],
        ),
    ]..sort((a, b) => a.item.toLowerCase().compareTo(b.item.toLowerCase()));
  }

  PatrolMealPlan copyWith({List<PlannedMeal>? meals, int? Function()? seed}) =>
      PatrolMealPlan(
        meals: meals ?? this.meals,
        seed: seed == null ? this.seed : seed(),
      );

  Map<String, dynamic> toJson() => {
    'meals': [for (final meal in meals) meal.toJson()],
    'seed': seed,
  };

  static PatrolMealPlan fromJson(Object? json) {
    if (json is! Map) return const PatrolMealPlan();
    return PatrolMealPlan(
      meals: [
        for (final meal in (json['meals'] as List?) ?? const [])
          ?PlannedMeal.fromJson(meal),
      ],
      seed: int.tryParse('${json['seed']}'),
    );
  }
}

/// Campout meal plans by event and patrol, with each patrol's duty roster,
/// shopping list and cost per scout. Shared with the troop like the rest of
/// its data.
class MealPlanService {
  static const String key = 'meal_plans';

  /// What each duty involves, for the printout.
  static const Map<String, String> dutyDescriptions = {
    'Cook': 'Makes the meal, following the menu.',
    'Assistant cook': 'Gets out ingredients and helps the cook.',
    'Cleanup': 'Two scouts wash the dishes and leave the kitchen clean.',
  };

  static Future<Map<String, dynamic>> _all() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : {};
    } on FormatException {
      return {};
    }
  }

  /// Each patrol's plan for [eventId]. Patrols without one get [meals] with
  /// nothing planned yet.
  static Future<Map<String, PatrolMealPlan>> load(
    String eventId, {
    required Iterable<String> patrols,
    required List<String> meals,
  }) async {
    final saved = (await _all())[eventId];
    final plans = <String, PatrolMealPlan>{};
    for (final patrol in patrols) {
      final plan = saved is Map
          ? PatrolMealPlan.fromJson(saved[patrol])
          : const PatrolMealPlan();
      // Meals in the campout's order, keeping what's planned already. A
      // plan from before a meal was added (like Cracker Barrel) gets it,
      // and meals no longer in the list (the dates changed) stay at the end.
      final planned = {for (final meal in plan.meals) meal.name: meal};
      plans[patrol] = plan.copyWith(
        meals: [
          for (final meal in meals)
            planned.remove(meal) ?? PlannedMeal(name: meal),
          ...planned.values,
        ],
      );
    }
    return plans;
  }

  static Future<void> save(
    String eventId,
    Map<String, PatrolMealPlan> plans,
  ) async {
    final all = await _all();
    final existing = all[eventId] is Map
        ? Map<String, dynamic>.from(all[eventId] as Map)
        : <String, dynamic>{};
    for (final entry in plans.entries) {
      existing[entry.key] = entry.value.toJson();
    }
    all[eventId] = existing;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, jsonEncode(all));
  }

  /// The patrol's duty roster: duties rotated fairly over its meals. A
  /// meal's head cook, if picked, is its cook.
  static List<MealDuties> roster(
    PatrolMealPlan plan,
    List<String> members, {
    List<String> duties = DutyRosterService.defaultDuties,
  }) {
    if (members.isEmpty) return const [];
    return DutyRosterService.rotate(
      members: members,
      meals: [for (final meal in plan.meals) meal.name],
      duties: duties,
      firstJob: {
        for (var i = 0; i < plan.meals.length; i++)
          if (members.contains(plan.meals[i].headCook))
            i: plan.meals[i].headCook,
      },
      seed: plan.seed,
    );
  }

  static String money(double amount) => '\$${amount.toStringAsFixed(2)}';

  /// The cost per scout for a patrol, rounded up to the cent.
  static double perScout(PatrolMealPlan plan, int scouts) =>
      scouts == 0 ? 0 : (plan.cost / scouts * 100).ceil() / 100;

  /// Accent colors by meal, so breakfast, lunch and dinner stand apart.
  static PdfColor mealColor(String meal) {
    final lower = meal.toLowerCase();
    if (lower.contains('breakfast')) return PdfColor.fromInt(0xFFE07B00);
    if (lower.contains('lunch')) return PdfColor.fromInt(0xFF2E8B3A);
    if (lower.contains('dinner') || lower.contains('supper')) {
      return PdfColor.fromInt(0xFF2F5FB5);
    }
    return PdfColor.fromInt(0xFF7A5BA6);
  }

  static PdfColor _tint(PdfColor color) => PdfColor(
    1 - (1 - color.red) * 0.12,
    1 - (1 - color.green) * 0.12,
    1 - (1 - color.blue) * 0.12,
  );

  /// A printout for the campout: a summary page, then for each patrol its
  /// menu, duty roster and shopping list.
  static Future<Uint8List> buildPdf({
    required EventGroup group,
    required Map<String, PatrolMealPlan> plans,
    required Map<String, List<String>> patrols,
    required String troopName,
    Uint8List? logoBytes,
    List<String> duties = DutyRosterService.defaultDuties,
  }) async {
    final clean = PdfStyle.clean;
    final doc = pw.Document(theme: await PdfFonts.theme());
    final event = group.first.title;
    final names = plans.keys.toList();

    pw.Widget statBox(String value, String label) => pw.Expanded(
      child: pw.Container(
        margin: const pw.EdgeInsets.symmetric(horizontal: 3),
        padding: const pw.EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: pw.BoxDecoration(
          color: PdfStyle.tan,
          borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
        ),
        child: pw.Column(
          children: [
            pw.Text(
              clean(value),
              style: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
                color: PdfStyle.blue,
              ),
            ),
            pw.Text(
              clean(label),
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(fontSize: 8.5, color: PdfStyle.grey),
            ),
          ],
        ),
      ),
    );

    // Summary page: every patrol at a glance.
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.letter,
        margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 30),
        build: (context) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            PdfStyle.header(
              troopName: troopName,
              title: 'Meal Plan & Duty Roster',
              detail: '$event  |  ${group.dateLabel}',
              logoBytes: logoBytes,
            ),
            pw.Row(
              children: [
                statBox('${names.length}', 'patrols'),
                statBox(
                  '${patrols.values.fold<int>(0, (sum, list) => sum + list.length)}',
                  'scouts',
                ),
                statBox(
                  '${plans.values.isEmpty ? 0 : plans.values.first.meals.length}',
                  'meals each',
                ),
                statBox(
                  money(plans.values.fold(0.0, (sum, plan) => sum + plan.cost)),
                  'food in all',
                ),
              ],
            ),
            PdfStyle.section('Each patrol'),
            pw.Table(
              border: pw.TableBorder(
                horizontalInside: pw.BorderSide(
                  color: PdfStyle.line,
                  width: 0.5,
                ),
                bottom: pw.BorderSide(color: PdfStyle.line, width: 0.5),
              ),
              columnWidths: const {
                0: pw.FlexColumnWidth(1.4),
                1: pw.FlexColumnWidth(3),
                2: pw.FixedColumnWidth(66),
                3: pw.FixedColumnWidth(66),
              },
              children: [
                PdfStyle.headerRow([
                  'Patrol',
                  'Scouts',
                  'Food cost',
                  'Per scout',
                ]),
                for (var i = 0; i < names.length; i++)
                  pw.TableRow(
                    decoration: i.isOdd
                        ? pw.BoxDecoration(color: PdfStyle.tan)
                        : null,
                    children: [
                      PdfStyle.cell(names[i], bold: true),
                      PdfStyle.cell(
                        (patrols[names[i]] ?? const []).join(', '),
                        size: 9,
                      ),
                      PdfStyle.cell(
                        money(plans[names[i]]!.cost),
                        align: pw.TextAlign.right,
                      ),
                      PdfStyle.cell(
                        money(
                          perScout(
                            plans[names[i]]!,
                            (patrols[names[i]] ?? const []).length,
                          ),
                        ),
                        bold: true,
                        align: pw.TextAlign.right,
                      ),
                    ],
                  ),
              ],
            ),
            PdfStyle.section('The jobs'),
            for (final duty in DutyRosterService.jobsOf(duties))
              pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 3),
                child: pw.RichText(
                  text: pw.TextSpan(
                    children: [
                      pw.TextSpan(
                        text: '${clean(duty)}: ',
                        style: pw.TextStyle(
                          fontWeight: pw.FontWeight.bold,
                          color: PdfStyle.darkBlue,
                        ),
                      ),
                      pw.TextSpan(
                        text: clean(
                          dutyDescriptions[duty] ?? 'As the patrol decides.',
                        ),
                      ),
                    ],
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                ),
              ),
            pw.SizedBox(height: 4),
            pw.Text(
              'Jobs rotate around each patrol, so everyone does about the '
              'same number. Each patrol\'s pages follow: menu, duty roster '
              'and shopping list.',
              style: pw.TextStyle(fontSize: 9, color: PdfStyle.grey),
            ),
            pw.Spacer(),
            PdfStyle.footer(context, 'Meal plan - $event'),
          ],
        ),
      ),
    );

    for (final patrol in names) {
      final plan = plans[patrol]!;
      final members = patrols[patrol] ?? const <String>[];
      final roster = MealPlanService.roster(plan, members, duties: duties);
      final columns = DutyRosterService.jobsOf(duties);
      final jobs = <String, int>{for (final name in members) name: 0};
      for (final meal in roster) {
        for (final name in meal.people) {
          jobs[name] = (jobs[name] ?? 0) + 1;
        }
      }
      final shopping = plan.shoppingList;

      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 30),
          header: (context) => PdfStyle.header(
            troopName: troopName,
            title: patrolTitle(patrol),
            detail: '$event  |  ${group.dateLabel}',
            logoBytes: context.pageNumber == 1 ? logoBytes : null,
          ),
          footer: (context) => PdfStyle.footer(
            context,
            '${patrolTitle(patrol)} meal plan - $event',
          ),
          build: (context) => PdfStyle.keepSections(
            context,
            width: 532,
            height: 560,
            [
              pw.Row(
                children: [
                  statBox('${members.length}', 'scouts'),
                  statBox('${plan.meals.length}', 'meals'),
                  statBox(money(plan.cost), 'food cost'),
                  statBox(money(perScout(plan, members.length)), 'per scout'),
                ],
              ),
              PdfStyle.section('Menu'),
              for (final meal in plan.meals)
                pw.Container(
                  margin: const pw.EdgeInsets.only(bottom: 6),
                  decoration: pw.BoxDecoration(
                    color: _tint(mealColor(meal.name)),
                    border: pw.Border(
                      left: pw.BorderSide(
                        color: mealColor(meal.name),
                        width: 4,
                      ),
                    ),
                  ),
                  padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 6),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Row(
                        children: [
                          pw.Expanded(
                            child: pw.Text(
                              clean(meal.name),
                              style: pw.TextStyle(
                                fontSize: 11.5,
                                fontWeight: pw.FontWeight.bold,
                                color: mealColor(meal.name),
                              ),
                            ),
                          ),
                          if (meal.cost > 0)
                            pw.Text(
                              money(meal.cost),
                              style: pw.TextStyle(
                                fontSize: 9,
                                color: PdfStyle.grey,
                              ),
                            ),
                        ],
                      ),
                      if (meal.menuParts.isEmpty)
                        pw.Text(
                          'Not planned yet',
                          style: const pw.TextStyle(
                            fontSize: 10.5,
                            fontStyle: pw.FontStyle.italic,
                          ),
                        )
                      else
                        pw.Wrap(
                          spacing: 14,
                          runSpacing: 1,
                          children: [
                            for (final (label, text) in meal.menuParts)
                              pw.RichText(
                                text: pw.TextSpan(
                                  style: const pw.TextStyle(fontSize: 10.5),
                                  children: [
                                    pw.TextSpan(
                                      text: '$label: ',
                                      style: pw.TextStyle(
                                        fontWeight: pw.FontWeight.bold,
                                        color: mealColor(meal.name),
                                      ),
                                    ),
                                    pw.TextSpan(text: clean(text)),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      if (meal.ingredients.isNotEmpty)
                        pw.Padding(
                          padding: const pw.EdgeInsets.only(top: 2),
                          child: pw.Text(
                            clean(
                              meal.ingredients
                                  .map(
                                    (item) => item.amount.isEmpty
                                        ? item.item
                                        : '${item.item} (${item.amount})',
                                  )
                                  .join('  -  '),
                            ),
                            style: pw.TextStyle(
                              fontSize: 8.5,
                              color: PdfStyle.grey,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              PdfStyle.section('Duty roster'),
              if (roster.isEmpty)
                pw.Text(
                  'Nobody in this patrol is going yet.',
                  style: pw.TextStyle(fontSize: 10, color: PdfStyle.grey),
                )
              else ...[
                pw.Table(
                  border: pw.TableBorder.all(color: PdfStyle.line, width: 0.5),
                  columnWidths: {
                    0: const pw.FlexColumnWidth(1.5),
                    for (var i = 0; i < columns.length; i++)
                      i + 1: pw.FlexColumnWidth(
                        columns[i] == 'Cleanup' ? 1.6 : 1,
                      ),
                  },
                  children: [
                    PdfStyle.headerRow(['Meal', ...columns], size: 9),
                    for (var i = 0; i < roster.length; i++)
                      pw.TableRow(
                        decoration: pw.BoxDecoration(
                          color: i.isOdd ? PdfStyle.tan : PdfColors.white,
                        ),
                        verticalAlignment: pw.TableCellVerticalAlignment.middle,
                        children: [
                          pw.Container(
                            decoration: pw.BoxDecoration(
                              border: pw.Border(
                                left: pw.BorderSide(
                                  color: mealColor(roster[i].meal),
                                  width: 3,
                                ),
                              ),
                            ),
                            child: PdfStyle.cell(
                              roster[i].meal,
                              bold: true,
                              size: 9.5,
                            ),
                          ),
                          for (final duty in columns)
                            PdfStyle.cell(
                              roster[i].duties[duty] ?? '',
                              size: 9.5,
                            ),
                        ],
                      ),
                  ],
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  clean(
                    'Jobs each: ${[for (final entry in jobs.entries) '${entry.key} ${entry.value}'].join(', ')}',
                  ),
                  style: pw.TextStyle(fontSize: 8.5, color: PdfStyle.grey),
                ),
              ],
              PdfStyle.section('Shopping list'),
              pw.Text(
                "Everything for this patrol's meals, the same item from "
                'different meals combined. Tick each one off as it goes in '
                'the cart.',
                style: pw.TextStyle(fontSize: 9, color: PdfStyle.grey),
              ),
              pw.SizedBox(height: 6),
              if (shopping.isEmpty)
                pw.Text(
                  'No ingredients added yet.',
                  style: pw.TextStyle(fontSize: 10, color: PdfStyle.grey),
                )
              else
                pw.Table(
                  border: pw.TableBorder(
                    horizontalInside: pw.BorderSide(
                      color: PdfStyle.line,
                      width: 0.5,
                    ),
                    bottom: pw.BorderSide(color: PdfStyle.line, width: 0.5),
                  ),
                  columnWidths: const {
                    0: pw.FixedColumnWidth(24),
                    1: pw.FlexColumnWidth(2),
                    2: pw.FlexColumnWidth(1.4),
                    3: pw.FlexColumnWidth(2),
                    4: pw.FixedColumnWidth(56),
                  },
                  children: [
                    PdfStyle.headerRow(['', 'Item', 'Amount', 'For', 'Cost']),
                    for (var i = 0; i < shopping.length; i++)
                      pw.TableRow(
                        decoration: i.isOdd
                            ? pw.BoxDecoration(color: PdfStyle.tan)
                            : null,
                        verticalAlignment: pw.TableCellVerticalAlignment.middle,
                        children: [
                          pw.Center(child: PdfStyle.tickBox()),
                          PdfStyle.cell(
                            shopping[i].item,
                            bold: true,
                            size: 9.5,
                          ),
                          PdfStyle.cell(
                            shopping[i].amounts.join(' + '),
                            size: 9.5,
                          ),
                          PdfStyle.cell(
                            shopping[i].meals.toSet().join(', '),
                            size: 8.5,
                            color: PdfStyle.grey,
                          ),
                          PdfStyle.cell(
                            shopping[i].cost > 0 ? money(shopping[i].cost) : '',
                            size: 9.5,
                            align: pw.TextAlign.right,
                          ),
                        ],
                      ),
                    pw.TableRow(
                      children: [
                        pw.SizedBox(),
                        PdfStyle.cell('Total', bold: true),
                        pw.SizedBox(),
                        pw.SizedBox(),
                        PdfStyle.cell(
                          money(plan.cost),
                          bold: true,
                          align: pw.TextAlign.right,
                        ),
                      ],
                    ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }
}
