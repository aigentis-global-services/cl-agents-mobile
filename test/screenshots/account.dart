import 'package:colmenis/features/invites/invite_create_page.dart';
import 'package:colmenis/features/invites/invite_create_provider.dart';
import 'package:colmenis/features/invites/invite_join_provider.dart';
import 'package:colmenis/features/invites/invite_join_sheet.dart';
import 'package:colmenis/features/profile/profile_edit_page.dart';
import 'package:colmenis/features/profile/set_status_sheet.dart';
import 'package:colmenis/features/profile/user_profile_sheet.dart';
import 'package:colmenis/features/settings/theme_picker_page.dart';
import 'package:colmenis/shared/community/community_membership_provider.dart';
import 'package:colmenis/shared/deeplink/deep_link.dart';
import 'package:colmenis/shared/identity_transfer/nsec_export_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'support/harness.dart';
import 'support/settings.dart';
import 'support/world.dart';

class _Invites implements CommunityInviteActions {
  @override
  Future<void> inviteMembers({
    required Iterable<String> pubkeys,
    required CommunityMemberRole role,
  }) async {}

  @override
  Future<MintedCommunityInvite> mintInvite({
    required int ttlSeconds,
    required int? maxUses,
  }) async => MintedCommunityInvite(
    code: 'ejemplo',
    expiresAt:
        DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch ~/
        1000,
    url: 'https://acme-comercial.relay.colmenis.ai/invite/ejemplo',
    maxUses: maxUses,
    usesRemaining: maxUses,
  );
}

class _Join extends InviteJoinNotifier {
  @override
  InviteJoinState build() => const InviteJoinState(
    status: InviteJoinStatus.confirming,
    invite: InviteDeepLink(
      relayUrl: 'wss://acme-comercial.relay.colmenis.ai',
      code: 'ejemplo',
    ),
    host: 'acme-comercial.relay.colmenis.ai',
    communityName: 'Comercial',
  );
}

Future<Shot> _page(Variant variant, Widget home) async =>
    Shot(overrides: await world(variant), home: home);

Future<Shot> _sheet(
  Variant variant,
  void Function(BuildContext context, WidgetRef ref) open,
) async => _page(
  variant,
  Opener(
    open: open,
    child: Builder(builder: settingsPage),
  ),
);

void main() {
  setUpAll(setUpScreenshots);

  screen(
    'settings',
    area: 'settings',
    english: true,
    build: (variant) => _page(variant, Builder(builder: settingsPage)),
  );
  screen(
    'settings-scrolled',
    area: 'settings',
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: Builder(builder: settingsPage),
      act: (tester) =>
          tester.drag(find.byType(Scrollable).first, const Offset(0, -600)),
    ),
  );
  screen(
    'theme-picker',
    area: 'settings',
    english: true,
    build: (variant) => _page(variant, const ThemePickerPage()),
  );
  screen(
    'theme-accent-sheet',
    area: 'settings',
    build: (variant) async => Shot(
      overrides: await world(variant),
      home: const ThemePickerPage(),
      act: (tester) => tester.tap(
        find.byKey(const ValueKey('theme-preview-accent-action-button')),
      ),
    ),
  );
  screen(
    'profile-edit',
    area: 'profile',
    english: true,
    build: (variant) => _page(variant, pushed(const ProfileEditPage())),
  );
  screen(
    'profile-photo-editor',
    area: 'profile',
    build: (variant) =>
        _page(variant, const ProfileEditPage(startInPhotoEditor: true)),
  );
  screen(
    'user-profile-sheet',
    area: 'profile',
    build: (variant) =>
        _sheet(variant, (context, _) => showUserProfileSheet(context, carlos)),
  );
  screen(
    'set-status-sheet',
    area: 'profile',
    build: (variant) =>
        _sheet(variant, (context, _) => showSetStatusSheet(context)),
  );
  screen(
    'recovery-key-export-sheet',
    area: 'settings',
    build: (variant) => _sheet(
      variant,
      (context, _) => showNsecExportSheet(
        context,
        community: community(),
        isCurrent: () => true,
      ),
    ),
  );
  screen(
    'community-invite',
    area: 'invites',
    build: (variant) async => Shot(
      overrides: [
        ...await world(variant),
        communityInviteActionsProvider.overrideWithValue(_Invites()),
      ],
      home: pushed(const CommunityInvitePage()),
    ),
  );
  screen(
    'invite-join-sheet',
    area: 'invites',
    build: (variant) async => Shot(
      overrides: [
        ...await world(variant),
        inviteJoinProvider.overrideWith(_Join.new),
      ],
      home: Opener(open: (context, _) => showInviteJoinSheet(context)),
    ),
  );
}
