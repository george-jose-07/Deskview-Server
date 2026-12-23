// Firebase Auth + Firestore through FlutterFire. Same project, collections and fields as the
// Python app (devices, calls, users) and the same security rules.
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uuid/uuid.dart';

import '../core/app_core.dart';
import 'system_stats.dart';

class DeviceInfo {
  DeviceInfo({required this.id, required this.name, required this.accessGranted, required this.online,
    required this.viewOnly, required this.viewOnlyLocked});
  final String id, name;
  final bool accessGranted, online, viewOnly, viewOnlyLocked;
}

/// This laptop's record was deleted from the account.
class DeviceRemoved implements Exception {}

class AppUser {
  AppUser({required this.email, required this.uid, this.name = ''});
  final String email, uid;
  String name;
}

class Profile {
  Profile(this.name, this.dob);
  final String name;
  final DateTime? dob;
}

String _two(int v) => v.toString().padLeft(2, '0');
String isoDate(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

class FirebaseService {
  FirebaseService._();
  static final FirebaseAuth auth = FirebaseAuth.instance;
  static final FirebaseFirestore db = FirebaseFirestore.instance;

  // ---------- device identity ----------
  static String? _deviceId;
  static String get deviceId {
    if (_deviceId != null) return _deviceId!;
    final f = File(dataPath('device_id.txt'));
    if (f.existsSync()) {
      _deviceId = f.readAsStringSync().trim();
    } else {
      _deviceId = const Uuid().v4();
      f.writeAsStringSync(_deviceId!);
    }
    return _deviceId!;
  }

  static DocumentReference<Map<String, dynamic>> get deviceRef => db.collection('devices').doc(deviceId);
  static DocumentReference<Map<String, dynamic>> get callRef => db.collection('calls').doc(deviceId);

  // ---------- messages (same wording as the Python app) ----------
  static String signInMessage(FirebaseAuthException e) => switch (e.code) {
    'invalid-credential' || 'wrong-password' || 'user-not-found' || 'invalid-login-credentials' => 'Wrong email or password.',
    'user-disabled' => 'This account is disabled.',
    'invalid-email' => "That email address isn't valid.",
    'too-many-requests' => 'Too many attempts. Try again later.',
    'network-request-failed' => 'No internet connection.',
    _ => 'Sign-in failed (${e.code}).',
  };

  static String signUpMessage(FirebaseAuthException e) => switch (e.code) {
    'email-already-in-use' => 'An account with this email already exists. Go back and sign in instead.',
    'invalid-email' => "That email address isn't valid.",
    'weak-password' => 'Choose a stronger password.',
    'operation-not-allowed' => 'Creating accounts with email is turned off for this app.',
    'too-many-requests' => 'Too many attempts. Try again later.',
    'network-request-failed' => 'No internet connection.',
    _ => 'Sign-up failed (${e.code}).',
  };

  static String resetMessage(FirebaseAuthException e) => switch (e.code) {
    'user-not-found' => 'No account uses that email.',
    'invalid-email' => "That email address isn't valid.",
    'too-many-requests' => 'Too many attempts. Try again later.',
    'network-request-failed' => 'No internet connection.',
    _ => 'Could not send the email (${e.code}).',
  };

  // ---------- account ----------
  static Future<AppUser> signIn(String email, String password) async {
    try {
      final c = await auth.signInWithEmailAndPassword(email: email, password: password);
      return AppUser(email: c.user?.email ?? email, uid: c.user!.uid);
    } on FirebaseAuthException catch (e) {
      throw signInMessage(e);
    }
  }

  /// Creates the account, then saves name + date of birth in users/<uid> (the record the phone app writes too).
  static Future<AppUser> createAccount({required String name, required String email, required String password, required DateTime dob}) async {
    UserCredential c;
    try {
      c = await auth.createUserWithEmailAndPassword(email: email, password: password);
    } on FirebaseAuthException catch (e) {
      throw signUpMessage(e);
    }
    try {
      await c.user!.updateDisplayName(name); // nice-to-have only
    } catch (_) {}
    try {
      await db.collection('users').doc(c.user!.uid).set({
        'name': name, 'email': c.user!.email ?? email, 'dob': isoDate(dob),
        'created_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      dlog('The account was created, but its profile could not be saved: $e'); // the account exists either way
    }
    return AppUser(email: c.user!.email ?? email, uid: c.user!.uid, name: name);
  }

  static Future<void> sendPasswordReset(String email) async {
    try {
      await auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (e) {
      throw resetMessage(e);
    }
  }

  static Future<Profile> loadProfile(String uid) async {
    final d = (await db.collection('users').doc(uid).get()).data() ?? {};
    return Profile((d['name'] ?? '').toString(), DateTime.tryParse((d['dob'] ?? '').toString()));
  }

  static Future<void> saveProfile(String uid, String email, String name, DateTime dob) async {
    await db.collection('users').doc(uid).set({
      'name': name, 'email': email, 'dob': isoDate(dob), 'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    try {
      await auth.currentUser?.updateDisplayName(name);
    } catch (e) {
      dlog("Could not update the account's display name: $e"); // the Firestore record is the one the apps read
    }
  }

  // ---------- this laptop ----------
  /// Adds this laptop to the signed-in account and refreshes its static details.
  /// Returns true if remote access is currently ON.
  /// [allowCreate] is true only after the user typed their password. With a saved login a
  /// missing record means the laptop was deleted, so [DeviceRemoved] is thrown instead.
  static Future<bool> registerDevice(AppUser user, {required bool allowCreate}) async {
    if (!allowCreate) {
      // ask the server, not the cache; offline this throws and the caller tries again
      final mine = await db.collection('devices').where('owner_uid', isEqualTo: user.uid)
          .get(const GetOptions(source: Source.server));
      if (!mine.docs.any((d) => d.id == deviceId)) throw DeviceRemoved();
    }
    DocumentSnapshot<Map<String, dynamic>>? doc;
    var lockedByOther = false;
    try {
      doc = await deviceRef.get();
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied') rethrow;
      lockedByOther = true; // another account's record: take it over below
    }
    final existing = doc?.data() ?? {};
    final owner = existing['owner_uid'];
    final changedOwner = lockedByOther ||
        (owner != null && owner.toString().isNotEmpty && owner != user.uid);
    final stats = SystemStats.instance;
    final profile = <String, dynamic>{
      'name': Platform.localHostname,
      'os': Platform.operatingSystemVersion,
      'ram_total_gb': stats.ramTotalGb(),
      'storage_total_gb': stats.storageTotalGb(),
      'gpu_name': stats.gpuName(),
      'owner_uid': user.uid,
      'owner_email': user.email,
    };
    if (changedOwner) {
      profile['access_granted'] = false; // the new owner must turn access on themselves
      profile['view_only'] = false;
      profile['view_only_locked'] = false;
      profile['display_name'] = '';
      dlog('This laptop moved from ${existing['owner_email'] ?? 'another account'} to ${user.email}');
    } else if (doc == null || !doc.exists) {
      profile['access_granted'] = false;
      profile['created_at'] = FieldValue.serverTimestamp();
      dlog('This laptop was added to your account');
    }
    await deviceRef.set(profile, SetOptions(merge: true));
    return changedOwner ? false : existing['access_granted'] == true;
  }

  static Future<void> setAccess(bool granted) => deviceRef.update({'access_granted': granted});
  static Future<void> setDisplayName(String name) => deviceRef.update({'display_name': cleanName(name)});
  static Future<void> renameDevice(String id, String name) => db.collection('devices').doc(id).update({'display_name': cleanName(name)});
  static Future<void> setViewOptions(bool viewOnly, bool locked) =>
      deviceRef.update({'view_only': viewOnly, 'view_only_locked': locked});

  static Future<void> setOnline(bool flag) async {
    try {
      // update, not set: a deleted device must not come back as an empty record
      await deviceRef.update({'online': flag});
    } catch (e) {
      dlog('Could not update the online flag: $e');
    }
  }

  static List<DeviceInfo> _devicesFrom(QuerySnapshot<Map<String, dynamic>> snap) {
    final list = [
      for (final d in snap.docs)
        DeviceInfo(
          id: d.id,
          name: ((d.data()['display_name'] ?? '').toString().isNotEmpty ? d.data()['display_name'] : (d.data()['name'] ?? 'Unknown')).toString(),
          accessGranted: d.data()['access_granted'] == true,
          online: d.data()['online'] == true,
          viewOnly: d.data()['view_only'] == true,
          viewOnlyLocked: d.data()['view_only_locked'] == true,
        )
    ];
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  }

  /// The account's devices, live (the Python app polled).
  static Stream<List<DeviceInfo>> devicesStream(String uid) =>
      db.collection('devices').where('owner_uid', isEqualTo: uid).snapshots().map(_devicesFrom);

  /// False once the server says this laptop is no longer on the account.
  static Stream<bool> onAccountStream(String uid) => db
      .collection('devices')
      .where('owner_uid', isEqualTo: uid)
      .snapshots(includeMetadataChanges: true)
      .where((s) => !s.metadata.isFromCache) // an offline cache proves nothing
      .map((s) => s.docs.any((d) => d.id == deviceId));

  static Future<void> removeDevice(String id, String ownerUid) async {
    final ref = db.collection('devices').doc(id);
    final doc = await ref.get();
    if (!doc.exists || doc.data()?['owner_uid'] != ownerUid) throw 'That device is not on your account.';
    await deleteCallData(id); // first, while the device record still shows who owns it
    await ref.delete();
  }

  /// Removes the connection data kept for a device.
  static Future<void> deleteCallData(String id) async {
    final call = db.collection('calls').doc(id);
    try {
      for (final d in (await call.collection('callerCandidates').get()).docs) {
        await d.reference.delete();
      }
      await call.delete();
    } catch (e) {
      dlog('Could not delete the connection data: $e');
    }
  }

  /// Cleanup of leftovers, done once each time the server starts.
  static Future<void> clearOldSession() async {
    final cands = await callRef.collection('callerCandidates').get();
    for (final d in cands.docs) {
      await d.reference.delete();
    }
    await callRef.delete();
  }
}