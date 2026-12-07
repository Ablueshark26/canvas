import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:latlong2/latlong.dart';

enum UserRole { organizer, canvasser }

/// What happened when a canvasser knocked on a door.
enum Outcome {
  surveyed,
  notHome,
  comeBack,
  declined,
  moved,
  inaccessible;

  String get label => switch (this) {
    Outcome.surveyed => 'Survey completed',
    Outcome.notHome => 'Not home',
    Outcome.comeBack => 'Come back later',
    Outcome.declined => 'Declined',
    Outcome.moved => 'Moved / vacant',
    Outcome.inaccessible => 'Inaccessible',
  };

  /// Short form for chips and the map legend.
  String get shortLabel => switch (this) {
    Outcome.surveyed => 'Surveyed',
    Outcome.notHome => 'Not home',
    Outcome.comeBack => 'Come back',
    Outcome.declined => 'Declined',
    Outcome.moved => 'Vacant',
    Outcome.inaccessible => 'No access',
  };

  /// Doors worth trying again on another pass.
  bool get needsRevisit => this == Outcome.notHome || this == Outcome.comeBack;

  static Outcome parse(Object? raw) {
    // 'completed' is what the first version of the app stored.
    if (raw == 'completed') return Outcome.surveyed;
    return Outcome.values.firstWhere(
      (o) => o.name == raw,
      orElse: () => Outcome.surveyed,
    );
  }
}

String outcomeLabel(Outcome? outcome) => outcome?.label ?? 'Not visited yet';

// ---------------------------------------------------------------------------
// users/{uid}
// ---------------------------------------------------------------------------

class AppUser {
  final String uid;
  final String email;
  final String? displayName;
  final UserRole role;

  const AppUser({
    required this.uid,
    required this.email,
    required this.role,
    this.displayName,
  });

  factory AppUser.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final name = (d['displayName'] as String?)?.trim();
    return AppUser(
      uid: doc.id,
      email: (d['email'] as String?) ?? '',
      displayName: (name == null || name.isEmpty) ? null : name,
      role: d['role'] == 'organizer' ? UserRole.organizer : UserRole.canvasser,
    );
  }

  /// Name if they set one, otherwise their email.
  String get label => displayName ?? email;

  String get roleLabel =>
      role == UserRole.organizer ? 'Organizer' : 'Canvasser';

  String get initials {
    final source = displayName ?? email;
    final parts = source
        .split(RegExp(r'[\s@._-]+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1 || displayName == null) {
      return parts.first[0].toUpperCase();
    }
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }
}

// ---------------------------------------------------------------------------
// A single house (door) inside a group.
// ---------------------------------------------------------------------------

class House {
  /// Stable id, so results survive when houses are added or removed.
  /// "osm-node-123" for houses found in OpenStreetMap, random otherwise.
  /// Must never contain "/": results are saved under "{groupId}_{houseId}".
  final String id;
  final LatLng point;

  /// House number and street, e.g. "123 Main St". Null when the house was
  /// added by tapping the map; the app then looks the address up for display.
  final String? address;

  /// Apartment or unit, e.g. "Apt 2B".
  final String? unit;

  const House({required this.id, required this.point, this.address, this.unit});

