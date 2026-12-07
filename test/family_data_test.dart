import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:scouting_app/services/cloud/family_data.dart';
import 'package:scouting_app/services/cloud/sync_service.dart';
import 'package:scouting_app/services/cloud/troop_cloud.dart';
import 'package:scouting_app/services/permission_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_sync_test.dart' show FakeCloud, settle;

String _s(Object value) => 's:${jsonEncode(value)}';
Object? _read(Map<String, String> bundle, String key) =>
    jsonDecode(bundle[key]!.substring(2));

/// A troop with two families' Scouts and a record of every kind.
Map<String, String> _troop() => {
  'scouts': _s([
    {'name': 'Sam Chen', 'memberId': '111', 'patrol': 'Fox'},
    {'name': 'Alex Diaz', 'memberId': '222', 'patrol': 'Hawk'},
  ]),
  'events': 's:[{"title":"Campout"}]',
  'branding_troop_name': 's:Troop 1',
  'import_advancement': _s([
    {
      'memberId': '111',
      'firstName': 'Sam',
      'lastName': 'Chen',
      'advancement': 'Tenderfoot',
    },
    {
      'memberId': '222',
      'firstName': 'Alex',
      'lastName': 'Diaz',
      'advancement': 'Scout',
    },
    {
      'firstName': 'Sam',
      'middleName': 'J',
      'lastName': 'Chen',
      'advancement': 'Cooking',
    },
  ]),
  'import_activity': _s([
    {'scoutName': 'Chen, Sam', 'activity': 'Campout'},
    {'scoutName': 'Alex Diaz', 'activity': 'Hike'},
  ]),
  'attendance': _s({
    'e1': {
      'scouts': ['Sam Chen', 'Alex Diaz'],
      'hours': '3',
    },
    'e2': {
      'scouts': ['Alex Diaz'],
      'hours': '',
    },
  }),
  'positions': _s({
    'id:111': [
      {'title': 'Patrol Leader'},
    ],
    'id:222': [
      {'title': 'Scribe'},
    ],
  }),
  'eagle_projects': _s([
    {'scout': 'Alex Diaz', 'title': 'Benches'},
  ]),
  'health_forms': _s({
    'Sam Chen': {'partsAB': '2026-01-01'},
    'Alex Diaz': {'partsAB': '2026-02-01'},
  }),
  'event_paperwork': _s({
    'e1': {
      'cost': '20',
      'scouts': {
        'Sam Chen': {'slip': true},
        'Alex Diaz': {'paid': true},
      },
    },
  }),
  'mb_counselors': 's:[{"name":"Counselor phone list"}]',
  'patrol_points': 's:{}',
  'gear_inventory': 's:[]',
  'newsletter_notes': 's:notes',
};

