import 'package:colmenis/features/agents/agent_draft_page.dart';
import 'package:colmenis/features/channels/channel.dart';
import 'package:colmenis/features/channels/channels_provider.dart';
import 'package:colmenis/shared/agents/agent_drafts.dart';
import 'package:colmenis/shared/community/community.dart';
import 'package:colmenis/shared/community/community_provider.dart';
import 'package:colmenis/shared/hosted/hosted_environment.dart';
import 'package:colmenis/shared/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';

import '../../helpers/remote_agents_fixture.dart';

const draftChannelId = '11111111-1111-1111-1111-111111111111';

/// The community every draft here belongs to, on a host this build supports.
final draftCommunityUrl = 'wss://acme.${HostedEnvironment.communitySuffix}';

class DraftChannels extends ChannelsNotifier {
  DraftChannels({this.linked = false});

  final bool linked;

  @override
  Future<List<Channel>> build() async => [
    Channel(
      id: draftChannelId,
      name: 'General',
      description: '',
      createdBy: 'owner',
      createdAt: DateTime(2026),
      memberCount: 1,
      visibility: 'open',
      channelType: 'stream',
      isMember: true,
      isLinked: linked,
    ),
  ];
}

Community draftCommunity() => Community.create(
  name: 'Acme',
  relayUrl: draftCommunityUrl,
  pubkey: fakeOwner.public,
  nsec: fakeOwner.nsec,
);

/// Opens [AgentDraftPage] from a host page; [result] receives what it pops.
Future<void> openDraftPage(
  WidgetTester tester,
  RelayFakeController controller,
  AgentDraft draft, {
  List<Override> overrides = const [],
  bool linkedChannel = false,
  void Function(bool?)? onResult,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        channelsProvider.overrideWith(
          () => DraftChannels(linked: linkedChannel),
        ),
        activeCommunityProvider.overrideWith((ref) async => draftCommunity()),
        ...overrides,
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final result = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) =>
                        AgentDraftPage(controller: controller, draft: draft),
                  ),
                );
                onResult?.call(result);
              },
              child: const Text('Open draft'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open draft'));
  await tester.pumpAndSettle();
}

/// The draft as the runtime would list it, then read by the client.
AgentDraft parsedDraft(Map<String, dynamic> json) => AgentDraft.tryParse(json)!;

bool enabled(WidgetTester tester, String key) {
  final button = tester.widget<ButtonStyleButton>(find.byKey(Key(key)));
  return button.onPressed != null;
}
