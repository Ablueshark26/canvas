import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import 'brand.dart';
import 'canvasser_group_screen.dart';
import 'firestore_service.dart';
import 'geo.dart';
import 'map_widgets.dart';
import 'models.dart';
import 'widgets.dart';

/// Canvasser home: every assigned house group as a shaded area on the map,
/// with the list in a draggable sheet. Tap a group to focus it, then open
/// it to start knocking doors.
class CanvasserHome extends StatefulWidget {
  final AppUser user;
  const CanvasserHome({super.key, required this.user});

  @override
  State<CanvasserHome> createState() => _CanvasserHomeState();
}

class _CanvasserHomeState extends State<CanvasserHome> {
  late final Stream<List<HouseGroup>> _stream = Db.myGroups();
  late final Stream<List<HouseResult>> _mine = Db.myResults();
  final MapController _mapController = MapController();
  String? _selectedId;

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _select(HouseGroup group) {
    setState(() => _selectedId = group.id);
    fitCamera(_mapController, [...groupOutline(group), ...group.points]);
  }

  void _showAll(List<HouseGroup> groups) {
    setState(() => _selectedId = null);
    fitCamera(_mapController, [
      for (final g in groups) ...[...groupOutline(g), ...g.points],
    ]);
  }

  void _open(HouseGroup group) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CanvasserGroupScreen(groupId: group.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const Padding(
          padding: EdgeInsets.only(left: 16),
          child: Center(child: LookoutMark(height: 17)),
        ),
        leadingWidth: 56,
        titleSpacing: 6,
        title: const Text('Your doors'),
        actions: [
          UserMenuButton(user: widget.user),
          const SizedBox(width: 8),
        ],
      ),
      body: StreamBuilder<List<HouseGroup>>(
        stream: _stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return MessageView(
              icon: Icons.error_outline,
              title: 'Could not load your groups',
              message: '${snap.error}',
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final groups = snap.data!;
          if (groups.isEmpty) {
            return const MessageView(
              icon: Icons.holiday_village_outlined,
              title: 'Nothing on your list yet',
              message:
                  'Once your organizer gives you a group of houses, it '
                  'shows up here on its own. No need to refresh.',
            );
          }
          return _buildContent(groups);
        },
      ),
    );
  }

  Widget _buildContent(List<HouseGroup> groups) {
    HouseGroup? selected;
    for (final g in groups) {
      if (g.id == _selectedId) selected = g;
    }
    final allPoints = [
      for (final g in groups) ...[...groupOutline(g), ...g.points],
    ];

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: fitMapOptions(
            allPoints,
            // The first frame can be laid out before the map has its
            // final size; fit again once it does.
            // (Moving the camera inside onMapReady itself stops the tiles
            // from loading, so wait one frame.)
            onMapReady: () => WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _selectedId == null) {
                fitCamera(_mapController, allPoints);
              }
            }),
          ),
          children: [
            buildTileLayer(),
            PolygonLayer(
              polygons: [
                for (var i = 0; i < groups.length; i++)
                  if (groupOutline(groups[i]).length >= 3)
                    groupPolygon(
                      groups[i],
                      groupColor(i),
                      faded: selected != null && groups[i].id != selected.id,
                    ),
              ],
            ),
            // Every door, as a dot in its group's color. Groups other than
            // the selected one fade back.
            MarkerLayer(
              markers: [
                for (var i = 0; i < groups.length; i++)
                  for (final h in groups[i].houses)
                    Marker(
                      point: h.point,
                      width: 12,
                      height: 12,
                      child: Opacity(
                        opacity: selected == null || selected.id == groups[i].id
                            ? 1
                            : 0.35,
                        child: Container(
                          decoration: BoxDecoration(
                            color: groupColor(i),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
            MarkerLayer(
              markers: [
                for (var i = 0; i < groups.length; i++)
                  if (groups[i].houses.isNotEmpty)
                    Marker(
                      point: centroid(groups[i].points),
                      width: 40,
                      height: 40,
                      child: GestureDetector(
                        onTap: () => _select(groups[i]),
                        child: Opacity(
                          opacity:
                              selected == null || selected.id == groups[i].id
                              ? 1
                              : 0.55,
                          child: NumberBadge(
                            number: i + 1,
                            color: groupColor(i),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ],
        ),
        const MapCredit(),
        MapSheet(
          children: (context) => [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          groups.length == 1
                              ? 'One group for you'
                              : '${groups.length} groups for you',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        _TodayLine(stream: _mine),
                      ],
                    ),
                  ),
                  if (selected != null && groups.length > 1)
                    TextButton(
                      onPressed: () => _showAll(groups),
                      child: const Text('Show all'),
                    ),
                ],
              ),
            ),
            for (var i = 0; i < groups.length; i++)
              _GroupCard(
                group: groups[i],
                number: i + 1,
                color: groupColor(i),
                isSelected: groups[i].id == selected?.id,
                onSelect: () => _select(groups[i]),
                onOpen: () => _open(groups[i]),
              ),
          ],
        ),
      ],
    );
  }
}

/// "12 doors today · 87 total"
class _TodayLine extends StatelessWidget {
  final Stream<List<HouseResult>> stream;
  const _TodayLine({required this.stream});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<HouseResult>>(
      stream: stream,
      builder: (context, snap) {
        final list = snap.data;
        if (list == null || list.isEmpty) return const SizedBox.shrink();
        final now = DateTime.now();
        final today = list.where((r) {
          final t = r.updatedAt;
          // Pending local writes have no server time yet: they're from now.
          if (t == null) return true;
          return t.year == now.year && t.month == now.month && t.day == now.day;
        }).length;
        return Text(
          '$today ${today == 1 ? 'door' : 'doors'} today · ${list.length} total',
          style: Theme.of(context).textTheme.bodySmall,
        );
      },
    );
  }
}

