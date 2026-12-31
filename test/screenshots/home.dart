import 'package:colmenis/features/activity/activity_page.dart';
import 'package:colmenis/features/activity/activity_provider.dart';
import 'package:colmenis/features/activity/compose_drafts_provider.dart';
import 'package:colmenis/features/activity/feed_item.dart';
import 'package:colmenis/features/activity/reminders_provider.dart';
import 'package:colmenis/features/agents/agents_page.dart';
import 'package:colmenis/features/channels/channel_management_provider.dart';
import 'package:colmenis/features/channels/default_agent_launcher.dart';
import 'package:colmenis/features/channels/me/me_page.dart';
import 'package:colmenis/features/home/home_page.dart';
import 'package:colmenis/features/search/recent_searches_provider.dart';
import 'package:colmenis/features/search/search_page.dart';
import 'package:colmenis/features/search/search_provider.dart';
import 'package:colmenis/shared/widgets/android_expanding_menu_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/misc.dart';

import 'support/harness.dart';
import 'support/settings.dart';
import 'support/world.dart';

Widget _home() => HomePage(
  onAgents: showAgents,
  openBestieConversation: (_, _, _) async {},
  defaultAgentBuilder: (context) =>
      DefaultAgentLauncher(onChooseAgent: () => showAgents(context)),
  mePageBuilder: (_, chat, workspace) =>
      MePage(sliver: true, newChatAction: chat, newWorkspaceAction: workspace),
  settingsPageBuilder: settingsPage,
  communityInvitePageBuilder: (_) => const Scaffold(),
  communityAppearancePageBuilder: (_) => const Scaffold(),
);

Finder _menu(String? label) => find.byWidgetPredicate(
  (widget) => widget is AndroidExpandingMenuButton && widget.label == label,
);

Future<void> _choose(WidgetTester tester, Finder menu, String item) async {
  await tester.tap(menu);
  await settle(tester, frames: 8);
  await tester.tap(find.text(item).last);
}

class _Activity extends ActivityNotifier {
  _Activity(this._feed);

  final HomeFeedResponse _feed;

  @override
  Future<HomeFeedResponse> build() async => _feed;
}

class _Drafts extends ComposeDraftsNotifier {
  @override
  List<ComposeDraft> build() => const [];
}

class _Reminders extends RemindersNotifier {
  @override
  Future<List<Reminder>> build() async => const [];
}

FeedItem _item(
  int index,
  String pubkey,
  String content,
  String category, {
  int kind = 9,
  int minutesAgo = 5,
}) => FeedItem(
  id: eventId(100 + index),
  kind: kind,
  pubkey: pubkey,
  content: content,
  createdAt: now() - minutesAgo * 60,
  channelId: generalId,
  channelName: 'general',
  tags: const [],
  category: category,
);

List<Override> _activity({required bool empty}) => [
  activityProvider.overrideWith(
    () => _Activity(
      HomeFeedResponse(
        mentions: empty
            ? const []
            : [
                _item(
                  1,
                  carlos,
                  '@Mariana López ¿revisas la propuesta antes de las 5?',
                  'mention',
                ),
                _item(
                  2,
                  lucia,
                  '@Mariana López ya subí el reporte mensual.',
                  'mention',
                  minutesAgo: 95,
                ),
              ],
        needsAction: const [],
        activity: const [],
        agentActivity: empty
            ? const []
            : [
                _item(
                  3,
                  nizz,
                  'Terminé el borrador de la cotización.',
                  'agent_activity',
                  kind: 43004,
                  minutesAgo: 30,
                ),
              ],
      ),
    ),
  ),
  composeDraftsProvider.overrideWith(_Drafts.new),
  remindersProvider.overrideWith(_Reminders.new),
];

class _Search extends SearchNotifier {
  _Search(this._state);

  final SearchState _state;

  @override
  SearchState build() => _state;
}

class _Recent extends RecentSearchesNotifier {
  @override
  List<String> build() => const ['cotización', 'Grupo Norte', 'demo'];
}

Future<Shot> _search(Variant variant, SearchState state) async => Shot(
  act: unfocus,
  overrides: [
    ...await world(variant),
    searchProvider.overrideWith(() => _Search(state)),
    recentSearchesProvider.overrideWith(_Recent.new),
  ],
  home: const SearchPage(),
);

void main() {
  setUpAll(setUpScreenshots);

  screen(
    'channel-list',
    area: 'home',
    english: true,
    build: (variant) async =>
        Shot(overrides: await world(variant), home: _home()),
  );
  screen(
    'channel-list-empty',
    area: 'home',
    build: (variant) async => Shot(
      overrides: await world(variant, channels: const []),
      home: _home(),
    ),
  );
  screen(
    'channel-list-loading',
    area: 'home',
    build: (variant) async => Shot(
      overrides: await world(variant, channelsPending: true),
      home: _home(),
    ),
  );
  screen(
    'channel-list-error',
    area: 'home',
    build: (variant) async => Shot(
      overrides: await world(variant, channelsFailed: true),
      home: _home(),
    ),
  );
  screen(
    'community-menu',
    area: 'home',
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: _home(),
      act: (tester) => tester.tap(_menu(variant.l10n.homeCommunityMenu)),
    ),
  );
  screen(
    'community-switcher',
    area: 'home',
    english: true,
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: _home(),
      act: (tester) => _choose(
        tester,
        _menu(variant.l10n.homeCommunityMenu),
        variant.l10n.homeSwitchCommunity,
      ),
    ),
  );
  screen(
    'create-menu',
    area: 'home',
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: _home(),
      act: (tester) => tester.tap(_menu(null)),
    ),
  );
  screen(
    'new-channel-sheet',
    area: 'home',
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: _home(),
      act: (tester) =>
          _choose(tester, _menu(null), variant.l10n.homeNewChannel),
    ),
  );
  screen(
    'new-dm-sheet',
    area: 'home',
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: _home(),
      act: (tester) => _choose(tester, _menu(null), variant.l10n.homeNewDm),
    ),
  );
  screen(
    'activity',
    area: 'notifications',
    english: true,
    build: (variant) async => Shot(
      overrides: [...await world(variant), ..._activity(empty: false)],
      home: const ActivityPage(),
    ),
  );
  screen(
    'activity-empty',
    area: 'notifications',
    build: (variant) async => Shot(
      overrides: [...await world(variant), ..._activity(empty: true)],
      home: const ActivityPage(),
    ),
  );
  screen(
    'search',
    area: 'search',
    build: (variant) => _search(variant, const SearchState.initial()),
  );
  screen(
    'search-results',
    area: 'search',
    build: (variant) => _search(
      variant,
      SearchState(
        query: 'ventas',
        channelResults: [sales],
        userResults: [
          DirectoryUser(
            pubkey: salesAgent,
            displayName: 'Asistente de ventas',
            isAgent: true,
          ),
        ],
        messageResults: [
          SearchHit(
            eventId: eventId(200),
            content: 'El reporte de ventas de este mes ya está listo.',
            kind: 9,
            pubkey: lucia,
            channelId: salesId,
            channelName: 'ventas',
            createdAt: now() - 3600,
            score: 1,
          ),
        ],
      ),
    ),
  );
}
