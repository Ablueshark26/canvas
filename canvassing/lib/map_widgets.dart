import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import 'geo.dart';
import 'mapbox_service.dart';
import 'models.dart';

/// Change this to wherever you want new maps to start.
const LatLng kStartCenter = LatLng(40.7128, -74.0060);
const double kStartZoom = 12;

/// Your Mapbox public token (starts with "pk."). Pass it at build time:
///   flutter run --dart-define=MAPBOX_TOKEN=pk.your_token_here
///   flutter build appbundle --dart-define=MAPBOX_TOKEN=pk.your_token_here
///
/// Published (release) builds need it. The free OpenStreetMap tile server
/// does not allow apps to rely on it, so it is only used while developing
/// (debug and profile builds) when no token is set.
const String mapboxToken = String.fromEnvironment('MAPBOX_TOKEN');

/// Any classic Mapbox style works, e.g. streets-v12, light-v11, dark-v11.
const String _mapboxStyle = 'streets-v12';

final bool useMapbox = mapboxToken.isNotEmpty;

/// No map provider is allowed: a release build made without a token.
final bool _noTiles = !useMapbox && kReleaseMode;

/// The street map under everything else.
Widget buildTileLayer() {
  if (useMapbox) {
    return TileLayer(
      urlTemplate:
          'https://api.mapbox.com/styles/v1/mapbox/$_mapboxStyle/tiles/256/{z}/{x}/{y}@2x?access_token=$mapboxToken',
      userAgentPackageName: 'com.example.canvassing',
      maxNativeZoom: 22,
    );
  }
  if (_noTiles) return const _MissingMapKey();
  // Development only. See https://operations.osmfoundation.org/policies/tiles/
  return TileLayer(
    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    userAgentPackageName: 'com.example.canvassing',
    maxNativeZoom: 19,
  );
}

