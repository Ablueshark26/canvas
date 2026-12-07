import 'models.dart';
import 'geo.dart';

/// Builds a CSV with one row per house: every house in [groups], with its
/// latest result if there is one. Houses never visited are included so the
/// file doubles as a walk list.
String buildResultsCsv(
  List<HouseGroup> groups,
  Map<String, Map<String, HouseResult>> resultsByGroup,
) {
  final rows = <List<Object?>>[
    [
      'group',
      'address',
      'unit',
      'latitude',
      'longitude',
      'outcome',
      'name',
      'age',
      'plans_to_vote',
      'notes',
      'canvasser',
      'visits',
      'updated_at',
    ],
  ];
  for (final g in groups) {
    final results = resultsByGroup[g.id] ?? const {};
    for (final h in walkOrder(g.houses)) {
      final r = results[h.id];
      rows.add([
        g.name,
        h.address,
        h.unit,
        h.point.latitude.toStringAsFixed(6),
        h.point.longitude.toStringAsFixed(6),
        r == null ? 'Not visited' : r.outcome.label,
        r?.name,
        r?.age,
        r?.plansToVote,
        r?.notes,
        r == null ? null : g.canvasserLabel(r),
        r?.visits,
        r?.updatedAt?.toIso8601String(),
      ]);
    }
  }
  return rows.map((r) => r.map(csvCell).join(',')).join('\r\n');
}

/// Quotes a value when it contains a comma, quote or line break. Also
/// defuses values that spreadsheet apps would run as formulas.
String csvCell(Object? value) {
  if (value == null) return '';
  var s = value.toString();
  if (s.isNotEmpty && '=+-@\t\r'.contains(s[0]) && value is String) {
    s = "'$s";
  }
  if (s.contains(RegExp('[",\r\n]'))) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}
