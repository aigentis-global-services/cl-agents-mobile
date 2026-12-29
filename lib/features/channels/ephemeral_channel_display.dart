import 'dart:math' as math;

import '../../shared/l10n/active_l10n.dart';
import '../../shared/l10n/locale_resolution.dart';

import 'package:intl/intl.dart';

import 'channel.dart';

class EphemeralChannelDisplay {
  final String? detailLabel;
  final String tooltipLabel;

  const EphemeralChannelDisplay({
    required this.detailLabel,
    required this.tooltipLabel,
  });
}

bool isEphemeralChannel(Channel channel) =>
    channel.ttlSeconds != null || channel.ttlDeadline != null;

EphemeralChannelDisplay? ephemeralChannelDisplay(
  Channel channel, {
  DateTime? now,
}) {
  if (!isEphemeralChannel(channel)) return null;

  final deadline = channel.ttlDeadline;
  final remainingSeconds = deadline == null
      ? null
      : ((deadline.millisecondsSinceEpoch -
                    (now ?? DateTime.now()).millisecondsSinceEpoch) /
                1000)
            .ceil();

  if (remainingSeconds == null) {
    final ttlSeconds = channel.ttlSeconds;
    return EphemeralChannelDisplay(
      detailLabel: ttlSeconds == null ? null : formatCompactTtl(ttlSeconds),
      tooltipLabel: ttlSeconds == null
          ? activeL10n.channelsEphemeralCleansAutomatically
          : activeL10n.channelsEphemeralCleansAfter(
              formatVerboseTtl(ttlSeconds),
            ),
    );
  }

  final compactRemaining = formatCompactRemaining(remainingSeconds);
  final verboseRemaining = formatVerboseRemaining(remainingSeconds);
  final absoluteDeadlineLabel = formatAbsoluteDeadline(deadline!);

  return EphemeralChannelDisplay(
    detailLabel: compactRemaining,
    tooltipLabel: remainingSeconds <= 0
        ? activeL10n.channelsEphemeralCleanupDue
        : activeL10n.channelsEphemeralCleansAt(
            verboseRemaining,
            absoluteDeadlineLabel,
          ),
  );
}

String formatCompactRemaining(int remainingSeconds) {
  final l10n = activeL10n;
  if (remainingSeconds <= 0) return l10n.channelsCleanupDue;
  if (remainingSeconds <= 60) return l10n.channelsMinutesLeft(1);
  if (remainingSeconds < 60 * 60) {
    return l10n.channelsMinutesLeft(
      math.max(1, (remainingSeconds / 60).ceil()),
    );
  }
  if (remainingSeconds < 60 * 60 * 24) {
    return l10n.channelsHoursLeft(
      math.max(1, (remainingSeconds / (60 * 60)).ceil()),
    );
  }
  return l10n.channelsDaysLeft(
    math.max(1, (remainingSeconds / (60 * 60 * 24)).ceil()),
  );
}

String formatVerboseRemaining(int remainingSeconds) {
  final l10n = activeL10n;
  if (remainingSeconds <= 0) return l10n.channelsRemainingNow;
  if (remainingSeconds <= 60) return l10n.channelsRemainingInMinutes(1);
  if (remainingSeconds < 60 * 60) {
    return l10n.channelsRemainingInMinutes(
      math.max(1, (remainingSeconds / 60).ceil()),
    );
  }
  if (remainingSeconds < 60 * 60 * 24) {
    return l10n.channelsRemainingInHours(
      math.max(1, (remainingSeconds / (60 * 60)).ceil()),
    );
  }
  return l10n.channelsRemainingInDays(
    math.max(1, (remainingSeconds / (60 * 60 * 24)).ceil()),
  );
}

String formatCompactTtl(int ttlSeconds) {
  final l10n = activeL10n;
  if (ttlSeconds < 60) return l10n.channelsTtlSeconds(math.max(1, ttlSeconds));
  if (ttlSeconds < 60 * 60) {
    return l10n.channelsTtlMinutes(math.max(1, (ttlSeconds / 60).ceil()));
  }
  if (ttlSeconds < 60 * 60 * 24) {
    return l10n.channelsTtlHours(math.max(1, (ttlSeconds / (60 * 60)).ceil()));
  }
  return l10n.channelsTtlDays(
    math.max(1, (ttlSeconds / (60 * 60 * 24)).ceil()),
  );
}

String formatVerboseTtl(int ttlSeconds) {
  final l10n = activeL10n;
  if (ttlSeconds < 60) {
    return l10n.channelsDurationSeconds(math.max(1, ttlSeconds));
  }
  if (ttlSeconds < 60 * 60) {
    return l10n.channelsDurationMinutes(math.max(1, (ttlSeconds / 60).ceil()));
  }
  if (ttlSeconds < 60 * 60 * 24) {
    return l10n.channelsDurationHours(
      math.max(1, (ttlSeconds / (60 * 60)).ceil()),
    );
  }
  return l10n.channelsDurationDays(
    math.max(1, (ttlSeconds / (60 * 60 * 24)).ceil()),
  );
}

/// "Dec 5, 2:34 PM" / "5 dic, 2:34 p.m.".
String formatAbsoluteDeadline(DateTime deadline) {
  final name = ActiveLocale.formattingName;
  final pattern = name.startsWith('es') ? 'd MMM, h:mm a' : 'MMM d, h:mm a';
  return DateFormat(pattern, name).format(deadline.toLocal());
}
