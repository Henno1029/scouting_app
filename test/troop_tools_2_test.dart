import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/data/rank_requirements.dart';
import 'package:scouting_app/models/event.dart';
import 'package:scouting_app/models/event_group.dart';
import 'package:scouting_app/screens/eagle_projects_screen.dart';
import 'package:scouting_app/screens/gear_screen.dart';
import 'package:scouting_app/screens/meal_plan_screen.dart';
import 'package:scouting_app/services/eagle_project_service.dart';
import 'package:scouting_app/services/gear_service.dart';
import 'package:scouting_app/services/meal_plan_service.dart';
import 'package:scouting_app/services/paperwork_service.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:scouting_app/services/rank_progress_service.dart';
import 'package:scouting_app/services/requirement_calculator.dart';
import 'package:scouting_app/services/review_readiness_service.dart';
import 'package:scouting_app/services/sign_in_sheet_pdf_service.dart';
import 'package:scouting_app/services/pdf_style.dart';
import 'package:scouting_app/utils/patrol_name.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(PermissionService.reset);

  void bigScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1000, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  final campout = EventGroup([
    Event(
      id: 'c1',
      title: 'Fall Campout',
      type: 'Campout',
      date: DateTime(2027, 10, 8),
    ),
    Event(
      id: 'c2',
      title: 'Fall Campout',
      type: 'Campout',
      date: DateTime(2027, 10, 9),
    ),
    Event(
      id: 'c3',
      title: 'Fall Campout',
      type: 'Campout',
      date: DateTime(2027, 10, 10),
    ),
  ]);

  group('ready for review', () {
    ReviewCandidate? tenderfoot(Set<String> missing) {
      final ids = allRankRequirementIds['Tenderfoot']!;
      final progress = ScoutProgress(
        name: 'Alex Tester',
        rank: 'Scout',
        completed: {
          'Tenderfoot': {
            for (final id in ids)
              if (!missing.contains(id)) id,
          },
        },
      );
      return ReviewReadinessService.check(
        scout: {'name': 'Alex Tester', 'patrol': 'Fox'},
        progress: progress,
        rank: RankProgressService.compute(
          progress: progress,
          advancements: const [],
        ),
      );
    }

    test('everything but the conference and board', () {
      expect(tenderfoot({'10', '11'})!.step, ReviewStep.conference);
    });

    test('conference done, only the board left', () {
      expect(tenderfoot({'11'})!.step, ReviewStep.board);
    });

    test('one or two other things left is almost ready', () {
      final found = tenderfoot({'10', '11', '1a', '4b'})!;
      expect(found.step, ReviewStep.close);
      expect(found.left, hasLength(2));
      expect(found.left.first, startsWith('1a'));
    });

    test('more than that is not on the list', () {
      expect(tenderfoot({'10', '11', '1a', '4b', '5a'}), isNull);
    });

    test('Star counts badges, time, position and service', () {
      const ready = RankProgress(
        nextRank: 'Star',
        badgesEarned: 6,
        badgesNeeded: 6,
        eagleRequiredEarned: 4,
        eagleRequiredNeeded: 4,
        monthsInRank: 5,
        monthsInRankNeeded: 4,
        positionMonths: 4,
        positionMonthsNeeded: 4,
        serviceHours: 6,
        serviceHoursNeeded: 6,
      );
      final found = ReviewReadinessService.check(
        scout: const {'name': 'Sam'},
        progress: const ScoutProgress(name: 'Sam', rank: 'First Class'),
        rank: ready,
      )!;
      expect(found.step, ReviewStep.conference);
      expect(found.note, contains('Scout spirit'));
    });
  });

  group('sign-in sheet', () {
    test('a PDF with every scout by patrol', () async {
      final bytes = await SignInSheetPdfService.build(
        eventTitle: 'Troop Meeting',
        dateLabel: '1/6/2027',
        scouts: [
          {'name': 'Alex Tester', 'patrol': 'Fox'},
          {'name': 'Sam Tester', 'patrol': 'Hawk'},
          {'name': 'Pat Tester'},
        ],
        troopName: 'Troop 12',
      );
      expect(bytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);
    });
  });

  group('gear', () {
    testWidgets('add gear, check it out, mark it for repair', (tester) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const MaterialApp(home: GearScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add gear'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Dome tent',
      );
      await tester.enterText(find.widgetWithText(TextField, 'How many'), '4');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Dome tent (x4)'), findsOneWidget);
      expect(find.text('Tents'), findsOneWidget);

      await tester.tap(find.byTooltip('Gear options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check out'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Pat Leader');
      await tester.tap(find.widgetWithText(FilledButton, 'Check out'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Checked out to Pat Leader'), findsOneWidget);

      await tester.tap(find.byTooltip('Gear options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Needs repair'));
      await tester.pumpAndSettle();
      final saved = (await GearService.load()).single;
      expect(saved.checkedOutTo, 'Pat Leader');
      expect(saved.condition, GearCondition.needsRepair);
      expect(find.text('Needs repair (1)'), findsOneWidget);
    });
  });

  group('Eagle projects', () {
    test('progress and the next step', () {
      final project = EagleProject(
        id: '1',
        scout: 'Alex',
        done: {
          EagleStep.proposal: DateTime(2027, 1, 5),
          EagleStep.started: DateTime(2027, 2, 1),
        },
      );
      // Fundraising wasn't needed, so it doesn't count.
      expect(project.counted, hasLength(EagleStep.values.length - 1));
      expect(project.next, EagleStep.finished);
      expect(project.fraction, closeTo(2 / 6, 0.001));
      final back = EagleProject.fromJson(
        jsonDecode(jsonEncode(project.toJson())),
      )!;
      expect(back.done[EagleStep.started], DateTime(2027, 2, 1));
    });

    testWidgets('add a project and see it on the list', (tester) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({
        'scouts': jsonEncode([
          {'name': 'Alex Tester', 'rank': 'Life'},
        ]),
      });
      await tester.pumpWidget(const MaterialApp(home: EagleProjectsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add project'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alex Tester').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Project'),
        'Benches for the park',
      );
      await tester.tap(find.text('Save project'));
      await tester.pumpAndSettle();
      expect(find.text('Benches for the park'), findsOneWidget);
      expect(find.text('Next: Proposal approved'), findsOneWidget);
    });
  });

  group('meal plan', () {
    const plan = PatrolMealPlan(
      meals: [
        PlannedMeal(
          name: 'Saturday breakfast',
          main: 'Pancakes',
          ingredients: [
            Ingredient(item: 'Pancake mix', amount: '1 box', cost: 4),
            Ingredient(item: 'Eggs', amount: '1 dozen', cost: 3.5),
          ],
        ),
        PlannedMeal(
          name: 'Saturday dinner',
          main: 'Tacos',
          ingredients: [
            Ingredient(item: 'eggs', amount: '6', cost: 2),
            Ingredient(item: 'Ground beef', amount: '2 lb', cost: 10),
          ],
        ),
      ],
    );

    test('shopping list combines items, and the cost splits per scout', () {
      final list = plan.shoppingList;
      final eggs = list.firstWhere((item) => item.item == 'Eggs');
      expect(eggs.amounts, ['1 dozen', '6']);
      expect(eggs.cost, 5.5);
      expect(list, hasLength(3));
      expect(plan.cost, 19.5);
      expect(MealPlanService.perScout(plan, 4), 4.88);
    });

    test('the duty roster spreads jobs fairly', () {
      final roster = MealPlanService.roster(plan, ['A', 'B', 'C', 'D']);
      expect(roster, hasLength(2));
      final jobs = <String, int>{};
      for (final meal in roster) {
        for (final name in meal.people) {
          jobs[name] = (jobs[name] ?? 0) + 1;
        }
      }
      expect(jobs.values.toSet(), {2});
    });

    test('the printout builds', () async {
      final bytes = await MealPlanService.buildPdf(
        group: campout,
        plans: {'Fox': plan, 'Hawk': const PatrolMealPlan()},
        patrols: {
          'Fox': ['A', 'B', 'C'],
          'Hawk': ['D'],
        },
        troopName: 'Troop 12',
      );
      expect(bytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);
    });

    testWidgets('plan a meal, then set the event cost from it', (tester) async {
      bigScreen(tester);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        MaterialApp(
          home: MealPlanScreen(
            group: campout,
            patrols: const {
              'Fox': ['Alex', 'Sam'],
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Friday dinner'), findsWidgets);
      expect(find.text('Sunday lunch'), findsWidgets);

      await tester.tap(find.text('Ingredient').first);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Item'),
        'Hot dogs',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Estimated cost'),
        '9',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('\$4.50'), findsWidgets);

      await tester.tap(find.byTooltip('Use as the event\'s cost per scout'));
      await tester.pumpAndSettle();
      expect((await PaperworkService.load('c1')).cost, '5');

      final saved = await MealPlanService.load(
        'c1',
        patrols: ['Fox'],
        meals: const [],
      );
      expect(saved['Fox']!.meals.first.ingredients.single.item, 'Hot dogs');
    });
  });

  test('"Patrol" is never added twice', () {
    expect(patrolTitle('Fox'), 'Fox Patrol');
    expect(patrolTitle('Duck Patrol'), 'Duck Patrol');
    expect(patrolTitle('No patrol'), 'No patrol');
    expect(patrolTitle('Patrol of Eagles'), 'Patrol of Eagles');
    expect(patrolTitle('Patrolmen'), 'Patrolmen Patrol');
  });

  test('a picked head cook is saved with the meal', () {
    const meal = PlannedMeal(name: 'Saturday dinner', headCook: 'Alex');
    final back = PlannedMeal.fromJson(jsonDecode(jsonEncode(meal.toJson())))!;
    expect(back.headCook, 'Alex');
    expect(
      PlannedMeal.fromJson({'name': 'Lunch'})!.headCook,
      '',
      reason: 'older plans have none',
    );
  });

  test('a section that will not fit starts on a new page', () async {
    Future<int> pages(int rows) async {
      final doc = pw.Document();
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.letter,
          margin: const pw.EdgeInsets.all(36),
          build: (context) => PdfStyle.keepSections(
            context,
            [
              pw.SizedBox(height: 600),
              PdfStyle.section('Second'),
              for (var i = 0; i < rows; i++) pw.Text('Row $i'),
            ],
            width: 540,
            height: 700,
          ),
        ),
      );
      await doc.save();
      return doc.document.pdfPageList.pages.length;
    }

    // A short section fits under the first block; a longer one moves to the
    // next page whole instead of splitting.
    expect(await pages(2), 1);
    expect(await pages(10), 2);
    // Longer than a page: it runs on rather than failing.
    expect(await pages(80), greaterThanOrEqualTo(2));
  });

  test('the menu has a main, side, vegetables and fruit', () {
    const meal = PlannedMeal(
      name: 'Saturday dinner',
      main: 'Chili',
      side: 'Cornbread',
      fruit: 'Apples',
    );
    expect(meal.menuParts, [
      ('Main', 'Chili'),
      ('Side', 'Cornbread'),
      ('Fruit', 'Apples'),
    ]);
    expect(meal.menu, 'Chili, Cornbread, Apples');
    final back = PlannedMeal.fromJson(jsonDecode(jsonEncode(meal.toJson())))!;
    expect(back.side, 'Cornbread');
    expect(back.vegetable, '');
    // A plan saved with one menu box keeps it as the main.
    expect(
      PlannedMeal.fromJson({'name': 'Lunch', 'menu': 'Sandwiches'})!.main,
      'Sandwiches',
    );
  });

  test('older plans get Cracker Barrel added in its place', () async {
    SharedPreferences.setMockInitialValues({
      'meal_plans': jsonEncode({
        'c1': {
          'Fox': {
            'meals': [
              {'name': 'Friday dinner', 'menu': 'Tacos'},
              {'name': 'Saturday breakfast'},
            ],
          },
        },
      }),
    });
    final plans = await MealPlanService.load(
      'c1',
      patrols: ['Fox'],
      meals: const [
        'Friday dinner',
        'Friday Cracker Barrel',
        'Saturday breakfast',
      ],
    );
    final meals = plans['Fox']!.meals;
    expect(
      [for (final meal in meals) meal.name],
      ['Friday dinner', 'Friday Cracker Barrel', 'Saturday breakfast'],
    );
    expect(meals.first.main, 'Tacos');
  });

  testWidgets('Cracker Barrel has one box; meals have four', (tester) async {
    tester.view.physicalSize = const Size(1000, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(
        home: MealPlanScreen(
          group: EventGroup([
            Event(
              id: 'c1',
              title: 'Campout',
              type: 'Campout',
              date: DateTime(2027, 10, 8),
            ),
            Event(
              id: 'c2',
              title: 'Campout',
              type: 'Campout',
              date: DateTime(2027, 10, 9),
            ),
          ]),
          patrols: const {
            'Fox': ['Alex', 'Sam'],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    // Friday dinner, Saturday breakfast and Saturday lunch: four boxes each.
    expect(find.widgetWithText(TextField, 'Main'), findsNWidgets(3));
    expect(
      find.widgetWithText(TextField, 'Vegetables (if any)'),
      findsNWidgets(3),
    );
    expect(find.text('Friday Cracker Barrel'), findsWidgets);
    expect(find.widgetWithText(TextField, 'Snack'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Snack'), "S'mores");
    await tester.enterText(
      find.widgetWithText(TextField, 'Side').first,
      'Rice',
    );
    await tester.pump(const Duration(seconds: 1));
    final saved = await MealPlanService.load(
      'c1',
      patrols: ['Fox'],
      meals: const [],
    );
    final meals = saved['Fox']!.meals;
    expect(meals.firstWhere((m) => m.isCrackerBarrel).main, "S'mores");
    expect(meals.first.side, 'Rice');
  });
}
