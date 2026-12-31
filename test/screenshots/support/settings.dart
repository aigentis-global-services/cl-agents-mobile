import 'package:colmenis/features/pairing/pairing_page.dart';
import 'package:colmenis/features/profile/profile_edit_page.dart';
import 'package:colmenis/features/profile/settings_profile_header.dart';
import 'package:colmenis/features/settings/settings_page.dart';
import 'package:flutter/material.dart';

/// The settings page as `lib/app.dart` assembles it.
Widget settingsPage(BuildContext context) => SettingsPage(
  profileHeader: const SettingsProfileHeader(),
  profileEditPageBuilder: (_) =>
      const ProfileEditPage(startInPhotoEditor: true),
  onSetStatus: (_) {},
  onEditDisplayName: (_) async {},
  onEditProfileDescription: (_) async {},
  identityRecoveryPageBuilder: (_) =>
      const PairingPage(addingCommunity: true, identityRecoveryOnly: true),
);