void main() {
  group('a family\'s copy', () {
    test('has the calendar and only their own Scout', () {
      final bundle = FamilyData.bundle(_troop(), ['Sam Chen']);
      expect(bundle['events'], 's:[{"title":"Campout"}]');
      expect(bundle['branding_troop_name'], 's:Troop 1');
      expect(_read(bundle, 'scouts'), [
        {'name': 'Sam Chen', 'memberId': '111', 'patrol': 'Fox'},
      ]);
      expect(
        [
          for (final row in _read(bundle, 'import_advancement') as List)
            row['advancement'],
        ],
        ['Tenderfoot', 'Cooking'],
      );
      expect(_read(bundle, 'import_activity'), [
        {'scoutName': 'Chen, Sam', 'activity': 'Campout'},
      ]);
      expect(_read(bundle, 'attendance'), {
        'e1': {
          'scouts': ['Sam Chen'],
          'hours': '3',
        },
      });
      expect((_read(bundle, 'positions') as Map).keys, ['id:111']);
      expect(_read(bundle, 'eagle_projects'), isEmpty);
      expect((_read(bundle, 'health_forms') as Map).keys, ['Sam Chen']);
      expect(_read(bundle, 'event_paperwork'), {
        'e1': {
          'cost': '20',
          'scouts': {
            'Sam Chen': {'slip': true},
          },
        },
      });
    });

    test('never mentions another family\'s Scout anywhere', () {
      final bundle = FamilyData.bundle(_troop(), ['Sam Chen']);
      final all = bundle.values.join();
      expect(all, isNot(contains('Alex')));
      expect(all, isNot(contains('222')));
      expect(all, isNot(contains('Diaz')));
    });

    test('leaves out troop-wide records not made for families', () {
      final bundle = FamilyData.bundle(_troop(), ['Sam Chen', 'Alex Diaz']);
      for (final key in [
        'mb_counselors',
        'patrol_points',
        'gear_inventory',
        'newsletter_notes',
      ]) {
        expect(bundle.containsKey(key), isFalse, reason: key);
      }
      expect(_read(bundle, 'scouts'), hasLength(2));
    });

    test('a name that matches no Scout gets no one\'s records', () {
      final bundle = FamilyData.bundle(_troop(), ['Nobody']);
      expect(_read(bundle, 'scouts'), isEmpty);
      expect(_read(bundle, 'import_advancement'), isEmpty);
      expect(_read(bundle, 'health_forms'), isEmpty);
    });

    test('the names list is just the names', () {
      expect(FamilyData.scoutNames(_troop()), ['Alex Diaz', 'Sam Chen']);
    });
  });

  group('an Editor\'s device', () {
    late FakeCloud cloud;
    late SyncService sync;

    setUp(() {
      SharedPreferences.setMockInitialValues({
        for (final entry in _troop().entries)
          entry.key: entry.value.substring(2),
      });
      cloud = FakeCloud();
      sync = SyncService(cloud, interval: const Duration(hours: 1));
    });

    tearDown(() => sync.stop());

    test('shares each parent and Scout their own copy and the names', () async {
      cloud.memberList = [
        const TroopMember(uid: 'leader', role: PermissionLevel.admin),
        const TroopMember(
          uid: 'mom',
          role: PermissionLevel.viewer,
          relation: MemberRelation.parent,
          scouts: ['Sam Chen'],
        ),
        const TroopMember(
          uid: 'alex',
          role: PermissionLevel.viewer,
          relation: MemberRelation.scout,
          scouts: ['Alex Diaz'],
        ),
        const TroopMember(
          uid: 'sm',
          role: PermissionLevel.viewer,
          relation: MemberRelation.leader,
          approved: true,
        ),
      ];
      await sync.start('t1');
      await settle();
      await sync.syncNow();
      expect(cloud.family.keys.toSet(), {'mom', 'alex'});
      final mom = Map<String, String>.from(jsonDecode(cloud.family['mom']!));
      expect(mom.values.join(), isNot(contains('Alex')));
      final alex = Map<String, String>.from(jsonDecode(cloud.family['alex']!));
      expect(alex.values.join(), isNot(contains('Sam')));
      expect(cloud.roster, ['Alex Diaz', 'Sam Chen']);

      // Removed from the troop: their copy goes too.
      cloud.memberList = cloud.memberList
          .where((m) => m.uid != 'alex')
          .toList();
      cloud.memberChanges.add(cloud.memberList);
      await settle();
      await sync.syncNow();
      expect(cloud.family.keys, ['mom']);
    });

    test('a Viewer\'s device shares nothing', () async {
      cloud.memberList = [
        const TroopMember(
          uid: 'mom',
          role: PermissionLevel.viewer,
          relation: MemberRelation.parent,
          scouts: ['Sam Chen'],
        ),
      ];
      sync.canUpload = false;
      await sync.start('t1');
      await settle();
      await sync.syncNow();
      expect(cloud.family, isEmpty);
      expect(cloud.roster, isEmpty);
    });

    test('a family device holds only its copy, and changes arrive', () async {
      cloud.family['mom'] = jsonEncode({'events': 's:[]'});
      await sync.startFamily('t1', 'mom');
      await settle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('scouts'), isNull);
      expect(prefs.getString('health_forms'), isNull);
      expect(prefs.getString('events'), '[]');
      await cloud.writeFamily(
        't1',
        'mom',
        jsonEncode(FamilyData.bundle(_troop(), ['Sam Chen'])),
      );
      await settle();
      expect(prefs.getString('scouts'), contains('Sam Chen'));
      expect(prefs.getString('scouts'), isNot(contains('Alex')));
      // Nothing is sent from a family device.
      await prefs.setString('events', 'changed here');
      await sync.syncNow();
      expect(cloud.writes, isEmpty);
    });

    test('no copy shared yet: nothing of the troop stays here', () async {
      await sync.startFamily('t1', 'mom');
      await settle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('scouts'), isNull);
      expect(sync.status.value.message, SyncService.waitingForLeader);
    });
  });
}
