import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'geo.dart';
import 'location_service.dart';
import 'map_widgets.dart';
import 'models.dart';
import 'widgets.dart';

enum HouseFilter { all, todo, revisit, done }

enum HouseSort { walk, nearest }

/// Map of a group's houses plus a draggable list, shared by the organizer's
/// group screen and the canvasser's group screen.
class GroupHousesView extends StatefulWidget {
  final HouseGroup group;
  final Map<String, HouseResult> results;
  final void Function(House house) onHouseTap;

  /// Widgets shown above the house list (assignment, instructions…).
  final List<Widget> header;

  /// Show the device location and offer "nearest first".
  final bool useLocation;

  /// Which filter to start on.
  final HouseFilter initialFilter;

  const GroupHousesView({
    super.key,
    required this.group,
    required this.results,
    required this.onHouseTap,
    this.header = const [],
    this.useLocation = false,
    this.initialFilter = HouseFilter.all,
  });

  @override
  State<GroupHousesView> createState() => _GroupHousesViewState();
}

class _GroupHousesViewState extends State<GroupHousesView> {
  final _mapController = MapController();
  late HouseFilter _filter = widget.initialFilter;
  HouseSort _sort = HouseSort.walk;
  String? _focusedId;

  @override
  void initState() {
    super.initState();
    if (widget.useLocation) LocationService.start();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  bool _matches(House h) {
    final r = widget.results[h.id];
    return switch (_filter) {
      HouseFilter.all => true,
      HouseFilter.todo => r == null,
      HouseFilter.revisit => r != null && r.outcome.needsRevisit,
      HouseFilter.done => r != null && !r.outcome.needsRevisit,
    };
  }

  List<House> _visible(LatLng? me) {
    final filtered = widget.group.houses.where(_matches);
    if (_sort == HouseSort.nearest && me != null) {
      return byDistance(filtered, me);
    }
    return walkOrder(filtered);
  }

  void _tapHouse(House h) {
    setState(() => _focusedId = h.id);
    widget.onHouseTap(h);
  }

  void _focus(House h) {
    setState(() => _focusedId = h.id);
    _mapController.move(h.point, 18.5);
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final scheme = Theme.of(context).colorScheme;

    return ValueListenableBuilder<LatLng?>(
      valueListenable: LocationService.position,
      builder: (context, me, _) {
        final visible = _visible(widget.useLocation ? me : null);
        final stats = GroupStats.of(group.houses, widget.results);
        return Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: fitMapOptions(
                group.area.length >= 3 ? group.area : group.points,
                padding: const EdgeInsets.fromLTRB(40, 60, 40, 300),
              ),
              children: [
                buildTileLayer(),
                PolygonLayer(
                  polygons: [
                    if (groupOutline(group).length >= 3)
                      groupPolygon(group, scheme.primary, faded: true),
                  ],
                ),
                houseMarkers(
                  context,
                  group.houses,
                  widget.results,
                  onTap: _tapHouse,
                  selectedId: _focusedId,
                ),
                if (widget.useLocation && me != null)
                  MarkerLayer(markers: [myLocationMarker(me)]),
              ],
            ),
            const MapCredit(),
            const OutcomeLegend(),
            if (widget.useLocation && me != null)
              Positioned(
                right: 12,
                top: 64,
                child: FloatingActionButton.small(
                  heroTag: null,
                  tooltip: 'Center on me',
                  onPressed: () => _mapController.move(me, 18),
                  child: const Icon(Icons.my_location),
                ),
              ),
            DraggableScrollableSheet(
              initialChildSize: 0.38,
              minChildSize: 0.14,
              maxChildSize: 0.92,
              builder: (context, controller) => Material(
                elevation: 8,
                color: scheme.surface,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
                clipBehavior: Clip.antiAlias,
                child: CustomScrollView(
                  controller: controller,
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverList.list(
                        children: [
                          const SheetHandle(),
                          Text(
                            '${stats.visited} of ${stats.total} doors knocked',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 8),
                          OutcomeProgressBar(stats: stats),
                          const SizedBox(height: 8),
                          OutcomeChips(stats: stats),
                          const SizedBox(height: 12),
                          ...widget.header,
                          _filterBar(stats, me),
                          const SizedBox(height: 4),
                        ],
                      ),
                    ),
                    if (visible.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(switch (_filter) {
                            HouseFilter.todo =>
                              'Every door has been knocked. Nice work!',
                            HouseFilter.revisit => 'No doors need another try.',
                            HouseFilter.done => 'No finished doors yet.',
                            HouseFilter.all => 'This group has no houses.',
                          }, textAlign: TextAlign.center),
                        ),
                      ),
                    SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, i) => _HouseTile(
                        house: visible[i],
                        result: widget.results[visible[i].id],
                        me: widget.useLocation ? me : null,
                        selected: visible[i].id == _focusedId,
                        onTap: () => _tapHouse(visible[i]),
                        onLocate: () => _focus(visible[i]),
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 32)),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _filterBar(GroupStats stats, LatLng? me) {
    final doneCount = stats.visited - stats.toRevisit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (f, label) in [
              (HouseFilter.all, 'All ${stats.total}'),
              (HouseFilter.todo, 'To knock ${stats.remaining}'),
              (HouseFilter.revisit, 'Revisit ${stats.toRevisit}'),
              (HouseFilter.done, 'Done $doneCount'),
            ])
              ChoiceChip(
                label: Text(label),
                visualDensity: VisualDensity.compact,
                // Tight enough that all four fit on one line on a phone.
                padding: const EdgeInsets.symmetric(horizontal: 2),
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                showCheckmark: false,
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
          ],
        ),
        if (widget.useLocation)
          Row(
            children: [
              const Icon(Icons.sort, size: 18),
              const SizedBox(width: 6),
              const Text('Sort:'),
              const SizedBox(width: 4),
              TextButton(
                onPressed: () => setState(() => _sort = HouseSort.walk),
                style: TextButton.styleFrom(
                  foregroundColor: _sort == HouseSort.walk
                      ? null
                      : Theme.of(context).colorScheme.outline,
                ),
                child: const Text('By street'),
              ),
              TextButton(
                onPressed: me == null
                    ? null
                    : () => setState(() => _sort = HouseSort.nearest),
                style: TextButton.styleFrom(
                  foregroundColor: _sort == HouseSort.nearest
                      ? null
                      : Theme.of(context).colorScheme.outline,
                ),
                child: Text(
                  me == null ? 'Nearest (no location)' : 'Nearest first',
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _HouseTile extends StatelessWidget {
  final House house;
  final HouseResult? result;
  final LatLng? me;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLocate;

  const _HouseTile({
    required this.house,
    required this.result,
    required this.me,
    required this.selected,
    required this.onTap,
    required this.onLocate,
  });

  @override
  Widget build(BuildContext context) {
    final r = result;
    final status = r == null
        ? 'Not visited yet'
        : r.outcome == Outcome.surveyed && (r.name ?? '').isNotEmpty
        ? 'Surveyed · ${r.name}'
        : r.outcome.label;
    final extra = [
      if (r != null && r.visits > 1) '${r.visits} visits',
      if (me != null) formatDistance(metersBetween(me!, house.point)),
    ].join(' · ');

    return ListTile(
      selected: selected,
      leading: HousePin(
        color: outcomeColor(context, r?.outcome),
        icon: outcomeIcon(r?.outcome),
        size: 34,
      ),
      title: HouseAddressText(house: house),
      subtitle: Text(extra.isEmpty ? status : '$status · $extra'),
      trailing: IconButton(
        tooltip: 'Show on map',
        icon: const Icon(Icons.center_focus_strong_outlined),
        onPressed: onLocate,
      ),
      onTap: onTap,
    );
  }
}
