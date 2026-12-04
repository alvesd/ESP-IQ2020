import 'package:flutter/material.dart';

enum SpaEventCategory { fault, clean, system }

enum SpaEventSeverity { fault, warning, info, resolved, neutral }

enum EventFilter { all, faults, clean, system }

class SpaEvent {
  final DateTime? timestamp;
  final int epochSeconds;
  final String rawKind;
  final int code;
  final int extra;
  final String title;
  final String detail;
  final SpaEventCategory category;
  final SpaEventSeverity severity;
  final bool isFaultLike;

  const SpaEvent({
    required this.timestamp,
    required this.epochSeconds,
    required this.rawKind,
    required this.code,
    required this.extra,
    required this.title,
    required this.detail,
    required this.category,
    required this.severity,
    required this.isFaultLike,
  });

  bool matchesFilter(EventFilter filter) => switch (filter) {
        EventFilter.all => true,
        EventFilter.faults => isFaultLike,
        EventFilter.clean => category == SpaEventCategory.clean,
        EventFilter.system => category == SpaEventCategory.system,
      };
}

String _formatSchedMinute(int minuteOfDay) {
  final clamped = minuteOfDay.clamp(0, 1439);
  final h24 = clamped ~/ 60;
  final m = clamped % 60;
  final period = h24 >= 12 ? 'PM' : 'AM';
  final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
  return '$h12:${m.toString().padLeft(2, '0')} $period';
}

String _logoFaultDescription(int code) => switch (code) {
      3 => 'Ready light flashing',
      4 => 'Power light flashing',
      5 => 'Power & Ready flashing',
      6 => 'Power & Ready alternating',
      7 => 'Power & Ready salt error',
      8 => 'Salt system reminder',
      _ => 'Status code $code',
    };

String _resetReasonDescription(int code) => switch (code) {
      1 => 'Power-on reset',
      3 => 'Software / OTA reboot',
      4 => 'Panic / Crash reset',
      5 => 'Interrupt watchdog reset',
      6 => 'Task watchdog reset',
      7 => 'Watchdog reset',
      9 => 'Brownout reset',
      _ => 'Reset code $code',
    };

SpaEvent? _decodeEventToken(String token) {
  final t = token.trim();
  if (t.length < 2) return null;

  var kindIdx = -1;
  for (var i = 0; i < t.length; i++) {
    final cu = t.codeUnitAt(i);
    if (cu >= 65 && cu <= 90) {
      kindIdx = i;
      break;
    }
  }
  if (kindIdx <= 0) return null;

  final tsStr = t.substring(0, kindIdx);
  final epochSec = int.tryParse(tsStr, radix: 36);
  if (epochSec == null || epochSec < 0) return null;

  final kind = t[kindIdx];
  final rest = t.substring(kindIdx + 1);
  final dotIdx = rest.indexOf('.');
  final codeStr = dotIdx >= 0 ? rest.substring(0, dotIdx) : rest;
  final extraStr = dotIdx >= 0 ? rest.substring(dotIdx + 1) : '';
  if (codeStr.isNotEmpty && int.tryParse(codeStr) == null) return null;
  if (extraStr.isNotEmpty && int.tryParse(extraStr) == null) return null;

  final code = codeStr.isEmpty ? 0 : int.parse(codeStr);
  final extra = extraStr.isEmpty ? 0 : int.parse(extraStr);
  final ts = epochSec > 0 ? DateTime.fromMillisecondsSinceEpoch(epochSec * 1000, isUtc: true).toLocal() : null;

  late final String title;
  late final String detail;
  late final SpaEventCategory category;
  late final SpaEventSeverity severity;
  var isFaultLike = false;

  switch (kind) {
    case 'A':
      title = 'Auto-Clean started';
      detail = 'Scheduled ${_formatSchedMinute(extra)}';
      category = SpaEventCategory.clean;
      severity = SpaEventSeverity.info;
    case 'S':
      title = 'Auto-Clean skipped';
      final reason = switch (code) {
        1 => 'Jets 1 active',
        2 => 'Clean Cycle already running',
        _ => 'Busy ($code)',
      };
      detail = '$reason at ${_formatSchedMinute(extra)}';
      category = SpaEventCategory.clean;
      severity = SpaEventSeverity.warning;
    case 'C':
      title = 'Clean Cycle started';
      detail = 'Manual or external trigger';
      category = SpaEventCategory.clean;
      severity = SpaEventSeverity.info;
    case 'E':
      title = 'Clean Cycle ended';
      detail = 'Completed cycle';
      category = SpaEventCategory.clean;
      severity = SpaEventSeverity.neutral;
    case 'F':
      title = 'Salt fault · Code $code';
      detail = 'Reported by salt system';
      category = SpaEventCategory.fault;
      severity = SpaEventSeverity.fault;
      isFaultLike = true;
    case 'K':
      title = 'Salt fault cleared';
      detail = code > 0 ? 'Previous Code $code resolved' : 'Returned to normal';
      category = SpaEventCategory.fault;
      severity = SpaEventSeverity.resolved;
    case 'L':
      if (code == 8) {
        title = 'Salt system reminder';
        detail = '10-day water test or cartridge check';
        category = SpaEventCategory.fault;
        severity = SpaEventSeverity.warning;
        isFaultLike = true;
      } else {
        title = 'Spa status fault';
        detail = _logoFaultDescription(code);
        category = SpaEventCategory.fault;
        severity = SpaEventSeverity.fault;
        isFaultLike = true;
      }
    case 'N':
      title = 'Spa status cleared';
      detail = code > 0 ? '${_logoFaultDescription(code)} resolved' : 'Returned to normal';
      category = SpaEventCategory.fault;
      severity = SpaEventSeverity.resolved;
    case 'D':
      title = 'Spa bus disconnected';
      detail = 'No RS485 response from controller';
      category = SpaEventCategory.fault;
      severity = SpaEventSeverity.fault;
      isFaultLike = true;
    case 'R':
      title = 'Spa bus reconnected';
      detail = 'RS485 communication restored';
      category = SpaEventCategory.fault;
      severity = SpaEventSeverity.resolved;
    case 'B':
      const abnormalCodes = {4, 5, 6, 7, 9};
      final abnormal = abnormalCodes.contains(code);
      title = 'Controller rebooted';
      detail = _resetReasonDescription(code);
      category = SpaEventCategory.system;
      severity = abnormal ? SpaEventSeverity.fault : SpaEventSeverity.warning;
      isFaultLike = abnormal;
    default:
      return null;
  }

  return SpaEvent(
    timestamp: ts,
    epochSeconds: epochSec,
    rawKind: kind,
    code: code,
    extra: extra,
    title: title,
    detail: detail,
    category: category,
    severity: severity,
    isFaultLike: isFaultLike,
  );
}

