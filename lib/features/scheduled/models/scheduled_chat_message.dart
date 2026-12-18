import 'package:cloud_firestore/cloud_firestore.dart';

/// How a scheduled message repeats.
enum ScheduleRepeat { none, daily, weekly, monthly }

const kWeekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Mon, Wed, Fri" for ISO weekday numbers (1 = Monday).
String weekdayNames(Iterable<int> days) =>
    (days.toSet().toList()..sort()).map((d) => kWeekdayShort[(d - 1) % 7]).join(', ');

/// "repeats daily", "repeats Mon, Wed", ... or '' for one-off messages.
String repeatLabel(ScheduleRepeat repeat, List<int> weekdays) {
  switch (repeat) {
    case ScheduleRepeat.none:
      return '';
    case ScheduleRepeat.daily:
      return 'repeats daily';
    case ScheduleRepeat.monthly:
      return 'repeats monthly';
    case ScheduleRepeat.weekly:
      return weekdays.isEmpty ? 'repeats weekly' : 'repeats ${weekdayNames(weekdays)}';
  }
}

/// First send time on or after [day] at [hour]:[minute]. For weekly repeats on
/// chosen weekdays it moves forward to the first selected weekday.
DateTime firstSendTime(
  DateTime day,
  int hour,
  int minute,
  ScheduleRepeat repeat,
  List<int> weekdays,
) {
  var d = DateTime(day.year, day.month, day.day, hour, minute);
  if (repeat == ScheduleRepeat.weekly && weekdays.isNotEmpty) {
    for (var i = 0; i < 7 && !weekdays.contains(d.weekday); i++) {
      d = DateTime(d.year, d.month, d.day + 1, hour, minute);
    }
  }
  return d;
}

/// A message waiting to be sent by the server (collection: scheduledMessages).
class ScheduledChatMessage {
  const ScheduledChatMessage({
    required this.id,
    required this.senderId,
    required this.chatType,
    required this.targetId,
    required this.text,
    required this.sendAt,
    required this.repeat,
    required this.weekdays,
    required this.timezone,
    required this.status,
    this.lastError,
    this.sentCount = 0,
  });

  final String id;
  final String senderId;
  final String chatType; // 'user' or 'group'
  final String targetId; // receiver uid or group id
  final String text;
  final DateTime sendAt;
  final ScheduleRepeat repeat;
  final List<int> weekdays;
  final String timezone;
  final String status; // pending, processing, sent, failed, cancelled
  final String? lastError;
  final int sentCount;

  bool get isWaiting => status == 'pending' || status == 'processing';

  factory ScheduledChatMessage.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data() ?? const <String, dynamic>{};
    final sendAt = d['sendAt'];
    return ScheduledChatMessage(
      id: doc.id,
      senderId: d['senderId'] as String? ?? '',
      chatType: d['chatType'] as String? ?? 'user',
      targetId: d['targetId'] as String? ?? '',
      text: d['text'] as String? ?? '',
      sendAt: sendAt is Timestamp ? sendAt.toDate() : DateTime.now(),
      repeat: ScheduleRepeat.values.firstWhere(
        (r) => r.name == d['recurrence'],
        orElse: () => ScheduleRepeat.none,
      ),
      weekdays: (d['weekdays'] as List? ?? const []).map((e) => (e as num).toInt()).toList(),
      timezone: d['timezone'] as String? ?? 'UTC',
      status: d['status'] as String? ?? 'pending',
      lastError: d['lastError'] as String?,
      sentCount: (d['sentCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// What the user picked in the schedule sheet.
class ScheduleChoice {
  const ScheduleChoice({required this.sendAt, required this.repeat, required this.weekdays});
  final DateTime sendAt;
  final ScheduleRepeat repeat;
  final List<int> weekdays;
}
