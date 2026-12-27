import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/relay/relay.dart';
import '../../shared/relay/relay_author_provider.dart';
import 'timeline_message.dart';

/// The relay's signing key, for [formatTimeline] to attribute edits of
/// messages the relay signed on someone's behalf. Call from a hook build.
///
/// Null, with no relay request, unless an edit in [events] needs it
/// ([editsNeedRelayKey]); until the key arrives such edits are not applied.
String? useEditRelayKey(WidgetRef ref, List<NostrEvent> events) {
  final needed = useMemoized(() => editsNeedRelayKey(events), [events]);
  if (!needed) return null;
  final relay = ref.watch(
    relayConfigProvider.select((config) => config.baseUrl),
  );
  return ref.watch(relayAuthorProvider(relay)).value;
}