/// Shown instead of streets when a release build has no map token, so the
/// mistake is obvious before the app reaches anyone. Pins still work.
class _MissingMapKey extends StatelessWidget {
  const _MissingMapKey();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: const Color(0xFFE9E7E1),
      child: Align(
        alignment: Alignment.topCenter,
        child: Padding(
          // Below the buttons that float at the top of some maps.
          padding: const EdgeInsets.fromLTRB(24, 88, 24, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                'Street map unavailable: this build has no MAPBOX_TOKEN.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Each group gets its own color so groups are easy to tell apart.
/// Picked to sit beside the navy and orange brand colors.
const List<Color> kGroupColors = [
  Color(0xFF18213F), // navy
  Color(0xFFE0702A), // orange
  Color(0xFF2A7F86), // teal
  Color(0xFF7B4B94), // plum
  Color(0xFF6E7F2D), // olive
  Color(0xFFA8463A), // brick
  Color(0xFF3D6FB6), // blue
  Color(0xFF8A6A3B), // tan
];

Color groupColor(int index) => kGroupColors[index % kGroupColors.length];

/// Map credit, shown at the top-left because the bottom of the screen is
/// usually covered by a sheet. Mapbox requires its logo plus linked text
/// credit (including "Improve this map"); OpenStreetMap requires a link
/// to its copyright page. Tap the credit to see the links.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key});

  static const _links = [
    ('© Mapbox', 'https://www.mapbox.com/about/maps/', true),
    (
      '© OpenStreetMap contributors',
      'https://www.openstreetmap.org/copyright',
      false,
    ),
    ('Improve this map', 'https://www.mapbox.com/map-feedback/', true),
  ];

  void _showLinks(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, url, mapboxOnly) in _links)
              if (useMapbox || !mapboxOnly)
                ListTile(
                  title: Text(label),
                  trailing: const Icon(Icons.open_in_new, size: 18),
                  onTap: () => launchUrl(
                    Uri.parse(url),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_noTiles) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Semantics(
          button: true,
          label: 'Map credits',
          child: GestureDetector(
            onTap: () => _showLinks(context),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (useMapbox) ...[
                  Image.asset(
                    'assets/map/mapbox-logo.png',
                    width: 66,
                    height: 17,
                    semanticLabel: 'Mapbox',
                  ),
                  const SizedBox(width: 4),
                ],
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(200),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(
                      useMapbox
                          ? '© Mapbox © OpenStreetMap  ⓘ'
                          : '© OpenStreetMap contributors  ⓘ',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Pin color by outcome.
Color outcomeColor(BuildContext context, Outcome? outcome) {
  return switch (outcome) {
    null => Theme.of(context).colorScheme.primary,
    // Muted, slightly warm versions of the usual traffic-light colors so
    // they sit well on the cream and navy brand.
    Outcome.surveyed => const Color(0xFF2F8A5B),
    Outcome.notHome => const Color(0xFFE38B2C),
    Outcome.comeBack => const Color(0xFFC9A227),
    Outcome.declined => const Color(0xFFC4513D),
    Outcome.moved => const Color(0xFF8A90A3),
    Outcome.inaccessible => const Color(0xFF5E6272),
  };
}

IconData outcomeIcon(Outcome? outcome) {
  return switch (outcome) {
    null => Icons.home_outlined,
    Outcome.surveyed => Icons.check,
    Outcome.notHome => Icons.door_front_door_outlined,
    Outcome.comeBack => Icons.schedule,
    Outcome.declined => Icons.block,
    Outcome.moved => Icons.no_meeting_room_outlined,
    Outcome.inaccessible => Icons.lock_outline,
  };
}

/// Round house pin. Shows an icon for the outcome.
class HousePin extends StatelessWidget {
  final Color color;
  final IconData icon;
  final double size;
  final bool selected;

  const HousePin({
    super.key,
    required this.color,
    this.icon = Icons.home_outlined,
    this.size = 30,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? Colors.black : Colors.white,
          width: selected ? 3 : (size < 16 ? 1.5 : 2),
        ),
        boxShadow: const [
          BoxShadow(blurRadius: 4, color: Colors.black38, offset: Offset(0, 1)),
        ],
      ),
      child: size < 16
          ? null
          : Icon(icon, color: Colors.white, size: size * 0.55),
    );
  }
}

/// Round numbered badge (used for group numbers).
class NumberBadge extends StatelessWidget {
  final int number;
  final Color color;
  final double size;

  const NumberBadge({
    super.key,
    required this.number,
    required this.color,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: const [
          BoxShadow(blurRadius: 5, color: Colors.black38, offset: Offset(0, 2)),
        ],
      ),
      child: Text(
        '$number',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
          fontSize: size * 0.42,
        ),
      ),
    );
  }
}

/// Markers for every house in a group, colored by result.
/// Pin size for a map zoom level. Rowhouses can be 6 m apart, so when a
/// whole block is in view, pins shrink to dots instead of piling up; they
/// grow back to full size as you zoom in.
double pinSizeForZoom(double zoom, {double full = 30, double min = 10}) {
  final scaled = full * math.pow(2, zoom - 19).toDouble();
  return scaled.clamp(min, full);
}

/// Markers for every house in a group, colored by result.
MarkerLayer houseMarkers(
  BuildContext context,
  List<House> houses,
  Map<String, HouseResult> results, {
  void Function(House)? onTap,
  String? selectedId,
  double size = 30,
}) {
  return MarkerLayer(
    markers: [
      for (final h in houses)
        Marker(
          point: h.point,
          width: size + 6,
          height: size + 6,
          child: Builder(
            builder: (context) {
              final selected = h.id == selectedId;
              final s = selected
                  ? size
                  : pinSizeForZoom(MapCamera.of(context).zoom, full: size);
              return Center(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onTap == null ? null : () => onTap(h),
                  child: HousePin(
                    color: outcomeColor(context, results[h.id]?.outcome),
                    icon: outcomeIcon(results[h.id]?.outcome),
                    size: s,
                    selected: selected,
                  ),
                ),
              );
            },
          ),
        ),
    ],
  );
}

/// Shaded outline around a group.
Polygon groupPolygon(HouseGroup group, Color color, {bool faded = false}) {
  return Polygon(
    points: groupOutline(group),
    color: color.withAlpha(faded ? 20 : 45),
    borderColor: color.withAlpha(faded ? 90 : 220),
    borderStrokeWidth: faded ? 1.5 : 2.5,
  );
}

/// Blue dot for the device's location.
Marker myLocationMarker(LatLng point) {
  return Marker(
    point: point,
    width: 22,
    height: 22,
    child: Container(
      decoration: BoxDecoration(
        color: Colors.blue,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 3),
        boxShadow: const [BoxShadow(blurRadius: 6, color: Colors.black38)],
      ),
    ),
  );
}

/// Starts a map zoomed to fit the given points.
MapOptions fitMapOptions(
  List<LatLng> points, {
  EdgeInsets padding = const EdgeInsets.fromLTRB(40, 40, 40, 300),
  void Function(TapPosition, LatLng)? onTap,
  VoidCallback? onMapReady,
}) {
  if (points.length >= 2) {
    return MapOptions(
      initialCameraFit: CameraFit.coordinates(
        coordinates: points,
        padding: padding,
        // Rowhouses can be 6 m apart: zoom in far enough to separate pins.
        maxZoom: 19.5,
      ),
      onTap: onTap,
      onMapReady: onMapReady,
    );
  }
  return MapOptions(
    initialCenter: points.isEmpty ? kStartCenter : points.first,
    initialZoom: points.isEmpty ? kStartZoom : 17,
    onTap: onTap,
    onMapReady: onMapReady,
  );
}

/// Moves an existing map to fit [points].
void fitCamera(
  MapController controller,
  List<LatLng> points, {
  EdgeInsets padding = const EdgeInsets.fromLTRB(40, 40, 40, 300),
}) {
  if (points.isEmpty) return;
  if (points.length == 1) {
    controller.move(points.first, 17);
    return;
  }
  controller.fitCamera(
    CameraFit.coordinates(coordinates: points, padding: padding, maxZoom: 19.5),
  );
}

/// A house's address: the stored one, or looked up from Mapbox, or the
/// coordinates as a last resort.
class HouseAddressText extends StatelessWidget {
  final House house;
  final TextStyle? style;
  final int maxLines;

