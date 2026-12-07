import 'package:canvassing/csv_export.dart';
import 'package:canvassing/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

HouseResult r(String house, Outcome o, {String? plans, String? name}) =>
    HouseResult(
      groupId: 'g',
      houseId: house,
      outcome: o,
      canvasserId: 'u',
      canvasserEmail: 'pat@example.com',
      plansToVote: plans,
      name: name,
    );

void main() {
  final houses = [
    for (var i = 1; i <= 5; i++)
      House(id: '$i', point: LatLng(0, i / 1000), address: '$i Elm St'),
  ];

  test('GroupStats counts outcomes, revisits and vote plans', () {
    final stats = GroupStats.of(houses, {
      '1': r('1', Outcome.surveyed, plans: 'Yes'),
      '2': r('2', Outcome.surveyed, plans: 'No'),
      '3': r('3', Outcome.notHome),
      '4': r('4', Outcome.comeBack),
      'gone': r('gone', Outcome.declined), // house no longer in the group
    });
    expect(stats.total, 5);
    expect(stats.visited, 4);
    expect(stats.remaining, 1);
    expect(stats.surveyed, 2);
    expect(stats.toRevisit, 2);
    expect(stats.progress, 0.8);
    expect(stats.contactRate, 0.5);
    expect(stats.plansToVote, {'Yes': 1, 'No': 1});
  });

  test('empty group stats do not divide by zero', () {
    final stats = GroupStats.of(const [], const {});
    expect(stats.progress, 0);
    expect(stats.contactRate, 0);
  });

  test('Outcome.parse understands the old "completed" value', () {
    expect(Outcome.parse('completed'), Outcome.surveyed);
    expect(Outcome.parse('notHome'), Outcome.notHome);
    expect(Outcome.parse('comeBack').needsRevisit, isTrue);
    expect(Outcome.parse('declined').needsRevisit, isFalse);
  });

  test('AppUser initials and label', () {
    const named = AppUser(
      uid: '1',
      email: 'a@b.c',
      role: UserRole.canvasser,
      displayName: 'Maria Lopez',
    );
    const plain = AppUser(
      uid: '2',
      email: 'sam.lee@x.org',
      role: UserRole.organizer,
    );
    expect(named.initials, 'ML');
    expect(named.label, 'Maria Lopez');
    expect(plain.initials, 'S');
    expect(plain.label, 'sam.lee@x.org');
  });

  test('House map round trip', () {
    const house = House(
      id: 'osm-node-1',
      point: LatLng(1, 2),
      address: '1 A St',
      unit: '2',
    );
    final back = House.fromMap(house.toMap());
    expect(back.id, house.id);
    expect(back.point, house.point);
    expect(back.fullAddress, '1 A St, 2');
  });

  test('group assignee summary', () {
    final g = HouseGroup(
      id: 'g',
      name: 'G',
      houses: const [],
      assigneeIds: const ['a', 'b', 'c'],
      assigneeNames: const {'a': 'Ann', 'b': 'Bo', 'c': 'Cy'},
    );
    expect(g.assigneeSummary, 'Ann + 2 more');
  });

  group('CSV', () {
    test('cell escaping', () {
      expect(csvCell(null), '');
      expect(csvCell('plain'), 'plain');
      expect(csvCell('a,b'), '"a,b"');
      expect(csvCell('say "hi"'), '"say ""hi"""');
      expect(csvCell('line\nbreak'), '"line\nbreak"');
      expect(csvCell('=SUM(A1)'), "'=SUM(A1)");
      expect(csvCell(-5), '-5'); // numbers are not formulas
    });

    test('one row per house, unvisited included, in walk order', () {
      final g = HouseGroup(
        id: 'g',
        name: 'Elm, north',
        houses: houses.reversed.toList(),
      );
      final csv = buildResultsCsv(
        [g],
        {
          'g': {'1': r('1', Outcome.surveyed, plans: 'Yes', name: 'Jo')},
        },
      );
      final lines = csv.split('\r\n');
      expect(lines, hasLength(6));
      expect(lines.first, startsWith('group,address,unit'));
      expect(lines[1], startsWith('"Elm, north",1 Elm St,,'));
      expect(lines[1], contains('Survey completed,Jo,,Yes'));
      expect(lines[2], contains('Not visited'));
    });
  });
}
