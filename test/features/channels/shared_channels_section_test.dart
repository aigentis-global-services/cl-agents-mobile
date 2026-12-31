import 'package:colmenis/features/channels/shared_channels_section.dart';
import 'package:colmenis/shared/community/community.dart';
import 'package:colmenis/shared/community/community_provider.dart';
import 'package:colmenis/shared/deeplink/deep_link.dart';
import 'package:colmenis/shared/deeplink/pending_deep_link_provider.dart';
import 'package:colmenis/shared/hosted/shared_channels.dart';
import 'package:colmenis/shared/widgets/message_author_meta.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../helpers/widget_helpers.dart';

const _shared = SharedChannel(
  linkId: 'link-1',
  hostCommunityId: 'community-sales',
  hostCommunityName: 'Sales',
  relayUrl: 'wss://acme-sales.relay.colmenis.ai',
  hostOrganizationName: 'Acme',
  channelId: 'channel-1',
  channelName: 'key-accounts',
);

Community _community(String id, String relayUrl) =>
    Community(id: id, name: id, relayUrl: relayUrl, addedAt: DateTime(2026));

class _Communities extends CommunityListNotifier {
  _Communities(this.communities);

  final List<Community> communities;

  @override
  Future<List<Community>> build() async => communities;
}

class _Links extends PendingDeepLinkNotifier {
  final opened = <ColmenisDeepLink>[];

  @override
  ColmenisDeepLink? build() => null;

  @override
  void openLink(ColmenisDeepLink link) => opened.add(link);
}

void main() {
  testWidgets('lists shared channels and selects one', (tester) async {
    final selected = <SharedChannel>[];
    await tester.pumpWidget(
      WidgetHelpers.testable(
        overrides: [
          sharedChannelsProvider.overrideWith((ref) async => const [_shared]),
        ],
        child: SharedChannelsSection(onSelect: selected.add),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Shared channels'), findsOneWidget);
    expect(find.text('Acme · Sales'), findsOneWidget);
    await tester.tap(find.text('key-accounts'));
    expect(selected, [_shared]);
  });

  testWidgets('shows nothing without shared channels', (tester) async {
    await tester.pumpWidget(
      WidgetHelpers.testable(
        overrides: [
          sharedChannelsProvider.overrideWith((ref) async => const []),
        ],
        child: SharedChannelsSection(onSelect: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Shared channels'), findsNothing);
  });

  /// Runs [openSharedChannel] with [communities] saved. Entering the host
  /// community saves it when [admitted].
  Future<(_Links, List<String>)> open(
    WidgetTester tester,
    List<Community> communities, {
    bool admitted = true,
  }) async {
    final links = _Links();
    final entered = <String>[];
    final saved = [...communities];
    late BuildContext context;
    await tester.pumpWidget(
      WidgetHelpers.testable(
        overrides: [
          communityListProvider.overrideWith(() => _Communities(saved)),
          pendingDeepLinkProvider.overrideWith(() => links),
          sharedChannelCommunityEntryProvider.overrideWithValue((relayUrl) {
            entered.add(relayUrl);
            return Consumer(
              builder: (entry, ref, _) => TextButton(
                onPressed: () {
                  if (admitted) {
                    saved.add(_community('joined', relayUrl));
                    ref.invalidate(communityListProvider);
                  }
                  Navigator.of(entry).pop();
                },
                child: const Text('Enter'),
              ),
            );
          }),
        ],
        child: Builder(
          builder: (inner) {
            context = inner;
            return const SizedBox();
          },
        ),
      ),
    );
    final done = openSharedChannel(
      ProviderScope.containerOf(context, listen: false),
      Navigator.of(context),
      _shared,
    );
    await tester.pumpAndSettle();
    if (entered.isNotEmpty) {
      await tester.tap(find.text('Enter'));
      await tester.pumpAndSettle();
    }
    await done;
    return (links, entered);
  }

  testWidgets('a saved host community opens the channel there', (tester) async {
    final (links, entered) = await open(tester, [
      _community('saved', '${_shared.relayUrl}/'),
    ]);
    expect(entered, isEmpty);
    expect(links.opened, const [
      ChannelDeepLink(channelId: 'channel-1', communityId: 'saved'),
    ]);
  });

  testWidgets('a new host community is entered first', (tester) async {
    final (links, entered) = await open(tester, const []);
    expect(entered, [_shared.relayUrl]);
    expect(links.opened, const [
      ChannelDeepLink(channelId: 'channel-1', communityId: 'joined'),
    ]);
  });

  testWidgets('a refused entry opens nothing', (tester) async {
    final (links, _) = await open(tester, const [], admitted: false);
    expect(links.opened, isEmpty);
  });

  testWidgets('the author row shows a badge only with the identity', (
    tester,
  ) async {
    for (final showIdentity in [true, false]) {
      await tester.pumpWidget(
        WidgetHelpers.testable(
          child: MessageAuthorMeta(
            displayName: 'Ana',
            badge: 'External · Globex',
            showIdentity: showIdentity,
            timestamp: 'now',
            nameColor: Colors.black,
            metadataColor: Colors.grey,
          ),
        ),
      );
      expect(
        find.text('External · Globex'),
        showIdentity ? findsOneWidget : findsNothing,
      );
    }
  });
}
