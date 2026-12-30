import 'package:flutter/material.dart';

import '../../shared/l10n/l10n.dart';

import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shared/deeplink/deep_link.dart';

/// Opens an organization invitation page outside the app. Overridable in tests.
final organizationInvitationLauncherProvider =
    Provider<Future<bool> Function(Uri)>(
      (ref) =>
          (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
    );

/// Asks before leaving the app for the invitation page, then opens it in the
/// browser. The invitation is accepted there; the member signs in again here
/// afterwards. The app never sees or forwards the invitation's token.
Future<void> openOrganizationInvitation(
  BuildContext context,
  WidgetRef ref,
  OrganizationInvitationDeepLink link,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(context.l10n.onboardingInvitationOpenTitle),
      content: Text(context.l10n.onboardingInvitationOpenBody(link.page.host)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: Text(context.l10n.onboardingInvitationCancel),
        ),
        FilledButton(
          key: const Key('organization-invitation-open'),
          onPressed: () => Navigator.pop(dialog, true),
          child: Text(context.l10n.onboardingInvitationOpen),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  var opened = false;
  try {
    opened = await ref.read(organizationInvitationLauncherProvider)(link.page);
  } on PlatformException {
    // launchUrl throws instead of returning false on some failures.
    opened = false;
  }
  if (opened || !context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(context.l10n.onboardingInvitationOpenFailed)),
  );
}
