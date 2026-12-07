import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scouting_app/models/event.dart';
import 'package:scouting_app/models/event_group.dart';
import 'package:scouting_app/screens/meal_scan_screen.dart';
import 'package:scouting_app/services/cloud/ai_relay.dart';
import 'package:scouting_app/services/meal_plan_service.dart';
import 'package:scouting_app/services/meal_worksheet_service.dart';
import 'package:scouting_app/services/scan_sheet.dart';

const meals = ['Friday dinner', 'Friday Cracker Barrel', 'Saturday breakfast'];
const patrols = ['Duck Patrol', 'Fox'];

// A real one-pixel PNG, to stand in for a photo.
final photo = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

String answer(Map<String, dynamic> json) => jsonEncode(json);

void main() {
  tearDown(() => ScanSheet.clientForTests = null);

  test('what the AI read is matched to the plan', () {
    final scan = MealWorksheetService.parse(
      answer({
        'patrol': 'FOX PATROL',
        'meals': [
          {
            'meal': 'friday dinner',
            'main': 'Spaghetti',
            'side': 'Garlic bread',
            'vegetables': 'N/A',
            'fruit': 'Apples',
            'ingredients': [
              {'item': 'Noodles', 'amount': '2 boxes', 'cost': r'$3.50'},
              {'item': '', 'amount': '', 'cost': ''},
              {'item': 'Sauce', 'amount': '2 jars', 'cost': 'about 6'},
            ],
          },
          {'meal': 'Friday Cracker Barrel', 'main': "S'mores"},
          {'meal': 'Sunday brunch', 'main': 'Not on this campout'},
        ],
      }),
      meals: meals,
      patrols: patrols,
    )!;
    expect(scan.patrol, 'Fox');
    expect(
      [for (final meal in scan.meals) meal.name],
      ['Friday dinner', 'Friday Cracker Barrel'],
    );
    final dinner = scan.meals.first;
    expect(dinner.main, 'Spaghetti');
    expect(dinner.vegetable, '', reason: 'N/A means left blank');
    expect(
      [for (final item in dinner.ingredients) item.item],
      ['Noodles', 'Sauce'],
    );
    expect(dinner.ingredients.first.cost, 3.5);
    expect(dinner.ingredients.last.cost, 6);
    expect(scan.meals.last.main, "S'mores");
  });

  test('an answer that is not JSON is not used', () {
    expect(
      MealWorksheetService.parse(
        'Sorry, I cannot read this.',
        meals: meals,
        patrols: patrols,
      ),
      isNull,
    );
    expect(
      MealWorksheetService.parse(null, meals: meals, patrols: patrols),
      isNull,
    );
  });

  test('pages are put together', () {
    final scan = MealWorksheetService.combine([
      const WorksheetScan(
        patrol: 'Fox',
        meals: [
          PlannedMeal(
            name: 'Friday dinner',
            main: 'Tacos',
            ingredients: [Ingredient(item: 'Shells')],
          ),
        ],
      ),
      const WorksheetScan(
        meals: [
          PlannedMeal(
            name: 'Friday dinner',
            fruit: 'Oranges',
            ingredients: [
              Ingredient(item: 'shells'),
              Ingredient(item: 'Cheese'),
            ],
          ),
          PlannedMeal(name: 'Saturday breakfast', main: 'Eggs'),
        ],
      ),
    ]);
    expect(scan.patrol, 'Fox');
    expect(scan.meals, hasLength(2));
    expect(scan.meals.first.main, 'Tacos');
    expect(scan.meals.first.fruit, 'Oranges');
    expect(
      [for (final item in scan.meals.first.ingredients) item.item],
      ['Shells', 'Cheese'],
    );
  });

  test('the request asks the picture model about this campout', () {
    final body = MealWorksheetService.requestBody(
      photoBase64: 'abc',
      meals: meals,
      patrols: patrols,
    );
    expect(body['model'], ScanSheet.model);
    expect(body['images'], ['abc']);
    expect(body['think'], isFalse);
    final format = body['format'] as Map;
    final meal =
        ((format['properties'] as Map)['meals'] as Map)['items'] as Map;
    expect(((meal['properties'] as Map)['meal'] as Map)['enum'], meals);
    expect(body['prompt'], contains('Friday Cracker Barrel'));
    expect(body['prompt'], contains('Duck Patrol'));
  });

  test('a page is read by the AI on this computer', () async {
    late Map<String, dynamic> sent;
    ScanSheet.clientForTests = MockClient((request) async {
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({
          'response': answer({
            'patrol': 'Fox',
            'meals': [
              {'meal': 'Saturday breakfast', 'main': 'Pancakes'},
            ],
          }),
        }),
        200,
      );
    });
    final result = await MealWorksheetService.readPage(
      Uint8List.fromList([1, 2, 3]),
      meals: meals,
      patrols: patrols,
    );
    expect(sent['images'], [
      base64Encode([1, 2, 3]),
    ]);
    expect(result.trouble, AiTrouble.none);
    expect(result.scan!.meals.single.main, 'Pancakes');
  });

  test('without Ollama or a troop computer, it says so', () async {
    ScanSheet.clientForTests = MockClient(
      (_) async => throw http.ClientException('refused'),
    );
    final result = await MealWorksheetService.readPage(
      Uint8List(3),
      meals: meals,
      patrols: patrols,
    );
    expect(result.trouble, AiTrouble.noHelper);
  });

  test('the worksheet prints a page or more for each patrol', () async {
    final group = EventGroup([
      for (final day in [8, 9, 10])
        Event(
          id: 'c$day',
          title: 'Fall Campout',
          type: 'Campout',
          date: DateTime(2027, 10, day),
        ),
    ]);
    final bytes = await MealWorksheetService.buildPdf(
      group: group,
      patrols: const {
        'Fox': ['Alex', 'Sam'],
        'Duck Patrol': ['Jo'],
      },
      meals: const [
        'Friday dinner',
        'Friday Cracker Barrel',
        'Saturday breakfast',
        'Saturday lunch',
      ],
      troopName: 'Troop 12',
    );
    final text = latin1.decode(bytes, allowInvalid: true);
    expect(text, startsWith('%PDF'));
    expect(
      RegExp(r'/Type\s*/Page\b').allMatches(text).length,
      greaterThanOrEqualTo(2),
    );
  });

  testWidgets('what was read can be fixed before it goes in', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ScannedMeals? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<ScannedMeals>(
                MaterialPageRoute(
                  builder: (_) => MealScanScreen(
                    patrols: patrols,
                    meals: meals,
                    patrol: 'Duck Patrol',
                    pickPhotos: () async => [photo],
                    readPhoto: (_) async => (
                      scan: const WorksheetScan(
                        patrol: 'Fox',
                        meals: [
                          PlannedMeal(
                            name: 'Friday dinner',
                            main: 'Spagetti',
                            ingredients: [
                              Ingredient(
                                item: 'Noodles',
                                amount: '2 boxes',
                                cost: 3,
                              ),
                            ],
                          ),
                          PlannedMeal(
                            name: 'Friday Cracker Barrel',
                            main: "S'mores",
                          ),
                        ],
                      ),
                      trouble: AiTrouble.none,
                    ),
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Take or choose photos'));
    await tester.pumpAndSettle();

    // The patrol from the page's footer, and one box for Cracker Barrel.
    expect(find.text('Put in the Fox meal plan'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Snack'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Main'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Spagetti'),
      'Spaghetti',
    );
    await tester.enterText(find.widgetWithText(TextField, '3.00'), '3.25');
    await tester.tap(
      find.widgetWithText(CheckboxListTile, 'Friday Cracker Barrel'),
    );
    await tester.pump();
    await tester.tap(find.text('Put in the Fox meal plan'));
    await tester.pumpAndSettle();

    expect(result!.patrol, 'Fox');
    final dinner = result!.meals.single;
    expect(dinner.name, 'Friday dinner');
    expect(dinner.main, 'Spaghetti');
    expect(dinner.ingredients.single.cost, 3.25);
  });

  testWidgets('a photo that cannot be read says so', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MealScanScreen(
          patrols: patrols,
          meals: meals,
          patrol: 'Fox',
          pickPhotos: () async => [photo],
          readPhoto: (_) async => (scan: null, trouble: AiTrouble.failed),
        ),
      ),
    );
    await tester.tap(find.text('Take or choose photos'));
    await tester.pumpAndSettle();
    expect(find.textContaining("Couldn't read the page"), findsOneWidget);
    expect(find.text('Take or choose photos'), findsOneWidget);
  });
}
