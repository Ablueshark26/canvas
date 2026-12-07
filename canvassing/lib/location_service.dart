import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// The device's live location, shared across screens. Asks for permission
/// the first time [start] is called. [position] stays null if location is
/// off, denied, or unsupported, and every screen works without it.
class LocationService {
  LocationService._();

  static final ValueNotifier<LatLng?> position = ValueNotifier<LatLng?>(null);
  static final ValueNotifier<String?> problem = ValueNotifier<String?>(null);

  static StreamSubscription<Position>? _sub;

  static Future<void> start() async {
    if (_sub != null) return;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        problem.value = 'Location is turned off on this device.';
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        problem.value = 'Location permission was not granted.';
        return;
      }
      problem.value = null;
      _sub =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 5,
            ),
          ).listen(
            (p) => position.value = LatLng(p.latitude, p.longitude),
            onError: (Object e) => problem.value = 'Location unavailable: $e',
          );
    } catch (e) {
      // Missing plugin (e.g. desktop builds) or platform error.
      problem.value = 'Location unavailable on this device.';
    }
  }

  static Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }
}
