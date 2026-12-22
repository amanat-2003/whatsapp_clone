import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:whatsapp_clone/colors.dart';
import 'package:whatsapp_clone/features/scheduled/models/scheduled_chat_message.dart';

/// Opens the "Schedule message" sheet. Returns null if the user closes it.
Future<ScheduleChoice?> showScheduleSheet(
  BuildContext context, {
  required String text,
  ScheduledChatMessage? existing,
}) {
  return showModalBottomSheet<ScheduleChoice>(
    context: context,
    isScrollControlled: true,
    backgroundColor: appBarColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _ScheduleSheet(text: text, existing: existing),
  );
}

class _ScheduleSheet extends StatefulWidget {
  const _ScheduleSheet({required this.text, this.existing});
  final String text;
  final ScheduledChatMessage? existing;

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  late DateTime _day;
  late TimeOfDay _time;
  ScheduleRepeat _repeat = ScheduleRepeat.none;
  final Set<int> _weekdays = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    var start = e?.sendAt ?? DateTime.now().add(const Duration(hours: 1));
    if (start.isBefore(DateTime.now())) start = DateTime.now().add(const Duration(minutes: 5));
    _day = DateTime(start.year, start.month, start.day);
    _time = TimeOfDay(hour: start.hour, minute: start.minute);
    if (e != null) {
      _repeat = e.repeat;
      _weekdays.addAll(e.weekdays);
    }
  }

  DateTime get _first => firstSendTime(_day, _time.hour, _time.minute, _repeat, _weekdays.toList());

  String get _summary {
    final when = DateFormat('EEE d MMM, h:mm a').format(_first);
    final repeat = repeatLabel(_repeat, _weekdays.toList());
    return repeat.isEmpty ? 'Sends $when' : 'Sends $when · $repeat';
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDatePicker(
      context: context,
      initialDate: _day.isBefore(today) ? today : _day,
      firstDate: today,
      lastDate: today.add(const Duration(days: 730)),
    );
    if (picked != null) setState(() => _day = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  void _setRepeat(ScheduleRepeat r) {
    setState(() {
      _repeat = r;
      if (r == ScheduleRepeat.weekly && _weekdays.isEmpty) _weekdays.add(_day.weekday);
    });
  }

  void _confirm() {
    if (_repeat == ScheduleRepeat.weekly && _weekdays.isEmpty) {
      setState(() => _error = 'Choose at least one day');
      return;
    }
    if (_first.isBefore(DateTime.now().add(const Duration(minutes: 1)))) {
      setState(() => _error = 'Pick a time at least one minute from now');
      return;
    }
    Navigator.pop(
      context,
      ScheduleChoice(sendAt: _first, repeat: _repeat, weekdays: _weekdays.toList()..sort()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: greyColor,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                widget.existing == null ? 'Schedule message' : 'Change schedule',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              // The message as it will appear.
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 320),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: messageColor,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    widget.text,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _PickTile(
                      icon: Icons.calendar_today,
                      label: 'Day',
                      value: DateFormat('EEE, d MMM').format(_day),
                      onTap: _pickDay,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PickTile(
                      icon: Icons.access_time,
                      label: 'Time',
                      value: _time.format(context),
                      onTap: _pickTime,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ScheduleRepeat>(
                value: _repeat,
                dropdownColor: appBarColor,
                decoration: InputDecoration(
                  labelText: 'Repeat',
                  filled: true,
                  fillColor: mobileChatBoxColor,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
                items: const [
                  DropdownMenuItem(value: ScheduleRepeat.none, child: Text('Does not repeat')),
                  DropdownMenuItem(value: ScheduleRepeat.daily, child: Text('Every day')),
                  DropdownMenuItem(value: ScheduleRepeat.weekly, child: Text('Every week on…')),
                  DropdownMenuItem(value: ScheduleRepeat.monthly, child: Text('Every month')),
                ],
                onChanged: (r) => _setRepeat(r ?? ScheduleRepeat.none),
              ),
              if (_repeat == ScheduleRepeat.weekly) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var d = 1; d <= 7; d++)
                      FilterChip(
                        label: Text(kWeekdayShort[d - 1]),
                        selected: _weekdays.contains(d),
                        showCheckmark: false,
                        selectedColor: tabColor,
                        onSelected: (on) => setState(() {
                          if (on) {
                            _weekdays.add(d);
                          } else {
                            _weekdays.remove(d);
                          }
                        }),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  const Icon(Icons.schedule_send, color: tabColor, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_summary, style: const TextStyle(color: tabColor))),
                ],
              ),
              const SizedBox(height: 8),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, color: greyColor, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Sent from this phone. Keep the app open at that time. If it is '
                      'closed, the message goes out as soon as you open the app again.',
                      style: TextStyle(color: greyColor, fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ],
              const SizedBox(height: 16),
              SizedBox(
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _confirm,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: tabColor,
                    foregroundColor: blackColor,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
                  ),
                  icon: const Icon(Icons.schedule_send),
                  label: Text(
                    widget.existing == null ? 'Schedule' : 'Save',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: mobileChatBoxColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(icon, color: greyColor, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(color: greyColor, fontSize: 12)),
                  Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
