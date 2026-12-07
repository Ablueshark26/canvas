import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import 'models.dart';

/// True while an account's profile is being created (sign-up) or removed
/// (account deletion). The app shows a spinner instead of briefly flashing
/// the role picker.
final ValueNotifier<bool> profileChanging = ValueNotifier<bool>(false);

/// Shown in place of the email on results recorded by a deleted account.
const String kDeletedAccount = 'Deleted account';

/// Largest group we allow. Houses live inside the group document, and
/// Firestore documents max out at 1 MB; 1,000 houses is roughly 150 KB.
const int kMaxHousesPerGroup = 1000;

/// All database reads and writes live here, so screens stay simple.
class Db {
  Db._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static User get _user => FirebaseAuth.instance.currentUser!;
  static String get uid => _user.uid;

  static CollectionReference<Map<String, dynamic>> get _groups =>
      _db.collection('groups');
  static CollectionReference<Map<String, dynamic>> get _responses =>
      _db.collection('responses');

  // ---- Users --------------------------------------------------------------

  static Stream<DocumentSnapshot<Map<String, dynamic>>> profileStream(
    String uid,
  ) => _db
      .collection('users')
      .doc(uid)
      // Also fires when a just-written profile reaches the server, so the
      // app can wait for that (see RoleGate).
      .snapshots(includeMetadataChanges: true);

