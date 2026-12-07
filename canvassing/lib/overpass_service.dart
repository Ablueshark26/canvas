import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'geo.dart';
import 'models.dart';

/// Finds houses inside an area using OpenStreetMap data via the free
/// Overpass API. No key needed. OpenStreetMap data is ODbL-licensed, so it
/// may be stored in your database as long as the app credits OpenStreetMap
/// (the map credit already does).
class OverpassService {
  OverpassService._();

  static const _userAgent = 'LookoutCanvass/1.0 (door-to-door canvassing app)';

  static const _endpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
  ];

  /// Building types that are probably homes. Used when
  /// includeUnaddressedBuildings is on.
  static const _homeBuildings =
      'house|residential|detached|semidetached_house|terrace|apartments|bungalow|yes';

  /// Builds the Overpass QL query. Public for tests.
  static String buildQuery(
    List<LatLng> polygon, {
    bool includeUnaddressedBuildings = false,
  }) {
    final poly = polygon
        .map(
          (p) =>
              '${p.latitude.toStringAsFixed(6)} ${p.longitude.toStringAsFixed(6)}',
        )
        .join(' ');
    return '[out:json][timeout:25];'
        '('
        'nwr["addr:housenumber"](poly:"$poly");'
        '${includeUnaddressedBuildings ? 'way["building"~"^($_homeBuildings)\$"][!"addr:housenumber"](poly:"$poly");' : ''}'
        ');'
        'out center tags ${kMaxResults + 200};';
  }

  static const int kMaxResults = 1500;

  /// Turns an Overpass JSON response into houses. Skips shops, offices and
  /// other obvious non-homes, merges duplicates (the same address is often
  /// tagged on both a building and an entrance node), and drops anything
  /// outside [polygon]. Public for tests.
  static List<House> parse(String body, List<LatLng> polygon) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    final elements = (json['elements'] as List<dynamic>?) ?? const [];
    final seen = <String>{};
    final out = <House>[];

    for (final raw in elements) {
      final e = raw as Map<String, dynamic>;
      final tags = (e['tags'] as Map<String, dynamic>?) ?? const {};
      if (!_looksResidential(tags)) continue;

      final LatLng point;
      if (e['lat'] is num && e['lon'] is num) {
        point = LatLng(
          (e['lat'] as num).toDouble(),
          (e['lon'] as num).toDouble(),
        );
      } else if (e['center'] is Map) {
        final c = e['center'] as Map<String, dynamic>;
        point = LatLng(
          (c['lat'] as num).toDouble(),
          (c['lon'] as num).toDouble(),
        );
      } else {
        continue;
      }
      if (polygon.length >= 3 && !pointInPolygon(point, polygon)) continue;

      final number = (tags['addr:housenumber'] as String?)?.trim();
      final street =
          (tags['addr:street'] as String?)?.trim() ??
          (tags['addr:place'] as String?)?.trim();
      final unit =
          (tags['addr:unit'] as String?)?.trim() ??
          (tags['addr:flats'] as String?)?.trim();

      String? address;
      if (number != null && number.isNotEmpty) {
        address = (street == null || street.isEmpty)
            ? number
            : '$number ${abbreviateStreet(street)}';
      }

      final house = House(
        // No "/" allowed: the id becomes part of a Firestore document id.
        id: 'osm-${e['type']}-${e['id']}',
        point: point,
        address: address,
        unit: (unit == null || unit.isEmpty) ? null : unit,
      );
      if (seen.add(addressKey(house))) out.add(house);
      if (out.length >= kMaxResults) break;
    }
    return out;
  }

  static bool _looksResidential(Map<String, dynamic> tags) {
    const notHomes = {
      'shop',
      'office',
      'amenity',
      'tourism',
      'craft',
      'leisure',
    };
    for (final k in notHomes) {
      if (tags.containsKey(k)) return false;
    }
    const nonHomeBuildings = {
      'commercial',
      'retail',
      'industrial',
      'warehouse',
      'garage',
      'garages',
      'shed',
      'church',
      'school',
      'office',
      'hospital',
      'parking',
      'roof',
      'service',
      'kiosk',
      'supermarket',
      'hotel',
      'university',
      'public',
    };
    if (nonHomeBuildings.contains(tags['building'])) return false;
    return true;
  }

  /// "Main Street" -> "Main St", the way canvass lists usually print it.
  static String abbreviateStreet(String street) {
    const map = {
      'Street': 'St',
      'Avenue': 'Ave',
      'Road': 'Rd',
      'Boulevard': 'Blvd',
      'Drive': 'Dr',
      'Lane': 'Ln',
      'Court': 'Ct',
      'Place': 'Pl',
      'Terrace': 'Ter',
      'Circle': 'Cir',
      'Parkway': 'Pkwy',
      'Highway': 'Hwy',
      'North': 'N',
      'South': 'S',
      'East': 'E',
      'West': 'W',
    };
    return street.split(' ').map((w) => map[w] ?? w).join(' ');
  }

  /// Houses inside [polygon]. Throws [OverpassException] with a readable
  /// message on failure.
  static Future<List<House>> housesInArea(
    List<LatLng> polygon, {
    bool includeUnaddressedBuildings = false,
    http.Client? client,
  }) async {
    if (polygon.length < 3) {
      throw const OverpassException('Draw at least 3 corners first.');
    }
    final query = buildQuery(
      polygon,
      includeUnaddressedBuildings: includeUnaddressedBuildings,
    );
    final c = client ?? http.Client();
    Object? lastError;
    try {
      for (final url in _endpoints) {
        try {
          final res = await c
              .post(
                Uri.parse(url),
                body: {'data': query},
                // Overpass asks apps to identify themselves. Browsers set
                // their own User-Agent, so only send it on phones.
                headers: kIsWeb ? null : const {'User-Agent': _userAgent},
              )
              .timeout(const Duration(seconds: 40));
          if (res.statusCode == 200) return parse(res.body, polygon);
          if (res.statusCode == 429 || res.statusCode == 504) {
            lastError = 'The map data server is busy (${res.statusCode}).';
            continue;
          }
          lastError = 'Map data server answered ${res.statusCode}.';
        } catch (e) {
          lastError = e;
        }
      }
    } finally {
      if (client == null) c.close();
    }
    throw OverpassException(
      'Could not load houses for this area. $lastError\n'
      'Try a smaller area, or add houses by tapping the map.',
    );
  }
}

class OverpassException implements Exception {
  final String message;
  const OverpassException(this.message);
  @override
  String toString() => message;
}
