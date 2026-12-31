/// Invented sample data and fake providers for the screenshots.
library;

import 'dart:async';

import 'package:colmenis/features/channels/channel.dart';
import 'package:colmenis/features/channels/channel_management_provider.dart';
import 'package:colmenis/features/channels/channel_messages_provider.dart';
import 'package:colmenis/features/channels/channel_mutes/channel_mutes_provider.dart';
import 'package:colmenis/features/channels/channel_sections/channel_sections_provider.dart';
import 'package:colmenis/features/channels/channel_sections/channel_sections_storage.dart';
import 'package:colmenis/features/channels/channel_sort/channel_sort_provider.dart';
import 'package:colmenis/features/channels/channel_stars/channel_stars_provider.dart';
import 'package:colmenis/features/channels/channel_typing_provider.dart';
import 'package:colmenis/features/channels/channel_window.dart';
import 'package:colmenis/features/channels/channels_provider.dart';
import 'package:colmenis/features/channels/mobile_huddle_controller.dart';
import 'package:colmenis/features/profile/presence_cache_provider.dart';
import 'package:colmenis/features/profile/profile_provider.dart';
import 'package:colmenis/features/profile/user_status.dart';
import 'package:colmenis/features/profile/user_status_provider.dart';
import 'package:colmenis/shared/agents/owned_agent_directory.dart';
import 'package:colmenis/shared/community/community.dart';
import 'package:colmenis/shared/community/community_icon_provider.dart';
import 'package:colmenis/shared/community/community_membership_provider.dart';
import 'package:colmenis/shared/community/community_provider.dart';
import 'package:colmenis/shared/custom_emoji/custom_emoji_provider.dart';
import 'package:colmenis/shared/hosted/hosted_relay_auth.dart';
import 'package:colmenis/shared/hosted/known_communities_provider.dart';
import 'package:colmenis/shared/hosted/known_community_sync_provider.dart';
import 'package:colmenis/shared/hosted/organization_sign_in.dart';
import 'package:colmenis/shared/identity_archives/identity_archives.dart';
import 'package:colmenis/shared/l10n/locale_provider.dart';
import 'package:colmenis/shared/me/default_agent.dart';
import 'package:colmenis/shared/me/me_groups.dart';
import 'package:colmenis/shared/me/me_sync.dart';
import 'package:colmenis/shared/mentions/agent_identity_provider.dart';
import 'package:colmenis/shared/profile/user_cache_provider.dart';
import 'package:colmenis/shared/profile/user_profile.dart';
import 'package:colmenis/shared/read_state/read_state_provider.dart';
import 'package:colmenis/shared/relay/relay.dart';
import 'package:colmenis/shared/theme/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:nostr/nostr.dart' as nostr;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/remote_agents_fixture.dart';
import 'harness.dart';

// People and agents.
final me = fakeOwner.public;
final carlos = 'a1' * 32;
final lucia = 'b2' * 32;
final diego = 'c3' * 32;
final nizzKeys = fakeAgentKeys;
final salesKeys = nostr.Keys('0' * 63 + '4');
final nizz = nizzKeys.public;
final salesAgent = salesKeys.public;

final people = <String, UserProfile>{
  me: UserProfile(
    pubkey: me,
    displayName: 'Mariana López',
    about: 'Gerente comercial',
    nip05Handle: 'mariana@example.com',
  ),
  carlos: UserProfile(
    pubkey: carlos,
    displayName: 'Carlos Rivera',
    about: 'Ejecutivo de cuentas',
    nip05Handle: 'carlos@example.com',
  ),
  lucia: UserProfile(pubkey: lucia, displayName: 'Lucía Ortega'),
  diego: UserProfile(pubkey: diego, displayName: 'Diego Herrera'),
  nizz: UserProfile(
    pubkey: nizz,
    displayName: 'Nizz',
    about: 'Asistente de la organización',
    ownerPubkey: me,
  ),
  salesAgent: UserProfile(
    pubkey: salesAgent,
    displayName: 'Asistente de ventas',
    about: 'Prepara cotizaciones y da seguimiento a prospectos',
    ownerPubkey: me,
  ),
};

