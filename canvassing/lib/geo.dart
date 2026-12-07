import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import 'models.dart';

/// Pure geometry and sorting helpers. No Flutter or Firebase here, so it's
/// all covered by plain unit tests.

const Distance _distance = Distance();

/// Meters between two points.
double metersBetween(LatLng a, LatLng b) => _distance(a, b);

/// Ray-casting point-in-polygon test. [polygon] need not be closed.
bool pointInPolygon(LatLng p, List<LatLng> polygon) {
  if (polygon.length < 3) return false;
  var inside = false;
  for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
    final xi = polygon[i].longitude, yi = polygon[i].latitude;
    final xj = polygon[j].longitude, yj = polygon[j].latitude;
    final crosses =
        (yi > p.latitude) != (yj > p.latitude) &&
        p.longitude < (xj - xi) * (p.latitude - yi) / (yj - yi) + xi;
    if (crosses) inside = !inside;
  }
  return inside;
}

/// Smallest convex outline around [points] (Andrew's monotone chain).
/// Returns the points unchanged when there are fewer than 3.
List<LatLng> convexHull(List<LatLng> points) {
  final pts =
      {for (final p in points) '${p.latitude},${p.longitude}': p}.values
          .toList()
        ..sort(
          (a, b) => a.longitude != b.longitude
              ? a.longitude.compareTo(b.longitude)
              : a.latitude.compareTo(b.latitude),
        );
  if (pts.length < 3) return pts;

  double cross(LatLng o, LatLng a, LatLng b) =>
      (a.longitude - o.longitude) * (b.latitude - o.latitude) -
      (a.latitude - o.latitude) * (b.longitude - o.longitude);

  final lower = <LatLng>[];
  for (final p in pts) {
    while (lower.length >= 2 &&
        cross(lower[lower.length - 2], lower.last, p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }
  final upper = <LatLng>[];
  for (final p in pts.reversed) {
    while (upper.length >= 2 &&
        cross(upper[upper.length - 2], upper.last, p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }
  lower.removeLast();
  upper.removeLast();
  return [...lower, ...upper];
}

/// Average of the points (good enough at neighborhood scale).
LatLng centroid(List<LatLng> points) {
  if (points.isEmpty) return const LatLng(0, 0);
  var lat = 0.0, lng = 0.0;
  for (final p in points) {
    lat += p.latitude;
    lng += p.longitude;
  }
  return LatLng(lat / points.length, lng / points.length);
}

/// Outline to draw for a group: the area the organizer drew, or a hull
/// around the houses pushed outward slightly so edge houses sit inside.
List<LatLng> groupOutline(HouseGroup group) {
  if (group.area.length >= 3) return group.area;
  final hull = convexHull(group.points);
  if (hull.length < 3) return const [];
  final c = centroid(hull);
  const pad = 0.00025; // ~25 m
  return [for (final p in hull) _pushAway(p, c, pad)];
}

LatLng _pushAway(LatLng p, LatLng from, double by) {
  final dLat = p.latitude - from.latitude;
  final dLng = p.longitude - from.longitude;
  final len = math.sqrt(dLat * dLat + dLng * dLng);
  if (len == 0) return p;
  return LatLng(p.latitude + dLat / len * by, p.longitude + dLng / len * by);
}

// ---------------------------------------------------------------------------
// Addresses
// ---------------------------------------------------------------------------

/// Splits "123B Main St" into number 123, suffix "B", street "Main St".
/// Returns null when the address doesn't start with a number.
({int number, String suffix, String street})? parseAddress(String? address) {
  if (address == null) return null;
  final m = RegExp(r'^\s*(\d+)\s*([A-Za-z]?(?:-\d+)?)\s+(.+)$')
      .firstMatch(address);
  if (m == null) return null;
  return (
    number: int.parse(m.group(1)!),
    suffix: m.group(2)!,
    street: m.group(3)!.trim(),
  );
}

/// Sorts houses the way a canvasser walks a neighborhood: street by street,
/// one side of the street (odd numbers) then the other (even), in number
/// order. Houses without a parsed address go last, nearest-first from the
/// previous house.
List<House> walkOrder(Iterable<House> houses) {
  final withAddress = <(House, ({int number, String suffix, String street}))>[];
  final without = <House>[];
  for (final h in houses) {
    final parsed = parseAddress(h.address);
    if (parsed == null) {
      without.add(h);
    } else {
      withAddress.add((h, parsed));
    }
  }

  withAddress.sort((a, b) {
    final street = a.$2.street.toLowerCase().compareTo(
      b.$2.street.toLowerCase(),
    );
    if (street != 0) return street;
    final side = (a.$2.number % 2).compareTo(b.$2.number % 2);
    if (side != 0) return -side; // odd side first
    final num = a.$2.number.compareTo(b.$2.number);
    if (num != 0) return num;
    final suffix = a.$2.suffix.compareTo(b.$2.suffix);
    if (suffix != 0) return suffix;
    return (a.$1.unit ?? '').compareTo(b.$1.unit ?? '');
  });

  final ordered = [for (final e in withAddress) e.$1];
  final start = ordered.isNotEmpty ? ordered.last.point : null;
  return [...ordered, ...nearestNeighborOrder(without, start: start)];
}

/// Greedy nearest-neighbor ordering starting at [start] (or the first house).
List<House> nearestNeighborOrder(List<House> houses, {LatLng? start}) {
  final left = List.of(houses);
  final out = <House>[];
  var here = start ?? (left.isEmpty ? null : left.first.point);
  while (left.isNotEmpty) {
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < left.length; i++) {
      final d = metersBetween(here!, left[i].point);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    final next = left.removeAt(best);
    out.add(next);
    here = next.point;
  }
  return out;
}

/// Houses sorted by straight-line distance from [from].
List<House> byDistance(Iterable<House> houses, LatLng from) {
  final list = houses.toList();
  list.sort(
    (a, b) =>
        metersBetween(from, a.point).compareTo(metersBetween(from, b.point)),
  );
  return list;
}

/// Unique key for spotting the same address twice.
String addressKey(House h) {
  final a = (h.address ?? '').toLowerCase().replaceAll(
    RegExp(r'[^a-z0-9]'),
    '',
  );
  final u = (h.unit ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (a.isEmpty) {
    return '${h.point.latitude.toStringAsFixed(5)},'
        '${h.point.longitude.toStringAsFixed(5)}';
  }
  return '$a|$u';
}

/// "1.2 mi" or "350 ft".
String formatDistance(double meters) {
  final feet = meters * 3.28084;
  if (feet < 1000) return '${(feet / 10).round() * 10} ft';
  final miles = meters / 1609.344;
  return '${miles.toStringAsFixed(miles < 10 ? 1 : 0)} mi';
}

/// Random-enough id for a hand-added house.
String newHouseId() {
  final r = math.Random();
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return 'h_${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}'
      '${List.generate(5, (_) => chars[r.nextInt(chars.length)]).join()}';
}
