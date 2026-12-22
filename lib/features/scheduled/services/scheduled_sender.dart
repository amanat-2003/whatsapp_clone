import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/delivery.dart';
import '../models/scheduled_chat_message.dart';

final scheduledSenderProvider = Provider(
  (ref) => ScheduledSender(
    firestore: FirebaseFirestore.instance,
    auth: FirebaseAuth.instance,
  ),
);

/// Sends your due scheduled messages from this phone, with no server and no
/// paid Firebase plan.
///
/// While the app is open it checks every [interval]; it also checks right away
/// when the app starts or comes back to the foreground, so a message that fell
/// due while the app was closed goes out as soon as you open it again.
///
/// Each message is sent inside ONE Firestore transaction that also marks it as
/// sent, so it can never go out twice, even if the app is open on two phones or
/// the optional server sender (functions/) is also deployed.
class ScheduledSender {
  ScheduledSender({required this.firestore, required this.auth});

  final FirebaseFirestore firestore;
  final FirebaseAuth auth;

  static const interval = Duration(seconds: 20);

  Timer? _timer;
  bool _running = false;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => checkNow());
    checkNow();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Sends everything that is due now. Safe to call at any time.
  Future<void> checkNow() async {
    final uid = auth.currentUser?.uid;
    if (uid == null || _running) return;
    _running = true;
    try {
      // Two equality filters: works without creating a composite index.
      final pending = await firestore
          .collection('scheduledMessages')
          .where('senderId', isEqualTo: uid)
          .where('status', isEqualTo: 'pending')
          .get();
      final now = DateTime.now();
      final due = pending.docs.where((d) {
        final at = d.data()['sendAt'];
        return at is Timestamp && !at.toDate().isAfter(now);
      }).toList()
        ..sort((a, b) =>
            (a.data()['sendAt'] as Timestamp).compareTo(b.data()['sendAt'] as Timestamp));

      for (final doc in due) {
        try {
          await _deliver(doc.reference, uid);
        } catch (e) {
          // Usually no internet: it stays "pending" and is retried on the next check.
          debugPrint('Scheduled message ${doc.id} not sent yet: $e');
        }
      }
    } catch (e) {
      debugPrint('Scheduled messages check failed: $e');
    } finally {
      _running = false;
    }
  }

  Future<void> _deliver(DocumentReference<Map<String, dynamic>> ref, String uid) {
    return firestore.runTransaction((tx) async {
      // Re-read inside the transaction: if another phone (or the server) already
      // sent it, it is no longer "pending" and we stop here.
      final snap = await tx.get(ref);
      final d = snap.data();
      if (d == null || d['status'] != 'pending' || d['senderId'] != uid) return;
      final sendAt = d['sendAt'];
      if (sendAt is! Timestamp || sendAt.toDate().isAfter(DateTime.now())) return;

      final text = d['text'] as String? ?? '';
      final chatType = d['chatType'] as String? ?? 'user';
      final targetId = d['targetId'] as String? ?? '';
      final timeMs = DateTime.now().millisecondsSinceEpoch;
      final messageId = Uuid().v1();

      // All reads first (Firestore transactions need reads before writes).
      final senderSnap = await tx.get(firestore.collection('users').doc(uid));
      List<PlannedWrite>? writes;
      String? failure;

      if (!senderSnap.exists) {
        failure = 'Your account no longer exists.';
      } else if (targetId.isEmpty || text.isEmpty) {
        failure = 'This scheduled message is incomplete.';
      } else if (chatType == 'group') {
        final group = await tx.get(firestore.collection('groups').doc(targetId));
        final members = (group.data()?['groupMembersIds'] as List?) ?? const [];
        if (!group.exists) {
          failure = 'This group no longer exists.';
        } else if (!members.contains(uid)) {
          failure = 'You are no longer a member of this group.';
        } else {
          writes = groupMessageWrites(
              text, toUserMap(uid, senderSnap.data()), targetId, timeMs, messageId);
        }
      } else {
        final receiver = await tx.get(firestore.collection('users').doc(targetId));
        if (!receiver.exists) {
          failure = 'This contact is no longer on the app.';
        } else {
          writes = directMessageWrites(text, toUserMap(uid, senderSnap.data()),
              toUserMap(targetId, receiver.data()), timeMs, messageId);
        }
      }

      if (writes == null) {
        tx.update(ref, {
          'status': 'failed',
          'lastError': failure,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return;
      }

      for (final w in writes) {
        tx.set(firestore.doc(w.path), w.data, SetOptions(merge: w.merge));
      }

      final occurrence = (d['occurrenceAt'] as Timestamp? ?? sendAt).toDate();
      final anchor = (d['anchorAt'] as Timestamp? ?? sendAt).toDate();
      final repeat = ScheduleRepeat.values.firstWhere(
        (r) => r.name == d['recurrence'],
        orElse: () => ScheduleRepeat.none,
      );
      final weekdays =
          (d['weekdays'] as List? ?? const []).map((e) => (e as num).toInt()).toList();
      final next = nextOccurrence(anchor, repeat, occurrence, DateTime.now(), weekdays);

      tx.update(ref, {
        'attempts': 0,
        'lastError': FieldValue.delete(),
        'lastSentAt': FieldValue.serverTimestamp(),
        'sentCount': FieldValue.increment(1),
        'updatedAt': FieldValue.serverTimestamp(),
        if (next == null) 'status': 'sent',
        if (next != null) ...{
          'status': 'pending',
          'sendAt': Timestamp.fromDate(next),
          'occurrenceAt': Timestamp.fromDate(next),
        },
      });
    });
  }
}