// Channels.
const generalId = '11111111-2222-4333-8444-555555555555';
const salesId = '22222222-3333-4444-8555-666666666666';
const forumId = '33333333-4444-4555-8666-777777777777';
const dmId = '44444444-5555-4666-8777-888888888888';
const nizzDmId = '55555555-6666-4777-8888-999999999999';
const privateId = '66666666-7777-4888-8999-aaaaaaaaaaaa';

int now() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

Channel _channel(
  String id,
  String name, {
  String type = 'stream',
  String visibility = 'open',
  String description = '',
  int members = 6,
  bool isLinked = false,
  List<String> participants = const [],
  List<String> participantPubkeys = const [],
}) => Channel(
  id: id,
  name: name,
  channelType: type,
  visibility: visibility,
  description: description,
  createdBy: me,
  createdAt: DateTime(2026, 3, 2),
  memberCount: members,
  lastMessageAt: DateTime.now().subtract(const Duration(minutes: 8)),
  isMember: true,
  isLinked: isLinked,
  participants: participants,
  participantPubkeys: participantPubkeys,
);

final general = _channel(
  generalId,
  'general',
  description: 'Avisos y conversación del equipo comercial',
  members: 12,
);
final sales = _channel(
  salesId,
  'ventas',
  description: 'Pipeline, cotizaciones y cierres',
);
final forum = _channel(
  forumId,
  'propuestas',
  type: 'forum',
  description: 'Propuestas para revisión',
);
final directMessage = _channel(
  dmId,
  'DM',
  type: 'dm',
  visibility: 'private',
  members: 2,
  participants: const ['Carlos Rivera', 'Mariana López'],
  participantPubkeys: [carlos, me],
);
final nizzMessage = _channel(
  nizzDmId,
  'DM',
  type: 'dm',
  visibility: 'private',
  members: 2,
  participants: const ['Nizz', 'Mariana López'],
  participantPubkeys: [nizz, me],
);
final keyAccounts = _channel(
  privateId,
  'cuentas-clave',
  visibility: 'private',
  members: 4,
  isLinked: true,
);

final allChannels = [
  general,
  sales,
  keyAccounts,
  forum,
  directMessage,
  nizzMessage,
];

Community community() => Community.create(
  name: 'Comercial',
  relayUrl: 'wss://acme-comercial.relay.colmenis.ai',
  pubkey: me,
  nsec: fakeOwner.nsec,
);

List<ChannelMember> members() => [
  for (final (pubkey, role) in [
    (me, 'owner'),
    (carlos, 'admin'),
    (lucia, 'member'),
    (diego, 'member'),
    (nizz, 'bot'),
    (salesAgent, 'bot'),
  ])
    ChannelMember(
      pubkey: pubkey,
      role: role,
      joinedAt: DateTime(2026, 3, 2),
      displayName: people[pubkey]!.displayName,
    ),
];

String eventId(int index) => index.toRadixString(16).padLeft(64, '0');

NostrEvent message(
  int index,
  String pubkey,
  String content, {
  required String channelId,
  required int minutesAgo,
  String? replyTo,
}) => NostrEvent(
  id: eventId(index),
  pubkey: pubkey,
  createdAt: now() - minutesAgo * 60,
  kind: EventKind.streamMessage,
  tags: [
    ['h', channelId],
    if (replyTo != null) ['e', replyTo, '', 'reply'],
  ],
  content: content,
  sig: '',
);

NostrEvent reaction(
  int index,
  int target,
  String pubkey,
  String emoji, {
  required String channelId,
}) => NostrEvent(
  id: eventId(index),
  pubkey: pubkey,
  createdAt: now() - 60,
  kind: EventKind.reaction,
  tags: [
    ['h', channelId],
    ['e', eventId(target)],
  ],
  content: emoji,
  sig: '',
);

