import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import 'package:whatsapp_clone/features/scheduled/models/scheduled_chat_message.dart';

final scheduledRepositoryProvider = Provider(
  (ref) => ScheduledRepository(
    firestore: FirebaseFirestore.instance,
    auth: FirebaseAuth.instance,
  ),
);

/// Saves scheduled messages. The Cloud Function in /functions sends them on time.
class ScheduledRepository {
  ScheduledRepository({required this.firestore, required this.auth});

  final FirebaseFirestore firestore;
  final FirebaseAuth auth;

  CollectionReference<Map<String, dynamic>> get _col => firestore.collection('scheduledMessages');

  /// Scheduled messages the signed-in user has for one chat, soonest first.
  Stream<List<ScheduledChatMessage>> watchForChat({
    required String chatType,
    required String targetId,
  }) {
    return _col
        .where('senderId', isEqualTo: auth.currentUser!.uid)
        .where('targetId', isEqualTo: targetId)
        .snapshots()
        .map((snap) {
      final list = snap.docs
          .map(ScheduledChatMessage.fromDoc)
          .where((m) => m.chatType == chatType)
          .toList()
        ..sort((a, b) => a.sendAt.compareTo(b.sendAt));
      return list;
    });
  }

  Future<void> schedule({
    required String chatType,
    required String targetId,
    required String text,
    required ScheduleChoice choice,
  }) async {
    final when = Timestamp.fromDate(choice.sendAt);
    await _col.add({
      'senderId': auth.currentUser!.uid,
      'chatType': chatType,
      'targetId': targetId,
      'text': text,
      'sendAt': when,
      'occurrenceAt': when,
      'anchorAt': when,
      'recurrence': choice.repeat.name,
      'weekdays': choice.repeat == ScheduleRepeat.weekly ? choice.weekdays : <int>[],
      'timezone': await deviceTimeZone(),
      'status': 'pending',
      'attempts': 0,
      'sentCount': 0,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// New time / repeat for an existing scheduled message (also revives a cancelled one).
  Future<void> reschedule(ScheduledChatMessage m, ScheduleChoice choice) async {
    final when = Timestamp.fromDate(choice.sendAt);
    await _col.doc(m.id).update({
      'sendAt': when,
      'occurrenceAt': when,
      'anchorAt': when,
      'recurrence': choice.repeat.name,
      'weekdays': choice.repeat == ScheduleRepeat.weekly ? choice.weekdays : <int>[],
      'timezone': await deviceTimeZone(),
      'status': 'pending',
      'attempts': 0,
      'lastError': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> cancel(String id) async {
    await _col.doc(id).update({'status': 'cancelled', 'updatedAt': FieldValue.serverTimestamp()});
  }

  Future<void> delete(String id) async {
    await _col.doc(id).delete();
  }
}

/// The phone's time zone, e.g. "Asia/Karachi", so repeats keep the same local time.
/// Falls back to a fixed offset such as "UTC+05:00".
Future<String> deviceTimeZone() async {
  try {
    // flutter_timezone 2.x returns a String; 4.x+ returns an object with `identifier`.
    final dynamic tz = await FlutterTimezone.getLocalTimezone();
    final name = tz is String ? tz : tz.identifier as String;
    if (name.isNotEmpty) return name;
  } catch (_) {}
  final offset = DateTime.now().timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final h = offset.inHours.abs().toString().padLeft(2, '0');
  final m = (offset.inMinutes.abs() % 60).toString().padLeft(2, '0');
  return 'UTC$sign$h:$m';
}
