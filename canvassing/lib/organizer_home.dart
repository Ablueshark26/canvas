import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'brand.dart';
import 'csv_export.dart';
import 'firestore_service.dart';
import 'geo.dart';
import 'group_detail_screen.dart';
import 'group_editor_screen.dart';
import 'map_widgets.dart';
import 'models.dart';
import 'widgets.dart';

typedef AllResults = Map<String, Map<String, HouseResult>>;

/// Organizer home: tabs for house groups, a map of all groups, the team,
/// and overall results. Groups and results are streamed once here and
/// shared by every tab.
class OrganizerHome extends StatefulWidget {
  final AppUser user;
  const OrganizerHome({super.key, required this.user});

  @override
  State<OrganizerHome> createState() => _OrganizerHomeState();
}

class _OrganizerHomeState extends State<OrganizerHome> {
  late final Stream<List<HouseGroup>> _groups = Db.allGroups();
  late final Stream<AllResults> _results = Db.allResults();
  int _tab = 0;

  static const _titles = ['Groups', 'Map', 'Team', 'Results'];

  /// Newest first, kept so a new group's map can open near the last one.
  List<HouseGroup> _latestGroups = const [];

  void _newGroup() {
    LatLng? near;
    for (final g in _latestGroups) {
      if (g.houses.isNotEmpty && !g.isArchived) {
        near = centroid(g.points);
        break;
      }
    }
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => GroupEditorScreen(startAt: near)),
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
        title: Text(_titles[_tab]),
        actions: [
          UserMenuButton(user: widget.user),
          const SizedBox(width: 8),
        ],
      ),
      body: StreamBuilder<List<HouseGroup>>(
        stream: _groups,
        builder: (context, gSnap) {
          if (gSnap.hasError) {
            return MessageView(
              icon: Icons.error_outline,
              title: 'Could not load house groups',
              message: '${gSnap.error}',
            );
          }
          if (!gSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return StreamBuilder<AllResults>(
            stream: _results,
            builder: (context, rSnap) {
              final groups = gSnap.data!;
              _latestGroups = groups;
              final results = rSnap.data ?? const {};
              return IndexedStack(
                index: _tab,
                children: [
                  _GroupsTab(
                    groups: groups,
                    results: results,
                    onNew: _newGroup,
                  ),
                  _MapTab(groups: groups, results: results),
                  _TeamTab(groups: groups, results: results),
                  _ResultsTab(groups: groups, results: results),
                ],
              );
            },
          );
        },
      ),
      floatingActionButton: _tab == 0
          ? FloatingActionButton.extended(
              onPressed: _newGroup,
              icon: const Icon(Icons.add),
              label: const Text('New group'),
            )
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.holiday_village_outlined),
            selectedIcon: Icon(Icons.holiday_village),
            label: 'Groups',
          ),
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            selectedIcon: Icon(Icons.map),
            label: 'Map',
          ),
          NavigationDestination(
            icon: Icon(Icons.group_outlined),
            selectedIcon: Icon(Icons.group),
            label: 'Team',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Results',
          ),
        ],
      ),
    );
  }
}

String _plural(int n, String word) => '$n ${n == 1 ? word : '${word}s'}';

/// Top-center of a group's outline, for placing a label above it.
LatLng _northOf(HouseGroup g) {
  final pts = groupOutline(g).isNotEmpty ? groupOutline(g) : g.points;
  var top = pts.first.latitude;
  for (final p in pts) {
    if (p.latitude > top) top = p.latitude;
  }
  return LatLng(top, centroid(g.points).longitude);
}

void _openGroup(BuildContext context, HouseGroup g) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => GroupDetailScreen(groupId: g.id)),
  );
}

// ---------------------------------------------------------------------------
// Groups tab
// ---------------------------------------------------------------------------

class _GroupsTab extends StatefulWidget {
  final List<HouseGroup> groups;
  final AllResults results;
  final VoidCallback onNew;

  const _GroupsTab({
    required this.groups,
    required this.results,
    required this.onNew,
  });

  @override
  State<_GroupsTab> createState() => _GroupsTabState();
}

class _GroupsTabState extends State<_GroupsTab> {
  bool _showArchived = false;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final archivedCount = widget.groups.where((g) => g.isArchived).length;
    final q = _query.toLowerCase();
    final shown = widget.groups.where((g) {
      if (g.isArchived != _showArchived) return false;
      if (q.isEmpty) return true;
      return g.name.toLowerCase().contains(q) ||
          g.assigneeSummary.toLowerCase().contains(q);
    }).toList();