List<NostrEvent> generalMessages() => [
  message(
    1,
    carlos,
    'Buenos días, equipo. Ya quedó firmada la renovación de Grupo Norte.',
    channelId: generalId,
    minutesAgo: 190,
  ),
  message(
    2,
    lucia,
    '¡Excelente noticia! Actualizo el **pipeline** antes de la junta.',
    channelId: generalId,
    minutesAgo: 182,
  ),
  message(
    3,
    me,
    'Nizz, ¿puedes resumir los pendientes de la semana?',
    channelId: generalId,
    minutesAgo: 45,
  ),
  message(
    4,
    nizz,
    'Claro. Estos son los pendientes:\n\n'
    '1. Enviar la cotización a Distribuidora Sol\n'
    '2. Confirmar la demo del jueves\n'
    '3. Revisar el contrato de soporte\n\n'
    'Puedo preparar el borrador de la cotización si me lo pides.',
    channelId: generalId,
    minutesAgo: 44,
  ),
  message(
    5,
    diego,
    'Yo confirmo la demo del jueves a las 11:00.',
    channelId: generalId,
    minutesAgo: 12,
  ),
  reaction(20, 1, lucia, '🎉', channelId: generalId),
  reaction(21, 1, me, '🎉', channelId: generalId),
  reaction(22, 1, diego, '👏', channelId: generalId),
  reaction(23, 4, me, '👍', channelId: generalId),
];

Map<String, ChannelWindowThreadSummary> generalSummaries() => {
  eventId(4): ChannelWindowThreadSummary(
    replyCount: 2,
    descendantCount: 2,
    lastReplyAt: now() - 600,
    participantPubkeys: [me, nizz],
  ),
};

class FixedChannels extends ChannelsNotifier {
  FixedChannels(this._channels, {this.pending = false, this.failed = false});

  final List<Channel> _channels;
  final bool pending;
  final bool failed;

  @override
  Future<List<Channel>> build() {
    if (pending) return Completer<List<Channel>>().future;
    if (failed) return Future.error('Connection refused');
    return Future.value(_channels);
  }

  @override
  Future<void> waitForUnreadCatchUp() async {}

  @override
  Future<void> ensureDirectoryLoaded() async {}

  @override
  List<ChannelMember> cachedMembersForChannel(String channelId) => members();
}

/// A connected relay that holds nothing.
class QuietRelay extends RelaySessionNotifier {
  @override
  SessionState build() => const SessionState(status: SessionStatus.connected);

  @override
  Future<List<NostrEvent>> fetchHistory(
    NostrFilter filter, {
    Duration timeout = const Duration(seconds: 8),
  }) async => [];

  @override
  Future<List<NostrEvent>> queryRelay(
    List<NostrFilter> filters, {
    Duration timeout = const Duration(seconds: 8),
  }) async => [];

  @override
  Future<void Function()> subscribe(
    NostrFilter filter,
    void Function(NostrEvent) onEvent, {
    void Function(String message)? onClosed,
  }) async => () {};

  @override
  Future<void Function()> subscribeWithStatus(
    NostrFilter filter,
    void Function(NostrEvent) onEvent, {
    void Function(String message)? onClosed,
    required void Function(RelaySubscriptionStatus status) onStatusChanged,
    bool resumeSince = true,
  }) async {
    onStatusChanged(RelaySubscriptionStatus.ready);
    return () {};
  }
}

class _Config extends RelayConfigNotifier {
  @override
  RelayConfig build() => RelayConfig(
    baseUrl: 'https://acme-comercial.relay.colmenis.ai',
    nsec: fakeOwner.nsec,
  );
}

class _Users extends UserCacheNotifier {
  @override
  Map<String, UserProfile> build() => people;

  @override
  UserProfile? get(String pubkey) => people[pubkey.toLowerCase()];

  @override
  Future<bool> preload(List<String> pubkeys) async => true;

  @override
  Future<bool> refresh(List<String> pubkeys) async => true;
}

class _Profile extends ProfileNotifier {
  @override
  Future<UserProfile?> build() async => people[me];
}

class _Presence extends PresenceNotifier {
  @override
  Future<String> build() async => 'online';
}

