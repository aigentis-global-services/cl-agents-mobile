import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/deeplink/deep_link.dart';
import '../../shared/theme/colmenis_icons.dart';
import '../../shared/theme/theme.dart';
import 'organization_invitation.dart';

/// What a signed-in person who belongs to no organization sees
/// (`ACCOUNT_STATUS_NEEDS_ORGANIZATION`). Organizations are created on the
/// desktop and web apps, so this explains that and takes an invitation link;
/// it never creates one.
class NoOrganizationPage extends HookConsumerWidget {
  const NoOrganizationPage({
    super.key,
    required this.checking,
    required this.onCheckAgain,
    required this.onSignOut,
    this.email,
  });

  /// The signed-in account's email, when the Builderlab verified one.
  final String? email;

  /// A re-check of the account is running.
  final bool checking;

  /// Reads the account again, for example after accepting an invitation.
  final VoidCallback onCheckAgain;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final link = useTextEditingController();
    final linkError = useState<String?>(null);
    final latestCheck = useRef(onCheckAgain)..value = onCheckAgain;
    final latestChecking = useRef(checking)..value = checking;
    useEffect(() {
      // Accepting an invitation happens in the browser: look again on return.
      final listener = AppLifecycleListener(
        onResume: () {
          if (!latestChecking.value) latestCheck.value();
        },
      );
      return listener.dispose;
    }, const []);

    void openLink() {
      final parsed = parseOrganizationInvitationInput(link.text);
      if (parsed == null) {
        linkError.value =
            'This isn’t an invitation link for your organization.';
        return;
      }
      linkError.value = null;
      unawaited(openOrganizationInvitation(context, ref, parsed));
    }

    final address = email?.trim();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Grid.gutter),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    ColmenisIcons.users,
                    size: 40,
                    color: context.colors.onSurfaceVariant,
                  ),
                  const SizedBox(height: Grid.sm),
                  Text(
                    'You’re not in an organization yet',
                    key: const Key('no-organization-title'),
                    textAlign: TextAlign.center,
                    style: context.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: Grid.xs),
                  Text(
                    '${address == null || address.isEmpty ? '' : 'You’re signed in as $address. '}'
                    'Organizations are created in the Colmenis desktop or web '
                    'app, not here. Ask an administrator of your organization '
                    'to invite you, or create one there, then come back.',
                    key: const Key('no-organization-explanation'),
                    textAlign: TextAlign.center,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: Grid.md),
                  TextField(
                    key: const Key('organization-invitation-field'),
                    controller: link,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: (_) => linkError.value = null,
                    onSubmitted: (_) => openLink(),
                    decoration: InputDecoration(
                      labelText: 'Invitation link',
                      hintText: 'Paste the link from your invitation email',
                      errorText: linkError.value,
                    ),
                  ),
                  const SizedBox(height: Grid.xs),
                  OutlinedButton(
                    key: const Key('organization-invitation-submit'),
                    onPressed: openLink,
                    child: const Text('Open invitation'),
                  ),
                  const SizedBox(height: Grid.md),
                  FilledButton(
                    key: const Key('no-organization-check-again'),
                    onPressed: checking ? null : onCheckAgain,
                    child: Text(checking ? 'Checking…' : 'Check again'),
                  ),
                  TextButton(
                    key: const Key('no-organization-sign-out'),
                    onPressed: checking ? null : onSignOut,
                    child: const Text('Sign out'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