class _GroupCard extends StatefulWidget {
  final HouseGroup group;
  final int number;
  final Color color;
  final bool isSelected;
  final VoidCallback onSelect;
  final VoidCallback onOpen;

  const _GroupCard({
    required this.group,
    required this.number,
    required this.color,
    required this.isSelected,
    required this.onSelect,
    required this.onOpen,
  });

  @override
  State<_GroupCard> createState() => _GroupCardState();
}

class _GroupCardState extends State<_GroupCard> {
  late Stream<Map<String, HouseResult>> _results = Db.groupResults(
    widget.group.id,
  );

  @override
  void didUpdateWidget(covariant _GroupCard old) {
    super.didUpdateWidget(old);
    if (old.group.id != widget.group.id) {
      _results = Db.groupResults(widget.group.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final group = widget.group;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      color: widget.isSelected ? Brand.cream : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: widget.isSelected ? widget.color : scheme.outlineVariant,
          width: widget.isSelected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: widget.onSelect,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: StreamBuilder<Map<String, HouseResult>>(
            stream: _results,
            builder: (context, snap) {
              final stats = GroupStats.of(group.houses, snap.data ?? const {});
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      NumberBadge(
                        number: widget.number,
                        color: widget.color,
                        size: 34,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              group.name,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontFamily: Brand.display,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            Text(
                              stats.remaining == 0 && stats.total > 0
                                  ? 'All ${stats.total} doors knocked. Nice work.'
                                  : '${stats.remaining} of ${stats.total} '
                                        'doors left'
                                        '${stats.toRevisit > 0 ? ' · ${stats.toRevisit} to try again' : ''}',
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  OutcomeProgressBar(stats: stats, height: 8),
                  if (widget.isSelected) ...[
                    if (group.instructions.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.only(left: 10),
                        decoration: const BoxDecoration(
                          border: Border(
                            left: BorderSide(color: Brand.orange, width: 3),
                          ),
                        ),
                        child: Text(
                          group.instructions,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontStyle: FontStyle.italic),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: widget.onOpen,
                      icon: const Icon(Icons.arrow_forward),
                      iconAlignment: IconAlignment.end,
                      label: Text(
                        stats.visited == 0 ? 'Start knocking' : 'Keep going',
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