class _PresenceCache extends PresenceCacheNotifier {
  @override
  Map<String, String> build() => {
    me: 'online',
    carlos: 'online',
    lucia: 'away',
    nizz: 'online',
    salesAgent: 'online',
  };
}

class _Status extends UserStatusNotifier {
  @override
  Future<UserStatus?> build() async => const UserStatus(
    text: 'En reunión con clientes',
    emoji: '📅',
    updatedAt: 1,
  );
}

class _Lifecycle extends AppLifecycleNotifier {
  @override
  AppLifecycleState build() => AppLifecycleState.resumed;
}

class _Communities extends CommunityListNotifier {
  _Communities(this._communities);

  final List<Community> _communities;

  @override
  Future<List<Community>> build() async => _communities;
}

class _Stars extends ChannelStarsNotifier {
  @override
  ChannelStarsState build() => const ChannelStarsState(isReady: true);
}

class _Mutes extends ChannelMutesNotifier {
  @override
  ChannelMutesState build() => const ChannelMutesState(isReady: true);
}

class _Sections extends ChannelSectionsNotifier {
  @override
  ChannelSectionsState build() => const ChannelSectionsState(
    isReady: true,
    store: ChannelSectionStore(),
    version: 1,
  );
}

class _Sort extends ChannelSortNotifier {
  @override
  ChannelSortState build() => const ChannelSortState(isReady: true);
}

class _ReadState extends ReadStateNotifier {
  @override
  ReadStateState build() => ReadStateState(
    isReady: true,
    pubkey: me,
    // Everything but #ventas has been read.
    contexts: {
      for (final channel in allChannels)
        if (channel.id != salesId) channel.id: now(),
    },
    version: 1,
  );
}

class FixedMessages extends ChannelMessagesNotifier {
  FixedMessages(super.channelId, this._value, {this.summaries = const {}});

  final AsyncValue<List<NostrEvent>> _value;
  final Map<String, ChannelWindowThreadSummary> summaries;

  @override
  AsyncValue<List<NostrEvent>> build() => _value;

  @override
  bool get hasLoadedMessages => _value.hasValue;

  @override
  Map<String, ChannelWindowThreadSummary> get threadSummaries => summaries;

  @override
  bool get reachedOldest => true;

  @override
  Future<bool> fetchOlder() async => false;
}

class _Typing extends ChannelTypingNotifier {
  _Typing(super.channelId, this._pubkeys);

  final List<String> _pubkeys;

  @override
  List<TypingEntry> build() => [
    for (final pubkey in _pubkeys)
      TypingEntry(
        pubkey: pubkey,
        expiresAtMs: DateTime.now().millisecondsSinceEpoch + 600000,
      ),
  ];
}

