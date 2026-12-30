part of '../channels_page.dart';

class _EphemeralBadge extends StatelessWidget {
  final Channel channel;

  const _EphemeralBadge({required this.channel});

  @override
  Widget build(BuildContext context) {
    final display = ephemeralChannelDisplay(channel);
    if (display == null) return const SizedBox.shrink();

    return Tooltip(
      message: display.tooltipLabel,
      child: SizedBox(
        width: _kChannelIconSize,
        child: Center(
          child: Icon(
            ColmenisIcons.clockFading,
            key: Key('channel-ephemeral-${channel.id}'),
            size: 16,
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _ErrorView extends HookConsumerWidget {
  final Object error;
  final VoidCallback onRetry;

  const _ErrorView({required this.error, required this.onRetry});

  static String _userMessage(AppLocalizations l10n, Object error) {
    if (error is RelayException) {
      // There is no API token to check. A protected community's Retry gets a
      // fresh token; once the organization sign-in has ended, the shell
      // banner owns the action instead (see build).
      if (error.statusCode == 401) {
        return l10n.channelsErrorAuthenticate;
      }
      if (error.statusCode == 403) {
        return l10n.channelsErrorAccessDenied;
      }
      return l10n.channelsErrorServer(error.statusCode);
    }
    if (error is SocketException ||
        transportFailure(error) == TransportFailure.unreachable) {
      return l10n.channelsErrorUnreachable;
    }
    return l10n.channelsErrorGeneric;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signIn = ref.watch(organizationSignInProvider);
    final auth = ref.watch(hostedRelayAuthProvider);
    useListenable(signIn);
    useListenable(auth);
    // When the relay refuses the read while the Home banner is up, the banner
    // shows the working action. Other errors keep their message and Retry: a
    // relay that does not require the organization sign-in can still serve
    // the read.
    final config = ref.watch(relayConfigProvider);
    final signInOwned =
        error is RelayException &&
        (error as RelayException).statusCode == 401 &&
        organizationSignInPromptVisible(signIn, auth, config);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Grid.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              ColmenisIcons.wifiOff,
              size: Grid.xl,
              color: context.colors.error,
            ),
            const SizedBox(height: Grid.xs),
            Text(
              context.l10n.channelsCouldNotLoadChannels,
              style: context.textTheme.titleMedium,
            ),
            const SizedBox(height: Grid.xxs),
            Text(
              signInOwned
                  ? context.l10n.channelsReconnectPrompt
                  : _userMessage(context.l10n, error),
              style: context.textTheme.bodySmall?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            if (!signInOwned) ...[
              const SizedBox(height: Grid.xs),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(ColmenisIcons.refreshCw),
                label: Text(context.l10n.channelsRetry),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
