import 'package:canvassing/geo.dart';
import 'package:canvassing/map_widgets.dart' show pinSizeForZoom;
import 'package:canvassing/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

House h(String id, double lat, double lng, [String? address, String? unit]) =>
    House(id: id, point: LatLng(lat, lng), address: address, unit: unit);

void main() {
  group('pointInPolygon', () {
    final square = [
      const LatLng(0, 0),
      const LatLng(0, 1),
      const LatLng(1, 1),
      const LatLng(1, 0),
    ];

    test('inside and outside', () {
      expect(pointInPolygon(const LatLng(0.5, 0.5), square), isTrue);
      expect(pointInPolygon(const LatLng(1.5, 0.5), square), isFalse);
      expect(pointInPolygon(const LatLng(-0.1, 0.5), square), isFalse);
    });

    test('concave shape', () {
      // A "U": the notch at the top middle is outside.
      final u = [
        const LatLng(0, 0),
        const LatLng(0, 3),
        const LatLng(3, 3),
        const LatLng(3, 2),
        const LatLng(1, 2),
        const LatLng(1, 1),
        const LatLng(3, 1),
        const LatLng(3, 0),
      ];
      expect(pointInPolygon(const LatLng(2, 1.5), u), isFalse);
      expect(pointInPolygon(const LatLng(2, 0.5), u), isTrue);
      expect(pointInPolygon(const LatLng(0.5, 1.5), u), isTrue);
    });

    test('needs at least 3 corners', () {
      expect(
        pointInPolygon(const LatLng(0, 0), square.take(2).toList()),
        isFalse,
      );
    });
  });

  group('convexHull', () {
    test('drops interior points', () {
      final hull = convexHull([
        const LatLng(0, 0),
        const LatLng(0, 2),
        const LatLng(2, 2),
        const LatLng(2, 0),
        const LatLng(1, 1),
        const LatLng(0.5, 1.5),
      ]);
      expect(hull, hasLength(4));
      expect(hull, isNot(contains(const LatLng(1, 1))));
    });

    test('handles duplicates and tiny inputs', () {
      expect(
        convexHull([const LatLng(1, 1), const LatLng(1, 1)]),
        hasLength(1),
      );
      expect(convexHull(const []), isEmpty);
    });
  });

  group('parseAddress', () {
    test('number, suffix, street', () {
      final p = parseAddress('123B Main St')!;
      expect(p.number, 123);
      expect(p.suffix, 'B');
      expect(p.street, 'Main St');
    });

    test('hyphenated Queens-style numbers', () {
      final p = parseAddress('37-12 82nd St')!;
      expect(p.number, 37);
      expect(p.suffix, '-12');
      expect(p.street, '82nd St');
    });

    test('not an address', () {
      expect(parseAddress('Main St'), isNull);
      expect(parseAddress(null), isNull);
      expect(parseAddress('12'), isNull);
    });
  });

  group('walkOrder', () {
    test('street by street, odd side then even side, by number', () {
      final ordered = walkOrder([
        h('a', 0, 0, '12 Oak Ave'),
        h('b', 0, 0, '3 Elm St'),
        h('c', 0, 0, '1 Elm St'),
        h('d', 0, 0, '2 Elm St'),
        h('e', 0, 0, '11 Oak Ave'),
        h('f', 0, 0, '4 Elm St'),
      ]);
      expect(ordered.map((x) => x.address), [
        '1 Elm St',
        '3 Elm St',
        '2 Elm St',
        '4 Elm St',
        '11 Oak Ave',
        '12 Oak Ave',
      ]);
    });

    test('apartments stay together in unit order', () {
      final ordered = walkOrder([
        h('a', 0, 0, '5 Elm St', 'Apt 2'),
        h('b', 0, 0, '5 Elm St', 'Apt 1'),
      ]);
      expect(ordered.map((x) => x.unit), ['Apt 1', 'Apt 2']);
    });

    test('unaddressed houses go last, nearest first', () {
      final ordered = walkOrder([
        h('far', 0, 0.01),
        h('addr', 0, 0, '1 Elm St'),
        h('near', 0, 0.001),
      ]);
      expect(ordered.map((x) => x.id), ['addr', 'near', 'far']);
    });
  });

  test('byDistance sorts nearest first', () {
    final sorted = byDistance([
      h('2', 0, 0.002),
      h('1', 0, 0.001),
      h('3', 0, 0.003),
    ], const LatLng(0, 0));
    expect(sorted.map((x) => x.id), ['1', '2', '3']);
  });

  test('addressKey ignores case and punctuation', () {
    expect(
      addressKey(h('a', 0, 0, '12 Main St.')),
      addressKey(h('b', 1, 1, '12 main st')),
    );
    expect(
      addressKey(h('a', 0, 0, '12 Main St', 'A')),
      isNot(addressKey(h('b', 0, 0, '12 Main St', 'B'))),
    );
    // Without an address, location decides.
    expect(addressKey(h('a', 1, 1)), isNot(addressKey(h('b', 2, 2))));
  });

  test('groupOutline prefers the drawn area', () {
    final area = [const LatLng(0, 0), const LatLng(0, 1), const LatLng(1, 1)];
    final g = HouseGroup(id: 'g', name: 'G', houses: const [], area: area);
    expect(groupOutline(g), area);
  });

  test('groupOutline pads a hull around houses', () {
    final g = HouseGroup(
      id: 'g',
      name: 'G',
      houses: [
        h('1', 0, 0),
        h('2', 0, 0.001),
        h('3', 0.001, 0.001),
        h('4', 0.001, 0),
      ],
    );
    final outline = groupOutline(g);
    expect(outline, hasLength(4));
    for (final house in g.houses) {
      expect(pointInPolygon(house.point, outline), isTrue);
    }
  });

  test('pins shrink when zoomed out and are full size when zoomed in', () {
    expect(pinSizeForZoom(19), 30);
    expect(pinSizeForZoom(20.5), 30);
    expect(pinSizeForZoom(18), 15);
    expect(pinSizeForZoom(14), 10);
  });

  test('formatDistance', () {
    expect(formatDistance(30), '100 ft');
    expect(formatDistance(1609.344 * 2.34), '2.3 mi');
  });

  test('newHouseId is unique', () {
    final ids = {for (var i = 0; i < 200; i++) newHouseId()};
    expect(ids, hasLength(200));
  });
}