  factory House.fromMap(Map<String, dynamic> m) {
    return House(
      id: m['id'] as String,
      point: LatLng((m['lat'] as num).toDouble(), (m['lng'] as num).toDouble()),
      address: m['address'] as String?,
      unit: m['unit'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'lat': point.latitude,
    'lng': point.longitude,
    if (address != null) 'address': address,
    if (unit != null) 'unit': unit,
  };

  House copyWith({String? address, String? unit}) => House(
    id: id,
    point: point,
    address: address ?? this.address,
    unit: unit ?? this.unit,
  );

  /// "123 Main St, Apt 2B" when known.
  String? get fullAddress {
    if (address == null) return null;
    return unit == null ? address : '$address, $unit';
  }
}

// ---------------------------------------------------------------------------
// groups/{groupId}: a bundle of houses assigned to canvassers.
// Houses are kept inside the group document; no fixed visiting order.
// ---------------------------------------------------------------------------

enum GroupStatus { active, archived }

class HouseGroup {
  final String id;
  final String name;
  final String instructions;
  final List<House> houses;
  final List<String> assigneeIds;

  /// uid -> email/name, so lists can show who is assigned without extra reads.
  final Map<String, String> assigneeNames;

  /// The outline the organizer drew, if they drew one.
  final List<LatLng> area;
  final GroupStatus status;
  final DateTime? createdAt;

  const HouseGroup({
    required this.id,
    required this.name,
    required this.houses,
    this.instructions = '',
    this.assigneeIds = const [],
    this.assigneeNames = const {},
    this.area = const [],
    this.status = GroupStatus.active,
    this.createdAt,
  });

  factory HouseGroup.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    final rawHouses = (d['houses'] as List<dynamic>?) ?? const [];
    final rawArea = (d['area'] as List<dynamic>?) ?? const [];
    final names = (d['assigneeNames'] as Map<String, dynamic>?) ?? const {};
    return HouseGroup(
      id: doc.id,
      name: (d['name'] as String?) ?? 'Untitled group',
      instructions: (d['instructions'] as String?) ?? '',
      houses: [
        for (final h in rawHouses) House.fromMap(h as Map<String, dynamic>),
      ],
      assigneeIds: List<String>.from(d['assigneeIds'] as List? ?? const []),
      assigneeNames: names.map((k, v) => MapEntry(k, '$v')),
      area: [
        for (final p in rawArea)
          LatLng((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble()),
      ],
      status: d['status'] == 'archived'
          ? GroupStatus.archived
          : GroupStatus.active,
      createdAt: (d['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  bool get isArchived => status == GroupStatus.archived;

  /// Who recorded [r]: their name when they're on this group, else email.
  String canvasserLabel(HouseResult r) =>
      assigneeNames[r.canvasserId] ?? r.canvasserEmail;

  List<LatLng> get points => [for (final h in houses) h.point];

  String get assigneeSummary {
    if (assigneeIds.isEmpty) return 'Unassigned';
    final names = [
      for (final id in assigneeIds) assigneeNames[id] ?? 'Unknown',
    ];
    if (names.length <= 2) return names.join(', ');
    return '${names.first} + ${names.length - 1} more';
  }

  House? houseById(String id) {
    for (final h in houses) {
      if (h.id == id) return h;
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// responses/{groupId}_{houseId}: the latest result for one house.
// ---------------------------------------------------------------------------

class HouseResult {
  final String groupId;
  final String houseId;
  final Outcome outcome;
  final String? name;
  final int? age;
  final String? plansToVote;
  final String? notes;
  final String canvasserId;
  final String canvasserEmail;
  final int visits;
  final DateTime? updatedAt;

  const HouseResult({
    required this.groupId,
    required this.houseId,
    required this.outcome,
    required this.canvasserId,
    required this.canvasserEmail,
    this.name,
    this.age,
    this.plansToVote,
    this.notes,
    this.visits = 1,
    this.updatedAt,
  });

  factory HouseResult.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? {};
    return HouseResult(
      groupId: (d['groupId'] as String?) ?? '',
      houseId: (d['houseId'] as String?) ?? '',
      outcome: Outcome.parse(d['outcome']),
      name: d['name'] as String?,
      age: (d['age'] as num?)?.toInt(),
      plansToVote: d['plansToVote'] as String?,
      notes: d['notes'] as String?,
      canvasserId: (d['canvasserId'] as String?) ?? '',
      canvasserEmail: (d['canvasserEmail'] as String?) ?? '',
      visits: (d['visits'] as num?)?.toInt() ?? 1,
      updatedAt: (d['updatedAt'] as Timestamp?)?.toDate(),
    );
  }
}

/// What the canvasser types into the survey form.
class SurveyAnswers {
  final String name;
  final int? age;
  final String plansToVote; // Yes / No / Undecided
  final String notes;

  const SurveyAnswers({
    required this.name,
    required this.age,
    required this.plansToVote,
    required this.notes,
  });
}

/// Counts for a group (or many groups) given their results.
class GroupStats {
  final int total;
  final Map<Outcome, int> byOutcome;
  final Map<String, int> plansToVote;

  const GroupStats({
    required this.total,
    required this.byOutcome,
    required this.plansToVote,
  });

  factory GroupStats.of(
    Iterable<House> houses,
    Map<String, HouseResult> results,
  ) {
    var total = 0;
    final byOutcome = <Outcome, int>{};
    final plans = <String, int>{};
    for (final h in houses) {
      total++;
      final r = results[h.id];
      if (r == null) continue;
      byOutcome[r.outcome] = (byOutcome[r.outcome] ?? 0) + 1;
      if (r.outcome == Outcome.surveyed && r.plansToVote != null) {
        plans[r.plansToVote!] = (plans[r.plansToVote!] ?? 0) + 1;
      }
    }
    return GroupStats(total: total, byOutcome: byOutcome, plansToVote: plans);
  }

  int get visited => byOutcome.values.fold(0, (a, b) => a + b);
  int get remaining => total - visited;
  int get surveyed => byOutcome[Outcome.surveyed] ?? 0;
  int get toRevisit =>
      (byOutcome[Outcome.notHome] ?? 0) + (byOutcome[Outcome.comeBack] ?? 0);
  double get progress => total == 0 ? 0 : visited / total;

  /// Share of knocked doors that ended in a conversation.
  double get contactRate => visited == 0 ? 0 : surveyed / visited;
}
