import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:whatsapp_clone/colors.dart';
import 'package:whatsapp_clone/common/utils/utils.dart';
import 'package:whatsapp_clone/features/scheduled/models/scheduled_chat_message.dart';
import 'package:whatsapp_clone/features/scheduled/repository/scheduled_repository.dart';
import 'package:whatsapp_clone/features/scheduled/widgets/schedule_sheet.dart';

/// Clock icon for a chat's app bar. Shows how many messages are waiting.
class ScheduledMessagesButton extends ConsumerWidget {
  const ScheduledMessagesButton({super.key, required this.chatType, required this.targetId});

  final String chatType; // 'user' or 'group'
  final String targetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(scheduledRepositoryProvider);
    return StreamBuilder<List<ScheduledChatMessage>>(
      stream: repo.watchForChat(chatType: chatType, targetId: targetId),
      builder: (context, snapshot) {
        final waiting = (snapshot.data ?? const []).where((m) => m.isWaiting).length;
        return IconButton(
          tooltip: 'Scheduled messages',
          onPressed: () => showScheduledList(context, chatType: chatType, targetId: targetId),
          icon: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(Icons.schedule_send),
              if (waiting > 0)
                Positioned(
                  right: -6,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: tabColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$waiting',
                      style: const TextStyle(fontSize: 11, color: blackColor, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Lists this chat's scheduled messages with Change time, Cancel and Delete.
Future<void> showScheduledList(
  BuildContext context, {
  required String chatType,
  required String targetId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: appBarColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ScheduledList(chatType: chatType, targetId: targetId),
  );
}

class _ScheduledList extends ConsumerWidget {
  const _ScheduledList({required this.chatType, required this.targetId});
  final String chatType;
  final String targetId;

  static String _status(ScheduledChatMessage m) {
    switch (m.status) {
      case 'processing':
        return 'Sending…';
      case 'sent':
        return 'Sent';
      case 'failed':
        return 'Failed';
      case 'cancelled':
        return 'Cancelled';
      default:
        return 'Waiting';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(scheduledRepositoryProvider);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.65,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 8),
              child: Text(
                'Scheduled messages',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            Expanded(
              child: StreamBuilder<List<ScheduledChatMessage>>(
                stream: repo.watchForChat(chatType: chatType, targetId: targetId),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(child: Text('Could not load: ${snapshot.error}'));
                  }
                  if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
                  final list = snapshot.data!;
                  if (list.isEmpty) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: Text(
                          'No scheduled messages.\nType a message, then press and hold the send '
                          'button to schedule it.\n\nMessages are sent from this phone, so keep '
                          'the app open at the scheduled time.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: greyColor, height: 1.4),
                        ),
                      ),
                    );
                  }
                  return ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(color: dividerColor, height: 1),
                    itemBuilder: (context, i) {
                      final m = list[i];
                      final repeat = repeatLabel(m.repeat, m.weekdays);
                      final details = [
                        DateFormat('EEE d MMM, h:mm a').format(m.sendAt),
                        if (repeat.isNotEmpty) repeat,
                        _status(m),
                      ].join(' · ');
                      return ListTile(
                        leading: Icon(
                          m.status == 'failed' ? Icons.error_outline : Icons.schedule,
                          color: m.status == 'failed'
                              ? Colors.redAccent
                              : m.isWaiting
                                  ? tabColor
                                  : greyColor,
                        ),
                        title: Text(m.text, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(
                          m.lastError == null ? details : '$details\n${m.lastError}',
                          style: const TextStyle(color: greyColor),
                        ),
                        isThreeLine: m.lastError != null,
                        trailing: m.status == 'processing'
                            ? null
                            : PopupMenuButton<String>(
                                color: appBarColor,
                                onSelected: (action) async {
                                  try {
                                    if (action == 'edit') {
                                      final choice = await showScheduleSheet(context, text: m.text, existing: m);
                                      if (choice != null) await repo.reschedule(m, choice);
                                    } else if (action == 'cancel') {
                                      await repo.cancel(m.id);
                                    } else {
                                      await repo.delete(m.id);
                                    }
                                  } catch (e) {
                                    if (context.mounted) showSnackBar(context, e.toString());
                                  }
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text(m.isWaiting ? 'Change time' : 'Schedule again'),
                                  ),
                                  if (m.status == 'pending')
                                    const PopupMenuItem(value: 'cancel', child: Text('Cancel')),
                                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                                ],
                              ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
