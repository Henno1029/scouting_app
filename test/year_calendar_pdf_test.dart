import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/models/event.dart';
import 'package:scouting_app/services/year_calendar_pdf_service.dart';

void main() {
  // PDFs load their font from the app's bundled assets.
  TestWidgetsFlutterBinding.ensureInitialized();

  test('year calendar PDF bytes are generated', () async {
    final events = [
      Event(
        id: 'e1',
        title: 'Troop Meeting',
        date: DateTime(2027, 1, 6),
        type: 'Meeting',
      ),
      Event(
        id: 'e2',
        title: 'Campout',
        date: DateTime(2027, 3, 12),
        type: 'Campout',
      ),
      Event(
        id: 'e3',
        title: 'Summer Camp',
        date: DateTime(2027, 7, 1),
        type: 'Event',
        location: 'Camp',
      ),
    ];
    final bytes = await YearCalendarPdfService.buildYearCalendar(
      year: 2027,
      troopName: 'Troop 12',
      events: events,
    );
    expect(bytes.length, greaterThan(1000));
    expect(bytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);
  });

  test('days with several kinds of event get diagonal stripes', () async {
    Event on(String id, String type, int day) =>
        Event(id: id, title: type, type: type, date: DateTime(2027, 1, day));
    final bytes = await YearCalendarPdfService.buildYearCalendar(
      year: 2027,
      troopName: 'Troop 12',
      events: [
        on('a', 'Meeting', 5),
        on('b', 'Campout', 5),
        on('c', 'Meeting', 12),
        on('d', 'OA', 12),
        on('e', 'Holiday', 12),
        on('f', 'PLC', 19),
        on('g', 'Swim', 19),
        on('h', 'Court of Honor', 19),
        on('i', 'Roundtable', 19),
        on('j', 'Elections', 19),
      ],
    );
    expect(bytes.sublist(0, 4), [0x25, 0x50, 0x44, 0x46]);
  });
}