/// Parses an `ev1:<entry1>,<entry2>,...` string emitted by `iq2020_history` (newest-first).
List<SpaEvent> parseSpaEvents(String? raw) {
  final s = (raw ?? '').trim();
  if (!s.startsWith('ev1:')) return const [];
  final body = s.substring(4).trim();
  if (body.isEmpty) return const [];
  final out = <SpaEvent>[];
  for (final token in body.split(',')) {
    final parsed = _decodeEventToken(token);
    if (parsed != null) out.add(parsed);
  }
  return out;
}

const _monthAbbr = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String formatEventTime(DateTime? ts) {
  if (ts == null) return 'Unsynced time';
  final h12 = ts.hour % 12 == 0 ? 12 : ts.hour % 12;
  final mm = ts.minute.toString().padLeft(2, '0');
  final ampm = ts.hour >= 12 ? 'PM' : 'AM';
  return '${_monthAbbr[ts.month - 1]} ${ts.day}, $h12:$mm $ampm';
}

String formatRelativeEventTime(DateTime? ts, {DateTime? now}) {
  if (ts == null) return 'Pending NTP';
  final ref = now ?? DateTime.now();
  final diff = ref.difference(ts);
  if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays == 1) return 'Yesterday';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return formatEventTime(ts);
}

(IconData, Color, String) _severityVisual(SpaEventSeverity s) => switch (s) {
      SpaEventSeverity.fault => (Icons.error_outline, const Color(0xFFEF4444), 'Fault'),
      SpaEventSeverity.warning => (Icons.warning_amber_rounded, const Color(0xFFF59E0B), 'Notice'),
      SpaEventSeverity.resolved => (Icons.check_circle_outline, const Color(0xFF22C55E), 'Cleared'),
      SpaEventSeverity.info => (Icons.cleaning_services_outlined, const Color(0xFF4FE3EB), 'Clean'),
      SpaEventSeverity.neutral => (Icons.task_alt, const Color(0xFF94A3B8), 'Clean'),
    };