/// The signed-in app: a member of the community "Comercial".
Future<List<Override>> world(
  Variant variant, {
  List<Channel>? channels,
  bool channelsPending = false,
  bool channelsFailed = false,
  RelaySessionNotifier Function()? relay,
  FakeRegistry? registry,
  OrganizationSignIn? signIn,
  bool withAgents = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  PackageInfo.setMockInitialValues(
    appName: 'Colmenis',
    packageName: 'com.colmenis.mobile',
    version: '1.0.0',
    buildNumber: '1',
    buildSignature: '',
  );
  final prefs = await SharedPreferences.getInstance();
  final active = community();
  final account = registry ?? FakeRegistry(bound: me);
  final session = relay ?? QuietRelay.new;
  final directory = [
    for (final pubkey in [
      if (withAgents) ...[nizz, salesAgent],
    ])
      AgentDirectoryEntry(
        pubkey: pubkey,
        displayName: people[pubkey]!.displayName,
      ),
  ];
  return [
    savedPrefsProvider.overrideWithValue(prefs),
    spanishLocalizationEnabledProvider.overrideWithValue(true),
    appLocaleProvider.overrideWithValue(variant.locale),
    relaySessionProvider.overrideWith(session),
    relayConfigProvider.overrideWith(_Config.new),
    relayClientProvider.overrideWithValue(
      RelayClient(baseUrl: 'http://localhost:3000'),
    ),
    myPubkeyProvider.overrideWithValue(me),
    currentPubkeyProvider.overrideWith((ref) => me),
    userCacheProvider.overrideWith(_Users.new),
    profileProvider.overrideWith(_Profile.new),
    presenceProvider.overrideWith(_Presence.new),
    presenceCacheProvider.overrideWith(_PresenceCache.new),
    userStatusProvider.overrideWith(_Status.new),
    appLifecycleProvider.overrideWith(_Lifecycle.new),
    communityListProvider.overrideWith(() => _Communities([active])),
    activeCommunityProvider.overrideWith((ref) async => active),
    communityIconProvider.overrideWith((ref, relayUrl) async => null),
    currentCommunityRoleProvider.overrideWithValue(
      const AsyncData(CommunityMemberRole.owner),
    ),
    communityMembershipProvider.overrideWith(
      (ref) async => CommunityMembershipSnapshot(
        snapshotFound: true,
        members: [CommunityMember(pubkey: me, role: CommunityMemberRole.owner)],
      ),
    ),
    knownCommunitiesProvider.overrideWith((ref) async => const []),
    knownCommunitySyncProvider.overrideWithValue(null),
    organizationSignInProvider.overrideWithValue(signIn),
    organizationAccountProvider.overrideWithValue(account),
    builderlabAccountProvider.overrideWithValue(account),
    meSyncProvider.overrideWithValue(
      MeSync(
        session(),
        RelayConfig(
          baseUrl: 'https://acme-comercial.relay.colmenis.ai',
          nsec: fakeOwner.nsec,
        ),
        prefs: prefs,
      ),
    ),
    meGroupsProvider.overrideWith((ref) => Stream.value(const MeGroups())),
    defaultAgentProvider.overrideWith((ref) => Stream.value(nizz)),
    channelsProvider.overrideWith(
      () => FixedChannels(
        channels ?? allChannels,
        pending: channelsPending,
        failed: channelsFailed,
      ),
    ),
    channelStarsProvider.overrideWith(_Stars.new),
    channelMutesProvider.overrideWith(_Mutes.new),
    channelSectionsProvider.overrideWith(_Sections.new),
    channelSortProvider.overrideWith(_Sort.new),
    readStateProvider.overrideWith(_ReadState.new),
    agentDirectoryProvider.overrideWith((ref) async => directory),
    agentOwnersProvider.overrideWith((ref) async => {nizz: me, salesAgent: me}),
    ownedAgentDirectoryProvider.overrideWith(
      (ref) async => [
        for (final entry in directory)
          OwnedAgentDirectoryEntry(
            pubkey: entry.pubkey,
            displayName: entry.displayName,
          ),
      ],
    ),
    knownAgentPubkeysProvider.overrideWithValue({nizz, salesAgent}),
    customEmojiListProvider.overrideWithValue(const []),
    identityArchivesProvider.overrideWith((ref) async => <String>{}),
  ];
}

/// Providers scoped to one channel's conversation.
List<Override> conversation(
  Channel channel, {
  List<NostrEvent> messages = const [],
  AsyncValue<List<NostrEvent>>? value,
  Map<String, ChannelWindowThreadSummary> summaries = const {},
  List<String> typing = const [],
}) => [
  channelMessagesProvider(channel.id).overrideWith(
    () => FixedMessages(
      channel.id,
      value ?? AsyncData(messages),
      summaries: summaries,
    ),
  ),
  channelTypingProvider(
    channel.id,
  ).overrideWith(() => _Typing(channel.id, typing)),
  channelDetailsProvider(
    channel.id,
  ).overrideWith((ref) async => ChannelDetails.fromChannel(channel)),
  channelCanvasProvider(channel.id).overrideWith(
    (ref) async =>
        const ChannelCanvas(content: null, updatedAt: null, authorPubkey: null),
  ),
  channelMembersProvider(channel.id).overrideWith((ref) async => members()),
  channelBotPubkeysProvider(
    channel.id,
  ).overrideWith((ref) async => {nizz, salesAgent}),
  huddleLifecycleProvider(channel.id).overrideWith((ref) async => const []),
];
