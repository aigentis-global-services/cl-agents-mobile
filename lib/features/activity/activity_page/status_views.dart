part of '../activity_page.dart';

class _LoadingSkeleton extends StatelessWidget {
  final ScrollController scrollController;

  const _LoadingSkeleton({required this.scrollController});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      controller: scrollController,
      padding: _activityScrollPadding(
        context,
        horizontal: Grid.gutter,
        top: Grid.gutter,
        bottom: Grid.gutter,
      ),
      itemCount: 8,
      separatorBuilder: (_, _) => const SizedBox(height: Grid.xs),
      itemBuilder: (context, _) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.colors.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          const SizedBox(width: Grid.twelve),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 140,
                  height: 12,
                  decoration: BoxDecoration(
                    color: context.colors.outlineVariant.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: Grid.xxs),
                Container(
                  width: double.infinity,
                  height: 10,
                  decoration: BoxDecoration(
                    color: context.colors.outlineVariant.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                const SizedBox(height: Grid.half),
                Container(
                  width: 220,
                  height: 10,
                  decoration: BoxDecoration(
                    color: context.colors.outlineVariant.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptySurface extends StatelessWidget {
  final IconData icon;
  final String message;
  final String? detail;

  const _EmptySurface({required this.icon, required this.message, this.detail});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Grid.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: Grid.lg, color: context.colors.onSurfaceVariant),
            const SizedBox(height: Grid.xxs),
            Text(
              message,
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: Grid.half),
              Text(
                detail!,
                style: context.textTheme.bodySmall?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyFilterState extends StatelessWidget {
  final InboxFilter filter;
  final bool unreadOnly;

  const _EmptyFilterState({required this.filter, required this.unreadOnly});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (unreadOnly) {
      return _EmptySurface(
        icon: ColmenisIcons.mailOpen,
        message: l10n.activityEmptyUnread,
        detail: l10n.activityEmptyUnreadDetail,
      );
    }
    final (icon, message) = switch (filter) {
      InboxFilter.dm => (ColmenisIcons.messageSquare, l10n.activityEmptyDms),
      InboxFilter.mention => (ColmenisIcons.atSign, l10n.activityEmptyMentions),
      InboxFilter.thread => (
        ColmenisIcons.messageSquare,
        l10n.activityEmptyThreads,
      ),
      InboxFilter.needsAction => (
        ColmenisIcons.circleAlert,
        l10n.activityEmptyNeedsAction,
      ),
      InboxFilter.activity => (
        ColmenisIcons.activity,
        l10n.activityEmptyActivity,
      ),
      InboxFilter.agentActivity => (
        ColmenisIcons.bot,
        l10n.activityEmptyAgentUpdates,
      ),
      _ => (ColmenisIcons.bell, l10n.activityEmptyDefault),
    };
    return _EmptySurface(icon: icon, message: message);
  }
}

class _ErrorView extends StatelessWidget {
  final Future<void> Function() onRetry;

  const _ErrorView({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ColmenisIcons.triangleAlert,
            size: Grid.lg,
            color: context.colors.error,
          ),
          const SizedBox(height: Grid.xxs),
          Text(
            l10n.activityLoadFailed,
            style: context.textTheme.bodyMedium?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Grid.xs),
          FilledButton.icon(
            onPressed: () => unawaited(onRetry()),
            icon: const Icon(ColmenisIcons.refreshCcw, size: 16),
            label: Text(l10n.commonRetry),
          ),
        ],
      ),
    );
  }
}