    if (widget.groups.isEmpty) {
      return MessageView(
        icon: Icons.holiday_village_outlined,
        title: 'Start with a few blocks',
        message:
            'A group is a handful of houses you hand to your canvassers. '
            'Drop a few points on the map and we\'ll find the doors inside.',
        action: Column(
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(200, 48)),
              onPressed: widget.onNew,
              icon: const Icon(Icons.add),
              label: const Text('Make your first group'),
            ),
            const SizedBox(height: 12),
            const _LegacyImportBanner(),
          ],
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
      children: [
        TextField(
          decoration: const InputDecoration(
            hintText: 'Search groups or canvassers',
            prefixIcon: Icon(Icons.search),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _query = v.trim()),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            ChoiceChip(
              label: Text('Active ${widget.groups.length - archivedCount}'),
              selected: !_showArchived,
              onSelected: (_) => setState(() => _showArchived = false),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text('Archived $archivedCount'),
              selected: _showArchived,
              onSelected: (_) => setState(() => _showArchived = true),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              q.isNotEmpty
                  ? 'No groups match "$_query".'
                  : _showArchived
                  ? 'No archived groups.'
                  : 'No active groups.',
              textAlign: TextAlign.center,
            ),
          ),
        for (final g in shown)
          _GroupListCard(
            group: g,
            stats: GroupStats.of(g.houses, widget.results[g.id] ?? const {}),
            onTap: () => _openGroup(context, g),
          ),
        if (!_showArchived) const _LegacyImportBanner(),
      ],
    );
  }
}

class _GroupListCard extends StatelessWidget {
  final HouseGroup group;
  final GroupStats stats;
  final VoidCallback onTap;

