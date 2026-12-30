part of '../channel_detail_page.dart';

class _EmptyMessages extends StatelessWidget {
  const _EmptyMessages();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ColmenisIcons.messageSquare,
            size: Grid.xl,
            color: context.colors.onSurfaceVariant,
          ),
          const SizedBox(height: Grid.xxs),
          Text(
            context.l10n.channelsNoMessagesYet,
            style: context.textTheme.bodyLarge?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: Grid.half),
          Text(
            context.l10n.channelsBeFirstToSay,
            style: context.textTheme.bodySmall?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

Widget _welcomeMessages(
  BuildContext context, {
  required double appBarTitleContentHeight,
  required double composerBottomInset,
  required List<Widget> children,
}) => SingleChildScrollView(
  padding: EdgeInsets.fromLTRB(
    Grid.gutter,
    _conversationHeaderHeight(
          context,
          titleContentHeight: appBarTitleContentHeight,
        ) +
        Grid.md,
    Grid.gutter,
    composerBottomInset + Grid.md,
  ),
  child: Column(children: children),
);
