import 'dart:convert';

import 'package:canvassing/overpass_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';

final area = [
  const LatLng(40.0, -74.0),
  const LatLng(40.0, -73.99),
  const LatLng(40.01, -73.99),
  const LatLng(40.01, -74.0),
];

String sample() => jsonEncode({
  'elements': [
    {
      'type': 'node',
      'id': 1,
      'lat': 40.005,
      'lon': -73.995,
      'tags': {'addr:housenumber': '12', 'addr:street': 'Maple Avenue'},
    },
    // Same address on the building outline: should be merged.
    {
      'type': 'way',
      'id': 2,
      'center': {'lat': 40.0051, 'lon': -73.9951},
      'tags': {
        'addr:housenumber': '12',
        'addr:street': 'Maple Avenue',
        'building': 'house',
      },
    },
    // A shop: skipped.
    {
      'type': 'node',
      'id': 3,
      'lat': 40.006,
      'lon': -73.996,
      'tags': {
        'addr:housenumber': '14',
        'addr:street': 'Maple Avenue',
        'shop': 'bakery',
      },
    },
    // Outside the area: skipped.
    {
      'type': 'node',
      'id': 4,
      'lat': 41.0,
      'lon': -73.995,
      'tags': {'addr:housenumber': '99', 'addr:street': 'Far Road'},
    },
    // Apartment unit kept separately.
    {
      'type': 'node',
      'id': 5,
      'lat': 40.007,
      'lon': -73.997,
      'tags': {
        'addr:housenumber': '20',
        'addr:street': 'North Elm Street',
        'addr:unit': '3B',
      },
    },
    // Building without an address (from the optional query part).
    {
      'type': 'way',
      'id': 6,
      'center': {'lat': 40.008, 'lon': -73.998},
      'tags': {'building': 'detached'},
    },
    // Garage: skipped.
    {
      'type': 'way',
      'id': 7,
      'center': {'lat': 40.008, 'lon': -73.9981},
      'tags': {'building': 'garage'},
    },
  ],
});

void main() {
  test('parse keeps homes inside the area and merges duplicates', () {
    final houses = OverpassService.parse(sample(), area);
    expect(houses.map((h) => h.id), ['osm-node-1', 'osm-node-5', 'osm-way-6']);
    expect(houses[0].address, '12 Maple Ave');
    expect(houses[1].address, '20 N Elm St');
    expect(houses[1].unit, '3B');
    expect(houses[2].address, isNull);
    // Ids end up inside Firestore document ids, where "/" is not allowed.
    for (final h in houses) {
      expect(h.id, isNot(contains('/')));
    }
  });

  test('buildQuery includes the polygon and optional buildings', () {
    final q = OverpassService.buildQuery(area);
    expect(q, contains('poly:"40.000000 -74.000000 40.000000 -73.990000'));
    expect(q, contains('addr:housenumber'));
    expect(q, isNot(contains('building')));
    final withBuildings = OverpassService.buildQuery(
      area,
      includeUnaddressedBuildings: true,
    );
    expect(withBuildings, contains('way["building"'));
  });

  test('abbreviateStreet', () {
    expect(OverpassService.abbreviateStreet('West Main Street'), 'W Main St');
    expect(OverpassService.abbreviateStreet('Broadway'), 'Broadway');
  });

  test(
    'housesInArea falls back to the second server when the first is busy',
    () async {
      final hosts = <String>[];
      final client = MockClient((req) async {
        hosts.add(req.url.host);
        if (hosts.length == 1) return http.Response('busy', 429);
        return http.Response(sample(), 200);
      });
      final houses = await OverpassService.housesInArea(area, client: client);
      expect(hosts, hasLength(2));
      expect(houses, hasLength(3));
    },
  );

  test('housesInArea explains failures', () async {
    final client = MockClient((_) async => http.Response('nope', 500));
    expect(
      () => OverpassService.housesInArea(area, client: client),
      throwsA(
        isA<OverpassException>().having(
          (e) => e.message,
          'message',
          contains('smaller area'),
        ),
      ),
    );
  });

  test('housesInArea rejects too few corners', () async {
    expect(
      () => OverpassService.housesInArea(area.take(2).toList()),
      throwsA(isA<OverpassException>()),
    );
  });
}