  const _GroupListCard({
    required this.group,
    required this.stats,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final muted = textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final done = stats.total > 0 && stats.remaining == 0;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.name,
                          style: textTheme.titleMedium?.copyWith(
                            fontFamily: Brand.display,
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${stats.total} ${stats.total == 1 ? 'door' : 'doors'} · ${group.assigneeSummary}',
                          style: muted,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    done ? 'Done' : '${stats.visited}/${stats.total}',
                    style: textTheme.titleMedium?.copyWith(
                      fontFamily: Brand.display,
                      fontWeight: FontWeight.w700,
                      color: done
                          ? outcomeColor(context, Outcome.surveyed)
                          : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              OutcomeProgressBar(stats: stats, height: 6),
              const SizedBox(height: 8),
              Text(
                stats.visited == 0
                    ? 'Nobody has knocked yet'
                    : '${stats.surveyed} surveyed'
                          '${stats.toRevisit > 0 ? ' · ${stats.toRevisit} to try again' : ''}',
                style: muted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Offers to import routes made with the first version of the app. Shows
/// nothing when there are none left to import.
class _LegacyImportBanner extends StatefulWidget {
  const _LegacyImportBanner();

  @override
  State<_LegacyImportBanner> createState() => _LegacyImportBannerState();
}

class _LegacyImportBannerState extends State<_LegacyImportBanner> {
  late Future<int> _count = Db.legacyRoutesToImport().catchError((_) => 0);
  bool _busy = false;

  Future<void> _import() async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final n = await Db.importLegacyRoutes();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Imported $n ${n == 1 ? 'route' : 'routes'} as house groups',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _count = Db.legacyRoutesToImport().catchError((_) => 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int>(
      future: _count,
      builder: (context, snap) {
        final n = snap.data ?? 0;
        if (n == 0) return const SizedBox.shrink();
        return Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: ListTile(
            leading: const Icon(Icons.move_down),
            title: Text(
              '$n ${n == 1 ? 'route' : 'routes'} from the old version',
            ),
            subtitle: const Text(
              'Import them as house groups, results included.',
            ),
            trailing: _busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(onPressed: _import, child: const Text('Import')),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Map tab: every active group at once.
// ---------------------------------------------------------------------------

class _MapTab extends StatelessWidget {
  final List<HouseGroup> groups;
  final AllResults results;

  const _MapTab({required this.groups, required this.results});

  @override
  Widget build(BuildContext context) {
    final active = groups.where((g) => !g.isArchived).toList();
    final all = [for (final g in active) ...g.points];
    return Stack(
      children: [
        FlutterMap(
          options: fitMapOptions(all, padding: const EdgeInsets.all(48)),
          children: [
            buildTileLayer(),
            PolygonLayer(
              polygons: [
                for (var i = 0; i < active.length; i++)
                  if (groupOutline(active[i]).length >= 3)
                    groupPolygon(active[i], groupColor(i)),
              ],
            ),
            houseMarkers(
              context,
              [for (final g in active) ...g.houses],
              {for (final g in active) ...?results[g.id]},
              size: 14,
            ),
            MarkerLayer(
              markers: [
                for (var i = 0; i < active.length; i++)
                  if (active[i].houses.isNotEmpty)
                    // Above the group's northern edge, so the label never
                    // covers the doors themselves.
                    Marker(
                      point: _northOf(active[i]),
                      alignment: Alignment.topCenter,
                      width: 160,
                      height: 52,
                      child: GestureDetector(
                        onTap: () => _openGroup(context, active[i]),
                        child: _GroupLabel(
                          group: active[i],
                          color: groupColor(i),
                          stats: GroupStats.of(
                            active[i].houses,
                            results[active[i].id] ?? const {},
                          ),
                        ),
                      ),
                    ),
              ],
            ),
          ],
        ),
        const MapCredit(),
        const OutcomeLegend(),
        if (active.isEmpty)
          const Center(
            child: Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Active groups will show here.'),
              ),
            ),
          ),
      ],
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final HouseGroup group;
  final Color color;
  final GroupStats stats;

  const _GroupLabel({
    required this.group,
    required this.color,
    required this.stats,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Material(
        elevation: 2,
        borderRadius: BorderRadius.circular(10),
        color: Colors.white,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color, width: 2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                group.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                  color: Brand.navy,
                ),
              ),
              Text(
                '${stats.visited}/${stats.total} · ${(stats.progress * 100).round()}%',
                style: const TextStyle(fontSize: 11, color: Brand.slate),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Team tab
// ---------------------------------------------------------------------------

class _TeamTab extends StatefulWidget {
  final List<HouseGroup> groups;
  final AllResults results;

  const _TeamTab({required this.groups, required this.results});

  @override
  State<_TeamTab> createState() => _TeamTabState();
}

class _TeamTabState extends State<_TeamTab> {
  late final Stream<List<AppUser>> _canvassers = Db.canvassers();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<AppUser>>(
      stream: _canvassers,
      builder: (context, snap) {
        if (snap.hasError) {
          return MessageView(
            icon: Icons.error_outline,
            title: 'Could not load your team',
            message: '${snap.error}',
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final people = snap.data!;
        if (people.isEmpty) {
          return const MessageView(
            icon: Icons.group_add_outlined,
            title: 'No canvassers yet',
            message:
                'Ask your volunteers to install the app, create an '
                'account and choose "Canvasser". They will appear here.',
          );
        }

        // Tally every result by who recorded it.
        final knocked = <String, int>{};
        final surveyed = <String, int>{};
        final today = <String, int>{};
        final now = DateTime.now();
        for (final byHouse in widget.results.values) {
          for (final r in byHouse.values) {
            knocked[r.canvasserId] = (knocked[r.canvasserId] ?? 0) + 1;
            if (r.outcome == Outcome.surveyed) {
              surveyed[r.canvasserId] = (surveyed[r.canvasserId] ?? 0) + 1;
            }
            final t = r.updatedAt;
            if (t != null &&
                t.year == now.year &&
                t.month == now.month &&
                t.day == now.day) {
              today[r.canvasserId] = (today[r.canvasserId] ?? 0) + 1;
            }
          }
        }
        final sorted = List.of(
          people,
        )..sort((a, b) => (knocked[b.uid] ?? 0).compareTo(knocked[a.uid] ?? 0));

        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            for (final u in sorted)
              Card(
                child: ExpansionTile(
                  shape: const RoundedRectangleBorder(),
                  leading: CircleAvatar(child: Text(u.initials)),
                  title: Text(u.label),
                  subtitle: Text(
                    '${_plural(knocked[u.uid] ?? 0, 'door')} · '
                    '${_plural(surveyed[u.uid] ?? 0, 'survey')} · '
                    '${today[u.uid] ?? 0} today',
                  ),
                  children: [
                    if (u.displayName != null)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.email_outlined),
                        title: SelectableText(u.email),
                      ),
                    ..._groupsFor(u),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  List<Widget> _groupsFor(AppUser u) {
    final mine = widget.groups
        .where((g) => !g.isArchived && g.assigneeIds.contains(u.uid))
        .toList();
    if (mine.isEmpty) {
      return const [
        ListTile(
          dense: true,
          leading: Icon(Icons.info_outline),
          title: Text('Not assigned to any active group'),
        ),
      ];
    }
    return [
      for (final g in mine)
        ListTile(
          dense: true,
          leading: const Icon(Icons.holiday_village_outlined),
          title: Text(g.name),
          subtitle: Builder(
            builder: (context) {
              final s = GroupStats.of(
                g.houses,
                widget.results[g.id] ?? const {},
              );
              return Text('${s.visited}/${s.total} knocked');
            },
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _openGroup(context, g),
        ),
    ];
  }
}

// ---------------------------------------------------------------------------
// Results tab
// ---------------------------------------------------------------------------

class _ResultsTab extends StatelessWidget {
  final List<HouseGroup> groups;
  final AllResults results;

  const _ResultsTab({required this.groups, required this.results});

  @override
  Widget build(BuildContext context) {
    final active = groups.where((g) => !g.isArchived).toList();
    final stats = GroupStats.of(
      [for (final g in active) ...g.houses],
      {for (final g in active) ...?results[g.id]},
    );
    final textTheme = Theme.of(context).textTheme;
    final plansTotal = stats.plansToVote.values.fold(0, (a, b) => a + b);

    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: [
            // One headline number instead of a grid of equal boxes: how
            // far along the whole campaign is.
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${stats.visited}',
                    style: textTheme.displaySmall,
                  ),
                  TextSpan(
                    text: ' of ${stats.total} doors knocked',
                    style: textTheme.titleMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            OutcomeProgressBar(stats: stats, height: 8),
            const SizedBox(height: 16),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: StatTile(
                      value: '${stats.surveyed}',
                      label:
                          'surveys · ${(stats.contactRate * 100).round()}% of '
                          'knocked doors',
                      color: outcomeColor(context, Outcome.surveyed),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: StatTile(
                      value: '${stats.toRevisit}',
                      label: 'doors to try again',
                      color: outcomeColor(context, Outcome.notHome),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            Text('At the door', style: textTheme.titleLarge),
            const SizedBox(height: 8),
            OutcomeProgressBar(stats: stats, height: 14),
            const SizedBox(height: 8),
            OutcomeChips(stats: stats),
            const SizedBox(height: 20),
            Text('Will they vote?', style: textTheme.titleLarge),
            const SizedBox(height: 8),
            if (plansTotal == 0)
              const Text('No surveys yet.')
            else
              for (final answer in const ['Yes', 'Undecided', 'No'])
                _BarRow(
                  label: answer,
                  count: stats.plansToVote[answer] ?? 0,
                  total: plansTotal,
                  color: switch (answer) {
                    'Yes' => outcomeColor(context, Outcome.surveyed),
                    'No' => outcomeColor(context, Outcome.declined),
                    _ => outcomeColor(context, Outcome.comeBack),
                  },
                ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(child: Text('By group', style: textTheme.titleLarge)),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: groups.isEmpty
                      ? null
                      : () =>
                            copyCsv(context, buildResultsCsv(groups, results)),
                  icon: const Icon(Icons.content_copy_outlined, size: 18),
                  label: const Text('Copy CSV'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final g in active)
              Builder(
                builder: (context) {
                  final s = GroupStats.of(g.houses, results[g.id] ?? const {});
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(g.name),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: OutcomeProgressBar(stats: s, height: 8),
                    ),
                    trailing: Text('${s.visited}/${s.total}'),
                    onTap: () => _openGroup(context, g),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class _BarRow extends StatelessWidget {
  final String label;
  final int count;
  final int total;
  final Color color;

  const _BarRow({
    required this.label,
    required this.count,
    required this.total,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final pct = total == 0 ? 0.0 : count / total;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(width: 84, child: Text(label)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 12,
                color: color,
                backgroundColor: Theme.of(context)
                    .colorScheme
                    .surfaceContainerHighest,
              ),
            ),
          ),
          SizedBox(
            width: 72,
            child: Text(
              '$count · ${(pct * 100).round()}%',
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}
