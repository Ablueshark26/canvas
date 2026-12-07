import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import 'map_widgets.dart' show mapboxToken, useMapbox;

/// Street addresses and address search from Mapbox.
///
/// Every call returns null (instead of throwing) when there is no Mapbox
/// token, no network, or Mapbox has no answer, so screens can fall back to
/// plain coordinates.
///
/// Results are cached in memory only. Mapbox's terms don't allow storing
/// temporary geocoding results in your own database.
class MapboxService {
  MapboxService._();

  static final Map<String, Future<String?>> _addressCache = {};

  // Shared, already-finished futures. Returning the same instance every time
  // keeps FutureBuilders from restarting on each rebuild.
  static final Future<String?> _noAddress = Future.value(null);

  static String _pointKey(LatLng p) =>
      '${p.latitude.toStringAsFixed(6)},${p.longitude.toStringAsFixed(6)}';

  // ---- Addresses ----------------------------------------------------------

  /// A short street address for a point, like "123 Main St", or null.
  static Future<String?> addressFor(LatLng point) {
    if (!useMapbox) return _noAddress;

    final key = _pointKey(point);
    return _addressCache.putIfAbsent(key, () async {
      try {
        return await _reverseGeocode(point) ??
            await _reverseGeocode(point, anyType: true);
      } catch (_) {
        _addressCache.remove(key);
        return null;
      }
    });
  }

  /// Address search as the user types. Results near [near] rank first.
  /// Returns an empty list on any failure. Not cached, because every
  /// keystroke is a different query.
  static Future<List<AddressSuggestion>> searchAddresses(
    String query, {
    LatLng? near,
  }) async {
    final q = query.trim();
    if (!useMapbox || q.length < 3) return const [];

    try {
      final uri = Uri(
        scheme: 'https',
        host: 'api.mapbox.com',
        pathSegments: ['geocoding', 'v5', 'mapbox.places', '$q.json'],
        queryParameters: {
          'autocomplete': 'true',
          'limit': '5',
          'types': 'address,poi',
          if (near != null) 'proximity': '${near.longitude},${near.latitude}',
          'access_token': mapboxToken,
        },
      );

      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return const [];

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final features = body['features'] as List<dynamic>? ?? const [];
      return [
        for (final f in features)
          if ((f as Map<String, dynamic>)['center'] is List &&
              f['place_name'] is String)
            AddressSuggestion(
              label: f['place_name'] as String,
              point: LatLng(
                ((f['center'] as List)[1] as num).toDouble(),
                ((f['center'] as List)[0] as num).toDouble(),
              ),
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<String?> _reverseGeocode(
    LatLng point, {
    bool anyType = false,
  }) async {
    final uri = Uri.https(
      'api.mapbox.com',
      '/geocoding/v5/mapbox.places/${point.longitude},${point.latitude}.json',
      {
        if (!anyType) 'types': 'address',
        'limit': '1',
        'access_token': mapboxToken,
      },
    );

    final res = await http.get(uri).timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Geocoding failed (${res.statusCode})');
    }

    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final features = body['features'] as List<dynamic>? ?? const [];
    if (features.isEmpty) return null;

    final f = features.first as Map<String, dynamic>;
    final street = f['text'] as String?;
    if (street == null || street.isEmpty) return null;
    final number = f['address'] as String?;
    return (number != null && number.isNotEmpty) ? '$number $street' : street;
  }
}

/// One result from an address search.
class AddressSuggestion {
  /// Full readable address, like "123 Main St, Springfield, Illinois 62701".
  final String label;
  final LatLng point;

  const AddressSuggestion({required this.label, required this.point});
}
