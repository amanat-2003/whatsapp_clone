// Pure logic used by the in-app sender (no Firebase imports, so it is easy to test).
//
// It builds exactly the Firestore writes the app itself makes when a user taps Send
// (see lib/features/chat/repository/chat_repository.dart and
//  lib/features/groups/repository/group_repository.dart), so scheduled messages
// look and behave exactly like normal ones.

import 'scheduled_chat_message.dart';

/// One document write: [data] is stored at [path]; [merge] keeps the other fields.
class PlannedWrite {
  const PlannedWrite(this.path, this.data, {this.merge = false});
  final String path;
  final Map<String, dynamic> data;
  final bool merge;
}

/// Same fields as UserModel.toMap() in lib/models/user_model.dart. Missing or
/// wrong-typed fields are replaced so UserModel.fromMap never crashes.
Map<String, dynamic> toUserMap(String uid, Map<String, dynamic>? d) => {
      'uid': d?['uid'] is String ? d!['uid'] : uid,
      'name': d?['name'] is String ? d!['name'] : '',
      'phoneNumber': d?['phoneNumber'] is String ? d!['phoneNumber'] : '',
      'profilePic': d?['profilePic'] is String ? d!['profilePic'] : '',
      'isOnline': d?['isOnline'] is bool ? d!['isOnline'] : false,
      'groupsId': d?['groupsId'] is List
          ? (d!['groupsId'] as List).map((e) => e.toString()).toList()
          : <String>[],
    };

/// The "no reply" value the app uses (MessageReplyModel with empty fields).
const Map<String, dynamic> kNoReply = {
  'userName': '',
  'userId': '',
  'isMe': true,
  'type': 'text',
  'text': '',
};

/// One-to-one text message: both message copies + both chat-list entries.
List<PlannedWrite> directMessageWrites(
  String text,
  Map<String, dynamic> sender,
  Map<String, dynamic> receiver,
  int timeMs,
  String messageId,
) {
  final s = sender['uid'], r = receiver['uid'];
  final message = {
    'text': text,
    'time': timeMs,
    'messageId': messageId,
    'isSeen': false,
    'senderUserModel': sender,
    'receiverUserModel': receiver,
    'messageType': 'text',
    'messageReplyModel': kNoReply,
  };
  return [
    PlannedWrite('users/$s/chats/$r', {
      'text': text,
      'time': timeMs,
      'profilePic': receiver['profilePic'],
      'name': receiver['name'],
      'contactId': r,
    }),
    PlannedWrite('users/$r/chats/$s', {
      'text': text,
      'time': timeMs,
      'profilePic': sender['profilePic'],
      'name': sender['name'],
      'contactId': s,
    }),
    PlannedWrite('users/$s/chats/$r/messages/$messageId', message),
    PlannedWrite('users/$r/chats/$s/messages/$messageId', message),
  ];
}

/// Group text message: the message + the group's "last message" fields.
List<PlannedWrite> groupMessageWrites(
  String text,
  Map<String, dynamic> sender,
  String groupId,
  int timeMs,
  String messageId,
) =>
    [
      PlannedWrite(
        'groups/$groupId',
        {
          'lastMessageUserId': sender['uid'],
          'lastMessageUserName': sender['name'],
          'lastMessageText': text,
          'lastMessageTime': timeMs,
        },
        merge: true,
      ),
      PlannedWrite('groups/$groupId/chats/$messageId', {
        'text': text,
        'time': timeMs,
        'messageId': messageId,
        'senderUserId': sender['uid'],
        'senderUserName': sender['name'],
        'groupId': groupId,
        'messageType': 'text',
        'messageReplyModel': kNoReply,
      }),
    ];

int _daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// The next time a repeating message should go out: the first occurrence after
/// both [after] (the occurrence just sent) and [now], at the anchor's clock time in
/// the phone's local time. Occurrences missed while the app was closed are skipped,
/// so a daily message is not sent five times in a row after a five-day break.
/// Returns null for one-time messages.
DateTime? nextOccurrence(
  DateTime anchor,
  ScheduleRepeat repeat,
  DateTime after,
  DateTime now, [
  List<int> weekdays = const [],
]) {
  if (repeat == ScheduleRepeat.none) return null;
  final a = anchor.toLocal();
  final floor = after.isAfter(now) ? after : now;

  DateTime at(int y, int m, int d) => DateTime(y, m, d, a.hour, a.minute);

  final days = weekdays.where((d) => d >= 1 && d <= 7).toSet();
  if (repeat == ScheduleRepeat.weekly && days.isNotEmpty) {
    final f = floor.toLocal();
    for (var i = 0; i <= 8; i++) {
      final c = at(f.year, f.month, f.day + i);
      if (days.contains(c.weekday) && c.isAfter(floor)) return c;
    }
    return null;
  }

  DateTime step(int n) {
    switch (repeat) {
      case ScheduleRepeat.daily:
        return at(a.year, a.month, a.day + n);
      case ScheduleRepeat.weekly:
        return at(a.year, a.month, a.day + 7 * n);
      default: // monthly: keep the day, or the month's last day (31st -> 30th/28th)
        final m = DateTime(a.year, a.month + n, 1);
        final d = a.day.clamp(1, _daysInMonth(m.year, m.month));
        return at(m.year, m.month, d);
    }
  }

  final approxDays = repeat == ScheduleRepeat.daily
      ? 1
      : repeat == ScheduleRepeat.weekly
          ? 7
          : 28;
  var n = floor.difference(a).inDays ~/ approxDays;
  if (n < 1) n = 1;
  while (n > 1 && step(n - 1).isAfter(floor)) {
    n--;
  }
  while (!step(n).isAfter(floor)) {
    n++;
  }
  return step(n);
}
