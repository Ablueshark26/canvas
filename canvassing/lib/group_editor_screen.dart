import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'firestore_service.dart';
import 'geo.dart';
import 'map_widgets.dart';
import 'mapbox_service.dart';
import 'models.dart';
import 'overpass_service.dart';
import 'widgets.dart';

enum _Mode { draw, tap }

/// Create or edit a house group.
///
/// Two ways to pick houses, mixable:
///  * Draw area: drop points around the streets you want, in any order.
///    The outline wraps around all of them (a convex hull), and "Find
///    houses" pulls every address inside it from OpenStreetMap.
///  * Tap houses: tap the map (or search) to add one house at a time.
/// Tapping a house pin selects it so it can be edited or removed.
class GroupEditorScreen extends StatefulWidget {
  final HouseGroup? group; // null = new group

  /// Where a new, empty group's map opens (e.g. near the latest group).
  final LatLng? startAt;

  const GroupEditorScreen({super.key, this.group, this.startAt});

  @override
  State<GroupEditorScreen> createState() => _GroupEditorScreenState();
}

class _GroupEditorScreenState extends State<GroupEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(text: widget.group?.name);
  late final _instructionsController = TextEditingController(
    text: widget.group?.instructions,
  );
  final _searchController = TextEditingController();
  final _mapController = MapController();

  late final List<House> _houses = List.of(widget.group?.houses ?? const []);

  /// Points the organizer dropped. The outline is drawn around them.
  late final List<LatLng> _points = List.of(widget.group?.area ?? const []);

  /// The shape around [_points]: every point ends up inside or on it, so
  /// tapping order never matters and the edges never cross.
  List<LatLng> get _outline => convexHull(_points);
  bool get _hasOutline => _outline.length >= 3;
  late List<String> _assigneeIds = List.of(
    widget.group?.assigneeIds ?? const [],
  );
  late Map<String, String> _assigneeNames = Map.of(
    widget.group?.assigneeNames ?? const {},
  );
  List<AppUser>? _pickedAssignees; // set once the organizer changes them

  late _Mode _mode = _houses.isEmpty ? _Mode.draw : _Mode.tap;
  String? _selectedId;
  bool _finding = false;
  bool _includeUnaddressed = false;
  bool _saving = false;
  bool _dirty = false;

  Timer? _debounce;
  int _searchId = 0;
  bool _searching = false;
  List<AddressSuggestion> _suggestions = const [];

  bool get _isNew => widget.group == null;

  @override
  void dispose() {
    _debounce?.cancel();
    _nameController.dispose();
    _instructionsController.dispose();
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _markDirty() {
    if (!_dirty) setState(() => _dirty = true);
  }

  void _changed(VoidCallback fn) => setState(() {
    fn();
    _dirty = true;
  });

  // ---- Map taps -----------------------------------------------------------

  void _onMapTap(TapPosition _, LatLng point) {
    FocusScope.of(context).unfocus();
    if (_mode == _Mode.draw) {
      _changed(() => _points.add(point));
      return;
    }
    if (_selectedId != null) {
      setState(() => _selectedId = null);
      return;
    }
    _addHouse(House(id: newHouseId(), point: point));
  }

  bool _addHouse(House h) {
    if (_houses.length >= kMaxHousesPerGroup) {
      _snack('A group can hold at most $kMaxHousesPerGroup houses.');
      return false;
    }
    final key = addressKey(h);
    if (_houses.any((e) => addressKey(e) == key)) {
      _snack('That house is already in the group.');
      return false;
    }
    _changed(() => _houses.add(h));
    return true;
  }

  // ---- Area drawing -------------------------------------------------------

  Future<void> _findHouses() async {
    if (!_hasOutline) {
      _snack('Drop at least 3 points around the area first.');
      return;
    }
    setState(() => _finding = true);
    try {
      final found = await OverpassService.housesInArea(
        _outline,
        includeUnaddressedBuildings: _includeUnaddressed,
      );
      if (!mounted) return;
      final existing = {for (final h in _houses) addressKey(h)};
      final fresh = [
        for (final h in found)
          if (!existing.contains(addressKey(h))) h,
      ];
      final room = kMaxHousesPerGroup - _houses.length;
      final added = fresh.take(room).toList();
      _changed(() {
        _houses.addAll(added);
        _mode = _Mode.tap;
      });
      if (found.isEmpty) {
        _snack(
          _includeUnaddressed
              ? 'No houses found in this area. Try tapping houses on the map.'
              : 'No addresses found here. Turn on "Include buildings without '
                    'addresses" or tap houses on the map.',
        );
      } else {
        _snack(
          'Added ${added.length} '
          '${added.length == 1 ? 'house' : 'houses'}'
          '${found.length > added.length ? ' (${found.length - added.length} already in the group or over the limit)' : ''}.',
        );
        fitCamera(_mapController, [
          ..._points,
          ..._houses.map((h) => h.point),
        ], padding: const EdgeInsets.fromLTRB(40, 40, 40, 320));
      }
    } on OverpassException catch (e) {
      if (mounted) _snack(e.message);
    } finally {
      if (mounted) setState(() => _finding = false);
    }
  }

  void _removeHousesOutsideArea() {
    if (!_hasOutline) return;
    final outline = _outline;
    final before = _houses.length;
    _changed(
      () => _houses.removeWhere((h) => !pointInPolygon(h.point, outline)),
    );
    _snack('Removed ${before - _houses.length} houses outside the area.');
  }

  // ---- Search -------------------------------------------------------------

  void _onSearchChanged(String text) {
    _debounce?.cancel();
    final id = ++_searchId;
    if (text.trim().length < 3) {
      setState(() {
        _suggestions = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final near = _houses.isNotEmpty
          ? _houses.last.point
          : _mapController.camera.center;
      final results = await MapboxService.searchAddresses(text, near: near);
      if (!mounted || id != _searchId) return;
      setState(() {
        _suggestions = results;
        _searching = false;
      });
    });
  }

  void _addSuggestion(AddressSuggestion s) {
    FocusScope.of(context).unfocus();
    _searchId++;
    _debounce?.cancel();
    setState(() {
      _suggestions = const [];
      _searching = false;
      _searchController.clear();
    });
    // Mapbox's terms don't allow storing its geocoding results, so we save
    // the point only and look the address up for display.
    if (_addHouse(House(id: newHouseId(), point: s.point))) {
      _mapController.move(s.point, 18);
    }
  }

  // ---- Per-house edits ----------------------------------------------------

  Future<void> _editHouse(House house) async {
    final addressCtl = TextEditingController(text: house.address ?? '');
    final unitCtl = TextEditingController(text: house.unit ?? '');
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit house'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: addressCtl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Address',
                hintText: 'e.g. 123 Main St',
                helperText: 'Leave blank to look it up from the map',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: unitCtl,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Apartment / unit (optional)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
            onPressed: () => Navigator.pop(dialogContext, (
              addressCtl.text.trim(),
              unitCtl.text.trim(),
            )),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    addressCtl.dispose();
    unitCtl.dispose();
    if (result == null) return;
    final i = _houses.indexWhere((h) => h.id == house.id);
    if (i < 0) return;
    _changed(
      () => _houses[i] = House(
        id: house.id,
        point: house.point,
        address: result.$1.isEmpty ? null : result.$1,
        unit: result.$2.isEmpty ? null : result.$2,
      ),
    );
  }

  /// Turns one building into several doors ("Unit 1", "Unit 2", ...).
  Future<void> _splitUnits(House house) async {
    final countCtl = TextEditingController(text: '4');
    final prefixCtl = TextEditingController(text: 'Apt');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Split into apartments'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Creates one door per unit at this address, so each can be '
              'surveyed separately.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: countCtl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Number of units'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: prefixCtl,
              decoration: const InputDecoration(
                labelText: 'Label',
                helperText: 'Units will be named "Apt 1", "Apt 2", …',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(80, 40)),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Split'),
          ),
        ],
      ),
    );
    final count = int.tryParse(countCtl.text.trim()) ?? 0;
    final prefix = prefixCtl.text.trim();
    countCtl.dispose();
    prefixCtl.dispose();
    if (ok != true) return;
    if (count < 2 || count > 200) {
      _snack('Enter between 2 and 200 units.');
      return;
    }
    if (_houses.length - 1 + count > kMaxHousesPerGroup) {
      _snack('That would go over $kMaxHousesPerGroup houses.');
      return;
    }
    final i = _houses.indexWhere((h) => h.id == house.id);
    if (i < 0) return;
    _changed(() {
      _houses.removeAt(i);
      _houses.insertAll(i, [
        for (var n = 1; n <= count; n++)
          House(
            id: '${house.id}#$n',
            point: house.point,
            address: house.address,
            unit: prefix.isEmpty ? '$n' : '$prefix $n',
          ),
      ]);
      _selectedId = null;
    });
  }

  void _removeHouse(House house) {
    _changed(() {
      _houses.removeWhere((h) => h.id == house.id);
      if (_selectedId == house.id) _selectedId = null;
    });
  }

  // ---- Save ---------------------------------------------------------------

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      _snack('Please give the group a name.');
      return;
    }
    if (_houses.isEmpty) {
      _snack('Add at least one house.');
      return;
    }
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    // Keep existing assignees as-is unless the organizer changed them.
    final assignees =
        _pickedAssignees ??
        [
          for (final id in _assigneeIds)
            AppUser(
              uid: id,
              email: _assigneeNames[id] ?? '',
              displayName: _assigneeNames[id],
              role: UserRole.canvasser,
            ),
        ];
    final houses = walkOrder(_houses);
    try {
      if (_isNew) {
        await Db.createGroup(
          name: _nameController.text,
          instructions: _instructionsController.text,
          houses: houses,
          area: _hasOutline ? _outline : const [],
          assignees: assignees,
        );
      } else {
        await Db.updateGroup(
          widget.group!.id,
          name: _nameController.text,
          instructions: _instructionsController.text,
          houses: houses,
          area: _hasOutline ? _outline : const [],
          assignees: assignees,
        );
      }
      _dirty = false;
      navigator.pop(true);
      messenger.showSnackBar(
        SnackBar(content: Text(_isNew ? 'Group created' : 'Group saved')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  // ---- UI -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final initialPoints = [..._points, ..._houses.map((h) => h.point)];
    final outline = _outline;
    final corners = outline.toSet();
    final selected = _selectedId == null
        ? null
        : _houses.where((h) => h.id == _selectedId).firstOrNull;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirm(
          context,
          title: 'Discard changes?',
          message: 'Your changes to this group have not been saved.',
          action: 'Discard',
          destructive: true,
        );
        if (leave && context.mounted) {
          _dirty = false;
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isNew ? 'New group' : 'Edit group'),
          actions: [
            TextButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check),
              label: const Text('Save'),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: initialPoints.isEmpty && widget.startAt != null
                  ? MapOptions(
                      initialCenter: widget.startAt!,
                      initialZoom: 16.5,
                      onTap: _onMapTap,
                    )
                  : fitMapOptions(
                      initialPoints,
                      onTap: _onMapTap,
                      padding: const EdgeInsets.fromLTRB(40, 80, 40, 320),
                    ),
              children: [
                buildTileLayer(),
                if (outline.length >= 2)
                  PolygonLayer(
                    polygons: [
                      Polygon(
                        points: outline,
                        color: scheme.primary.withAlpha(
                          outline.length >= 3 ? 40 : 0,
                        ),
                        borderColor: scheme.primary,
                        borderStrokeWidth: 2.5,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    for (final h in _houses)
                      Marker(
                        point: h.point,
                        width: 30,
                        height: 30,
                        child: Builder(
                          builder: (context) => Center(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() {
                                _selectedId = _selectedId == h.id ? null : h.id;
                              }),
                              child: HousePin(
                                color: scheme.primary,
                                size: h.id == _selectedId
                                    ? 24
                                    : pinSizeForZoom(
                                        MapCamera.of(context).zoom,
                                        full: 24,
                                      ),
                                selected: h.id == _selectedId,
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Tap a point to take it back out.
                    if (_mode == _Mode.draw)
                      for (var i = 0; i < _points.length; i++)
                        Marker(
                          point: _points[i],
                          width: 32,
                          height: 32,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _changed(() => _points.removeAt(i)),
                            child: Center(
                              child: Container(
                                width: corners.contains(_points[i]) ? 18 : 12,
                                height: corners.contains(_points[i]) ? 18 : 12,
                                decoration: BoxDecoration(
                                  color: corners.contains(_points[i])
                                      ? Colors.white
                                      : scheme.primary.withAlpha(120),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: scheme.primary,
                                    width: 3,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                  ],
                ),
              ],
            ),
            const MapCredit(),
            _ModeBar(
              mode: _mode,
              onChanged: (m) => setState(() {
                _mode = m;
                _selectedId = null;
              }),
            ),
            if (selected != null)
              _SelectedHouseCard(
                house: selected,
                onEdit: () => _editHouse(selected),
                onSplit: () => _splitUnits(selected),
                onRemove: () => _removeHouse(selected),
                onClose: () => setState(() => _selectedId = null),
              ),
            _buildSheet(context),
          ],
        ),
      ),
    );
  }

  Widget _buildSheet(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final ordered = walkOrder(_houses);

    return DraggableScrollableSheet(
      initialChildSize: 0.38,
      minChildSize: 0.14,
      maxChildSize: 0.92,
      builder: (context, controller) => Material(
        elevation: 8,
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Form(
          key: _formKey,
          child: CustomScrollView(
            controller: controller,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.list(
                  children: [
                    const SheetHandle(),
                    Text(
                      _houses.isEmpty
                          ? 'No houses yet'
                          : '${_houses.length} ${_houses.length == 1 ? 'house' : 'houses'} in this group',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (_mode == _Mode.draw)
                      ..._drawControls(context)
                    else
                      ..._tapControls(context),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (_) => _markDirty(),
                      decoration: const InputDecoration(
                        labelText: 'Group name',
                        hintText: 'e.g. Maple Ave north',
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Please name this group'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    AssigneeField(
                      selectedIds: _assigneeIds,
                      knownNames: _assigneeNames,
                      onChanged: (users) => _changed(() {
                        _pickedAssignees = users;
                        _assigneeIds = [for (final u in users) u.uid];
                        _assigneeNames = {
                          for (final u in users) u.uid: u.label,
                        };
                      }),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _instructionsController,
                      maxLines: 3,
                      minLines: 1,
                      onChanged: (_) => _markDirty(),
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Notes for canvassers (optional)',
                        hintText: 'e.g. Skip the gated buildings; park on Elm',
                      ),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(_isNew ? 'Create group' : 'Save changes'),
                    ),
                    const SizedBox(height: 16),
                    if (_houses.isNotEmpty)
                      Row(
                        children: [
                          Expanded(
                            child: Text('Houses', style: textTheme.titleSmall),
                          ),
                          TextButton(
                            onPressed: () async {
                              final ok = await confirm(
                                context,
                                title: 'Remove all houses?',
                                message: 'This empties the group. You can add houses again before saving.',
                                action: 'Remove all',
                                destructive: true,
                              );
                              if (ok) _changed(_houses.clear);
                            },
                            child: const Text('Remove all'),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
              SliverList.builder(
                itemCount: ordered.length,
                itemBuilder: (context, i) {
                  final h = ordered[i];
                  return ListTile(
                    dense: true,
                    selected: h.id == _selectedId,
                    leading: HousePin(color: scheme.primary, size: 26),
                    title: HouseAddressText(house: h),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'House options',
                      onSelected: (v) {
                        if (v == 'edit') _editHouse(h);
                        if (v == 'split') _splitUnits(h);
                        if (v == 'remove') _removeHouse(h);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit address / unit'),
                        ),
                        PopupMenuItem(
                          value: 'split',
                          child: Text('Split into apartments'),
                        ),
                        PopupMenuItem(value: 'remove', child: Text('Remove')),
                      ],
                    ),
                    onTap: () {
                      setState(() => _selectedId = h.id);
                      _mapController.move(h.point, 18);
                    },
                  );
                },
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _drawControls(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      Text(
        _points.isEmpty
            ? 'Drop points around the blocks you want, in any order. '
                  "We'll draw the shape around them."
            : !_hasOutline
            ? 'Drop ${3 - _points.length} more '
                  '${3 - _points.length == 1 ? 'point' : 'points'} to make a shape.'
            : 'Looks good. Add more points to stretch the shape, tap a '
                  'point to remove it, or find the houses inside.',
        style: TextStyle(color: scheme.onSurfaceVariant),
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          IconButton.outlined(
            tooltip: 'Undo last point',
            onPressed: _points.isEmpty
                ? null
                : () => _changed(_points.removeLast),
            icon: const Icon(Icons.undo),
          ),
          const SizedBox(width: 8),
          IconButton.outlined(
            tooltip: 'Clear all points',
            onPressed: _points.isEmpty ? null : () => _changed(_points.clear),
            icon: const Icon(Icons.layers_clear_outlined),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: !_hasOutline || _finding ? null : _findHouses,
              icon: _finding
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.travel_explore),
              label: Text(_finding ? 'Finding…' : 'Find houses'),
            ),
          ),
        ],
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        value: _includeUnaddressed,
        onChanged: (v) => setState(() => _includeUnaddressed = v),
        title: const Text('Include buildings without addresses'),
        subtitle: const Text(
          'Helps where map data has few addresses; may include garages.',
        ),
      ),
      if (_hasOutline && _houses.isNotEmpty)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _removeHousesOutsideArea,
            icon: const Icon(Icons.content_cut),
            label: const Text('Remove houses outside the outline'),
          ),
        ),
    ];
  }

  List<Widget> _tapControls(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return [
      Text(
        'Tap the map to add a house. Tap a house pin to edit or remove it.',
        style: TextStyle(color: scheme.onSurfaceVariant),
      ),
      if (useMapbox) ...[
        const SizedBox(height: 12),
        TextField(
          controller: _searchController,
          textInputAction: TextInputAction.search,
          onChanged: _onSearchChanged,
          decoration: InputDecoration(
            labelText: 'Search an address to add it',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searching
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : _searchController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _searchController.clear();
                      _onSearchChanged('');
                    },
                  ),
          ),
        ),
        for (final s in _suggestions)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.add_home_outlined),
            title: Text(s.label, maxLines: 2, overflow: TextOverflow.ellipsis),
            onTap: () => _addSuggestion(s),
          ),
      ],
    ];
  }
}

/// Floating toggle between drawing an area and tapping single houses.
class _ModeBar extends StatelessWidget {
  final _Mode mode;
  final ValueChanged<_Mode> onChanged;

  const _ModeBar({required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 28),
        child: Material(
          elevation: 3,
          borderRadius: BorderRadius.circular(24),
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: SegmentedButton<_Mode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: _Mode.draw,
                  icon: Icon(Icons.draw_outlined),
                  label: Text('Draw area'),
                ),
                ButtonSegment(
                  value: _Mode.tap,
                  icon: Icon(Icons.add_home_outlined),
                  label: Text('Tap houses'),
                ),
              ],
              selected: {mode},
              onSelectionChanged: (s) => onChanged(s.first),
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectedHouseCard extends StatelessWidget {
  final House house;
  final VoidCallback onEdit;
  final VoidCallback onSplit;
  final VoidCallback onRemove;
  final VoidCallback onClose;

  const _SelectedHouseCard({
    required this.house,
    required this.onEdit,
    required this.onSplit,
    required this.onRemove,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 88, 12, 0),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Card(
            elevation: 4,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
              child: Row(
                children: [
                  const Icon(Icons.home_outlined),
                  const SizedBox(width: 12),
                  Expanded(child: HouseAddressText(house: house, maxLines: 2)),
                  IconButton(
                    tooltip: 'Edit address / unit',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Split into apartments',
                    onPressed: onSplit,
                    icon: const Icon(Icons.apartment),
                  ),
                  IconButton(
                    tooltip: 'Remove house',
                    onPressed: onRemove,
                    icon: const Icon(Icons.delete_outline),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: onClose,
                    icon: const Icon(Icons.close),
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
