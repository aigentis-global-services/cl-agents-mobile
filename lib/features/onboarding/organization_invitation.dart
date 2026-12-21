import 'package:flutter/material.dart';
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
      title: const Text('Open your invitation?'),
      content: Text(
        'Your browser opens ${link.page.host} to accept the invitation. '
        'When you finish, return to Colmenis and check again.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('organization-invitation-open'),
          onPressed: () => Navigator.pop(dialog, true),
          child: const Text('Open'),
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
    const SnackBar(
      content: Text('Couldn’t open the invitation. Check the link and retry.'),
    ),
  );
}