  static Future<void> createProfile(UserRole role, {String? displayName}) {
    return _db.collection('users').doc(_user.uid).set({
      'email': _user.email,
      'role': role.name, // 'organizer' or 'canvasser'
      if (displayName != null && displayName.trim().isNotEmpty)
        'displayName': displayName.trim(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> updateDisplayName(String name) {
    return _db.collection('users').doc(_user.uid).update({
      'displayName': name.trim(),
    });
  }

  /// Deletes the signed-in account, as the app stores require.
  ///
  /// * Results they recorded stay with the campaign (they describe the
  ///   voters, not the canvasser) but lose the canvasser's email.
  /// * They are taken off every group they were assigned to.
  /// * Their profile and their sign-in are deleted.
  ///
  /// [password] re-confirms who they are; Firebase only lets an account
  /// be deleted shortly after signing in.
  static Future<void> deleteMyAccount(String password) async {
    final user = _user;
    final uid = user.uid;
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: user.email ?? '', password: password),
    );

    profileChanging.value = true;
    try {
      final results = await _responses
          .where('canvasserId', isEqualTo: uid)
          .get();
      final groups = await _groups
          .where('assigneeIds', arrayContains: uid)
          .get();

      // Firestore batches hold up to 500 writes.
      final updates = <(DocumentReference, Map<String, Object?>)>[
        for (final d in results.docs)
          (d.reference, {'canvasserEmail': kDeletedAccount}),
        for (final d in groups.docs)
          (
            d.reference,
            {
              'assigneeIds': FieldValue.arrayRemove([uid]),
              'assigneeNames.$uid': FieldValue.delete(),
            },
          ),
      ];
      for (var i = 0; i < updates.length; i += 400) {
        final batch = _db.batch();
        for (final (ref, data) in updates.skip(i).take(400)) {
          batch.update(ref, data);
        }
        await batch.commit();
      }

      await _db.collection('users').doc(uid).delete();
      await user.delete();
    } finally {
      profileChanging.value = false;
    }
  }

  static Stream<List<AppUser>> canvassers() {
    return _db
        .collection('users')
        .where('role', isEqualTo: 'canvasser')
        .snapshots()
        .map((s) {
          final list = s.docs.map(AppUser.fromDoc).toList();
          list.sort(
            (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
          );
          return list;
        });
  }

  // ---- Groups -------------------------------------------------------------

  static Stream<List<HouseGroup>> allGroups() {
    return _groups
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(HouseGroup.fromDoc).toList());
  }

  /// Active groups the signed-in canvasser is assigned to.
  static Stream<List<HouseGroup>> myGroups() {
    return _groups
        .where('assigneeIds', arrayContains: _user.uid)
        .snapshots()
        .map((s) {
          final list = s.docs
              .map(HouseGroup.fromDoc)
              .where((g) => !g.isArchived)
              .toList();
          list.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
          return list;
        });
  }

  static Stream<HouseGroup?> groupStream(String id) {
    return _groups
        .doc(id)
        .snapshots()
        .map((d) => d.exists ? HouseGroup.fromDoc(d) : null);
  }

  static Map<String, dynamic> _groupFields({
    required String name,
    required String instructions,
    required List<House> houses,
    required List<LatLng> area,
    required List<AppUser> assignees,
  }) {
    return {
      'name': name.trim(),
      'instructions': instructions.trim(),
      'houses': [for (final h in houses) h.toMap()],
      'houseCount': houses.length,
      'area': [
        for (final p in area) {'lat': p.latitude, 'lng': p.longitude},
      ],
      'assigneeIds': [for (final u in assignees) u.uid],
      'assigneeNames': {for (final u in assignees) u.uid: u.label},
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  static Future<String> createGroup({
    required String name,
    required String instructions,
    required List<House> houses,
    required List<LatLng> area,
    required List<AppUser> assignees,
  }) async {
    final ref = await _groups.add({
      ..._groupFields(
        name: name,
        instructions: instructions,
        houses: houses,
        area: area,
        assignees: assignees,
      ),
      'status': 'active',
      'createdBy': _user.uid,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  static Future<void> updateGroup(
    String id, {
    required String name,
    required String instructions,
    required List<House> houses,
    required List<LatLng> area,
    required List<AppUser> assignees,
  }) {
    return _groups
        .doc(id)
        .update(
          _groupFields(
            name: name,
            instructions: instructions,
            houses: houses,
            area: area,
            assignees: assignees,
          ),
        );
  }

  static Future<void> setAssignees(String groupId, List<AppUser> assignees) {
    return _groups.doc(groupId).update({
      'assigneeIds': [for (final u in assignees) u.uid],
      'assigneeNames': {for (final u in assignees) u.uid: u.label},
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> setArchived(String groupId, bool archived) {
    return _groups.doc(groupId).update({
      'status': archived ? 'archived' : 'active',
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Deletes the group and every result recorded for it.
  static Future<void> deleteGroup(String groupId) async {
    final results = await _responses.where('groupId', isEqualTo: groupId).get();
    var batch = _db.batch();
    var ops = 0;
    for (final d in results.docs) {
      batch.delete(d.reference);
      if (++ops == 450) {
        await batch.commit();
        batch = _db.batch();
        ops = 0;
      }
    }
    batch.delete(_groups.doc(groupId));
    await batch.commit();
  }

  // ---- Migration from the first version (routes) --------------------------

  /// How many routes from the old version have not been imported yet.
  static Future<int> legacyRoutesToImport() async {
    final routes = await _db.collection('routes').get();
    if (routes.docs.isEmpty) return 0;
    final done = await _importedRouteIds();
    return routes.docs.where((d) => !done.contains(d.id)).length;
  }

  static Future<Set<String>> _importedRouteIds() async {
    final groups = await _groups.get();
    return {
      for (final g in groups.docs)
        if (g.data()['legacyRouteId'] is String)
          g.data()['legacyRouteId'] as String,
    };
  }

  /// Turns each old route into a house group (its stops become houses) and
  /// copies its results over. Old data is left in place. Returns how many
  /// routes were imported.
  static Future<int> importLegacyRoutes() async {
    final routes = await _db.collection('routes').get();
    final done = await _importedRouteIds();
    var imported = 0;
    for (final route in routes.docs) {
      if (done.contains(route.id)) continue;
      final d = route.data();
      final stops = (d['stops'] as List<dynamic>?) ?? const [];
      final houses = [
        for (var i = 0; i < stops.length; i++)
          House(
            id: 'stop_$i',
            point: LatLng(
              ((stops[i] as Map)['lat'] as num).toDouble(),
              ((stops[i] as Map)['lng'] as num).toDouble(),
            ),
          ),
      ];
      final assignee = d['assignedTo'] as String?;
      final groupRef = _groups.doc();
      final batch = _db.batch();
      batch.set(groupRef, {
        'name': (d['name'] as String?) ?? 'Imported route',
        'instructions': '',
        'houses': [for (final h in houses) h.toMap()],
        'houseCount': houses.length,
        'area': const [],
        'assigneeIds': [?assignee],
        'assigneeNames': {
          ?assignee: (d['assignedToEmail'] as String?) ?? 'Canvasser',
        },
        'status': 'active',
        'legacyRouteId': route.id,
        'createdBy': _user.uid,
        'createdAt': d['createdAt'] ?? FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      final old = await _responses.where('routeId', isEqualTo: route.id).get();
      for (final r in old.docs) {
        final o = r.data();
        final index = (o['stopIndex'] as num?)?.toInt();
        if (index == null || index >= houses.length) continue;
        final houseId = houses[index].id;
        batch.set(_responses.doc('${groupRef.id}_$houseId'), {
          'groupId': groupRef.id,
          'houseId': houseId,
          'lat': houses[index].point.latitude,
          'lng': houses[index].point.longitude,
          'canvasserId': o['canvasserId'],
          'canvasserEmail': o['canvasserEmail'],
          'outcome': Outcome.parse(o['outcome']).name,
          'name': o['name'],
          'age': o['age'],
          'plansToVote': o['plansToVote'],
          'notes': o['notes'],
          'visits': 1,
          'updatedAt': o['createdAt'] ?? FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
      imported++;
    }
    return imported;
  }

  // ---- Results ------------------------------------------------------------

  static Map<String, HouseResult> _byHouse(
    QuerySnapshot<Map<String, dynamic>> s,
  ) {
    return {
      for (final d in s.docs)
        if (d.data()['houseId'] is String)
          d.data()['houseId'] as String: HouseResult.fromDoc(d),
    };
  }

  /// Latest result per house in one group, keyed by house id. Everyone
  /// assigned to the group sees all of its results, so two canvassers
  /// sharing a group don't knock the same door twice.
  static Stream<Map<String, HouseResult>> groupResults(String groupId) {
    return _responses
        .where('groupId', isEqualTo: groupId)
        .snapshots()
        .map(_byHouse);
  }

  /// Every result, grouped by group id then house id. Organizers only.
  static Stream<Map<String, Map<String, HouseResult>>> allResults() {
    return _responses.snapshots().map((s) {
      final out = <String, Map<String, HouseResult>>{};
      for (final d in s.docs) {
        final r = HouseResult.fromDoc(d);
        if (r.houseId.isEmpty) continue;
        (out[r.groupId] ??= {})[r.houseId] = r;
      }
      return out;
    });
  }

  /// Results recorded by the signed-in canvasser, newest first.
  static Stream<List<HouseResult>> myResults() {
    return _responses
        .where('canvasserId', isEqualTo: _user.uid)
        .snapshots()
        .map((s) {
          final list = s.docs.map(HouseResult.fromDoc).toList();
          list.sort(
            (a, b) => (b.updatedAt ?? DateTime(3000)).compareTo(
              a.updatedAt ?? DateTime(3000),
            ),
          );
          return list;
        });
  }

  /// One document per house: saving again replaces the answers and bumps
  /// the visit count.
  static Future<void> saveResult({
    required HouseGroup group,
    required House house,
    required Outcome outcome,
    SurveyAnswers? answers,
  }) {
    return _responses.doc('${group.id}_${house.id}').set({
      'groupId': group.id,
      'houseId': house.id,
      'address': house.fullAddress,
      'lat': house.point.latitude,
      'lng': house.point.longitude,
      'canvasserId': _user.uid,
      'canvasserEmail': _user.email,
      'outcome': outcome.name,
      'name': answers?.name,
      'age': answers?.age,
      'plansToVote': answers?.plansToVote,
      'notes': answers?.notes,
      'visits': FieldValue.increment(1),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static Future<void> clearResult(String groupId, String houseId) {
    return _responses.doc('${groupId}_$houseId').delete();
  }
}