  const HouseAddressText({
    super.key,
    required this.house,
    this.style,
    this.maxLines = 1,
  });

  @override
  Widget build(BuildContext context) {
    final known = house.fullAddress;
    if (known != null) {
      return Text(
        known,
        style: style,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
      );
    }
    return FutureBuilder<String?>(
      future: MapboxService.addressFor(house.point),
      builder: (context, snap) {
        final String text;
        if (snap.connectionState != ConnectionState.done) {
          text = 'Finding address…';
        } else {
          final found = snap.data;
          text = found != null
              ? (house.unit == null ? found : '$found, ${house.unit}')
              : '${house.point.latitude.toStringAsFixed(5)}, '
                    '${house.point.longitude.toStringAsFixed(5)}';
        }
        return Text(
          text,
          style: style,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

/// Small legend explaining pin colors. Put it in a Stack over the map.
class OutcomeLegend extends StatelessWidget {
  final Alignment alignment;
  const OutcomeLegend({super.key, this.alignment = Alignment.topRight});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final entries = <(Outcome?, String)>[
      (null, 'Not visited'),
      for (final o in Outcome.values) (o, o.shortLabel),
    ];
    return Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: SizedBox(
          width: 150,
          child: Material(
            elevation: 2,
            color: scheme.surface.withAlpha(235),
            borderRadius: BorderRadius.circular(10),
            child: Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                dense: true,
                tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                visualDensity: VisualDensity.compact,
                shape: const RoundedRectangleBorder(),
                title: const Text('Legend', style: TextStyle(fontSize: 13)),
                leading: const Icon(Icons.info_outline, size: 18),
                children: [
                  for (final (o, label) in entries)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          HousePin(
                            color: outcomeColor(context, o),
                            icon: outcomeIcon(o),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          Text(label, style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
