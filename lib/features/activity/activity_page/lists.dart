part of '../activity_page.dart';

/// Reminders surface for the Reminders filter — due/pending NIP-ER
/// reminders that deep-link to their target message.
class _RemindersList extends ConsumerWidget {
  final ScrollController scrollController;
  final void Function(Reminder reminder) onOpen;
  final Future<void> Function() onRefresh;

  const _RemindersList({
    required this.scrollController,
    required this.onOpen,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final remindersAsync = ref.watch(remindersProvider);
    final reminders = [
      for (final r in remindersAsync.value ?? const <Reminder>[])
        if (r.status == 'pending') r,
    ];

    if (remindersAsync.isLoading && reminders.isEmpty) {
      return Center(
        child: ColmenisLoadingIndicator(
          size: 44,
          semanticLabel: l10n.activityRemindersLoading,
        ),
      );
    }
    if (reminders.isEmpty) {
      return _EmptySurface(
        icon: ColmenisIcons.clock,
        message: l10n.activityRemindersEmpty,
        detail: l10n.activityRemindersEmptyDetail,
      );
    }

    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return BeeRefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.builder(
        controller: scrollController,
        padding: _activityScrollPadding(context),
        itemCount: reminders.length,
        itemBuilder: (context, index) {
          final reminder = reminders[index];
          final due = reminder.isDue(now);
          final title = reminder.note?.trim().isNotEmpty == true
              ? reminder.note!.trim()
              : reminder.target?.preview ?? l10n.activityReminderFallbackTitle;
          return ListTile(
            key: ValueKey('reminder-row-${reminder.id}'),
            leading: Icon(
              due ? ColmenisIcons.bellRing : ColmenisIcons.clock,
              size: 20,
              color: due
                  ? context.colors.primary
                  : context.colors.onSurfaceVariant,
            ),
            title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: reminder.notBefore != null
                ? Text(
                    due
                        ? l10n.activityReminderDueNow
                        : l10n.activityReminderDue(
                            _inboxTimestamp(reminder.notBefore!, l10n: l10n),
                          ),
                  )
                : null,
            onTap: () => onOpen(reminder),
          );
        },
      ),
    );
  }
}

/// Drafts surface for the Drafts filter — locally saved unsent composer
/// text that reopens the target composer.
class _DraftsList extends ConsumerWidget {
  final List<ComposeDraft> drafts;
  final ScrollController scrollController;
  final Map<String, Channel> channelById;
  final String? myPubkey;
  final void Function(ComposeDraft draft) onOpen;
  final void Function(ComposeDraft draft) onDelete;

  const _DraftsList({
    required this.drafts,
    required this.scrollController,
    required this.channelById,
    required this.myPubkey,
    required this.onOpen,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final names = ref.watch(identityNameSourcesProvider);
    if (drafts.isEmpty) {
      return _EmptySurface(
        icon: ColmenisIcons.edit,
        message: l10n.activityDraftsEmpty,
        detail: l10n.activityDraftsEmptyDetail,
      );
    }

    return ListView.builder(
      controller: scrollController,
      padding: _activityScrollPadding(context),
      itemCount: drafts.length,
      itemBuilder: (context, index) {
        final draft = drafts[index];
        final channel = channelById[draft.channelId];
        final destination = channel == null
            ? l10n.activityDraftUnavailableChannel
            : channel.isDm
            ? resolveDmChannelDisplayLabel(
                channel,
                currentPubkey: myPubkey,
                names: names,
              )
            : '#${channel.name}';
        return ListTile(
          key: ValueKey('draft-row-${draft.key}'),
          leading: Icon(
            ColmenisIcons.edit,
            size: 20,
            color: context.colors.onSurfaceVariant,
          ),
          title: Text(draft.text, maxLines: 2, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            draft.threadHeadId != null
                ? l10n.activityDraftThreadIn(destination)
                : destination,
          ),
          trailing: IconButton(
            icon: const Icon(ColmenisIcons.trash2, size: 18),
            tooltip: l10n.activityDraftDelete,
            onPressed: () => onDelete(draft),
          ),
          onTap: () => onOpen(draft),
        );
      },
    );
  }
}

/// Inbox list timestamp — desktop's `formatInboxTimestamp`:
/// time today, "Yesterday", short date this year, dated otherwise.
String _inboxTimestamp(
  int unixSeconds, {
  DateTime? now,
  AppLocalizations? l10n,
}) {
  final current = now ?? DateTime.now();
  final date = DateTime.fromMillisecondsSinceEpoch(unixSeconds * 1000);
  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(date.year, date.month, date.day);
  final dayDiff = today.difference(day).inDays;

  if (dayDiff == 0) return messageTimeFormat(null).format(date);
  if (dayDiff == 1) return (l10n ?? activeAppLocalizations()).activityYesterday;

  final name = ActiveLocale.formattingName;
  return date.year == current.year
      ? DateFormat.MMMd(name).format(date)
      : DateFormat.yMMMd(name).format(date);
}