/// Alert banner shown at the top of the Comfort tab only while an active fault is present.
class ActiveFaultBanner extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onInspect;

  const ActiveFaultBanner({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onInspect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const danger = Color(0xFFEF4444);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      color: danger.withValues(alpha: 0.16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: danger.withValues(alpha: 0.55)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onInspect,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: danger.withValues(alpha: 0.22),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.warning_amber_rounded, color: danger, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFFECACA),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(color: const Color(0xFFFCA5A5)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Inspect',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 2),
              const Icon(Icons.chevron_right, size: 18, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact summary of recent fault and Auto-Clean events shown on the Comfort tab below Controls.
class ComfortRecentEventsCard extends StatelessWidget {
  final List<SpaEvent> events;
  final VoidCallback onViewAll;
  final DateTime? now;

  const ComfortRecentEventsCard({
    super.key,
    required this.events,
    required this.onViewAll,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    const aqua = Color(0xFF4FE3EB);

    if (events.isEmpty) {
      return Card(
        margin: EdgeInsets.zero,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onViewAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(Icons.verified_outlined, size: 18, color: Color(0xFF22C55E)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'All clear · No faults or Auto-Clean events',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'History',
                  style: theme.textTheme.labelMedium?.copyWith(color: aqua, fontWeight: FontWeight.w700),
                ),
                const Icon(Icons.chevron_right, size: 16, color: aqua),
              ],
            ),
          ),
        ),
      );
    }

    final preview = events.take(3).toList();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'RECENT EVENTS',
                    style: theme.textTheme.labelSmall?.copyWith(
                      letterSpacing: 1.1,
                      fontWeight: FontWeight.w700,
                      color: muted,
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: onViewAll,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'View all',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: aqua,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Icon(Icons.chevron_right, size: 16, color: aqua),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < preview.length; i++) ...[
              if (i > 0) Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
              _CompactEventRow(event: preview[i], now: now),
            ],
          ],
        ),
      ),
    );
  }
}

class _CompactEventRow extends StatelessWidget {
  final SpaEvent event;
  final DateTime? now;
  const _CompactEventRow({required this.event, this.now});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final (icon, color, _) = _severityVisual(event.severity);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.title,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  event.detail,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatRelativeEventTime(event.timestamp, now: now),
            style: theme.textTheme.labelSmall?.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

/// Full filterable fault & event history shown under Settings -> Events.
class SettingsEventsView extends StatelessWidget {
  final List<SpaEvent> events;
  final bool supported;
  final EventFilter filter;
  final ValueChanged<EventFilter> onFilterChanged;
  final DateTime? now;

  const SettingsEventsView({
    super.key,
    required this.events,
    required this.supported,
    required this.filter,
    required this.onFilterChanged,
    this.now,
  });

  static String _labelFor(EventFilter f) => switch (f) {
        EventFilter.all => 'All',
        EventFilter.faults => 'Faults',
        EventFilter.clean => 'Clean',
        EventFilter.system => 'System',
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    const aqua = Color(0xFF4FE3EB);

    if (!supported) {
      return Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Icon(Icons.info_outline, color: muted),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'On-device event logging requires the updated IQ2020 ESP32 firmware.',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final filtered = [for (final e in events) if (e.matchesFilter(filter)) e];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final f in EventFilter.values)
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => onFilterChanged(f),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: f == filter
                              ? aqua.withValues(alpha: 0.22)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: f == filter
                                ? aqua.withValues(alpha: 0.75)
                                : Colors.white.withValues(alpha: 0.12),
                          ),
                        ),
                        child: Text(
                          _labelFor(f),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: f == filter ? aqua : muted,
                            fontWeight: f == filter ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${filtered.length} shown',
              style: theme.textTheme.labelSmall?.copyWith(color: muted),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
              child: Column(
                children: [
                  const Icon(Icons.verified_outlined, size: 28, color: Color(0xFF22C55E)),
                  const SizedBox(height: 8),
                  Text(
                    filter == EventFilter.all
                        ? 'No fault or Auto-Clean events recorded yet.'
                        : 'No ${_labelFor(filter).toLowerCase()} events recorded.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          )
        else
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < filtered.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: Colors.white.withValues(alpha: 0.08)),
                  _DetailedEventRow(event: filtered[i], now: now),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _DetailedEventRow extends StatelessWidget {
  final SpaEvent event;
  final DateTime? now;
  const _DetailedEventRow({required this.event, this.now});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final (icon, color, badgeText) = _severityVisual(event.severity);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        event.title,
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: color.withValues(alpha: 0.45)),
                      ),
                      child: Text(
                        badgeText,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  event.detail,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
                const SizedBox(height: 3),
                Text(
                  '${formatEventTime(event.timestamp)} · ${formatRelativeEventTime(event.timestamp, now: now)}',
                  style: theme.textTheme.labelSmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
