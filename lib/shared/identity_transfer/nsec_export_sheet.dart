import 'dart:async';

import '../../shared/l10n/l10n.dart';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../community/community.dart';
import '../security/sensitive_action_authorizer.dart';
import '../theme/theme.dart';
import '../utils/string_utils.dart';
import '../widgets/modal_presentation.dart';
import 'nsec_transfer.dart';

/// Presents explicit plaintext-export consent before device authentication.
Future<void> showNsecExportSheet(
  BuildContext context, {
  required Community community,
  required bool Function() isCurrent,
}) => showColmenisModalBottomSheet<void>(
  context: context,
  title: context.l10n.settingsExportPrivateKey,
  isScrollControlled: true,
  builder: (_) => NsecExportSheet(community: community, isCurrent: isCurrent),
);

/// Public preview and device-authorized export of the selected community key.
class NsecExportSheet extends HookConsumerWidget {
  const NsecExportSheet({
    super.key,
    required this.community,
    required this.isCurrent,
  });

  final Community community;
  final bool Function() isCurrent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final error = useState<String?>(null);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Grid.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(context.l10n.authExportIdentityFor(community.name)),
            const SizedBox(height: Grid.xs),
            SelectableText(
              fullNpub(community.pubkey ?? '') ??
                  context.l10n.settingsIdentityUnavailable,
            ),
            const SizedBox(height: Grid.sm),
            Text(context.l10n.authExportWarning),
            const SizedBox(height: Grid.sm),
            if (error.value != null)
              Text(error.value!, style: TextStyle(color: context.colors.error)),
            FilledButton(
              onPressed: busy.value
                  ? null
                  : () async {
                      busy.value = true;
                      error.value = null;
                      final session = ref.read(
                        sensitiveActionAuthorizationSessionProvider,
                      );
                      final box = context.findRenderObject() as RenderBox;
                      final origin = box.localToGlobal(Offset.zero) & box.size;
                      try {
                        final exported = await NsecTransfer.exportCommunity(
                          community: community,
                          authorize: (biometricOnly) =>
                              session.authorize(biometricOnly: biometricOnly),
                          isCurrent: () => context.mounted && isCurrent(),
                          share: (nsec) async {
                            // Native authentication can finish before its app-resume
                            // frame. Do not hand secrets to a background share UI.
                            final resumed = await _waitForResumedFrame();
                            if (!resumed ||
                                !context.mounted ||
                                !isCurrent() ||
                                WidgetsBinding.instance.lifecycleState !=
                                    AppLifecycleState.resumed) {
                              throw StateError('Export interrupted');
                            }
                            return NsecTransfer.shareFile(nsec, origin);
                          },
                        );
                        if (!context.mounted) return;
                        if (exported) {
                          Navigator.of(context).pop();
                        } else {
                          error.value = context.l10n.authExportCancelled;
                        }
                      } catch (_) {
                        if (context.mounted) {
                          error.value = context.l10n.authExportFailed;
                        }
                      } finally {
                        if (context.mounted) busy.value = false;
                      }
                    },
              child: Text(
                busy.value
                    ? context.l10n.authExportAuthorizing
                    : context.l10n.authExportSave,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<bool> _waitForResumedFrame() async {
  final binding = WidgetsBinding.instance;
  if (binding.lifecycleState != AppLifecycleState.resumed) {
    final resumed = Completer<void>();
    final listener = AppLifecycleListener(
      onResume: () {
        if (!resumed.isCompleted) resumed.complete();
      },
    );
    try {
      await resumed.future.timeout(const Duration(seconds: 5));
    } on TimeoutException {
      return false;
    } finally {
      listener.dispose();
    }
  }
  await binding.endOfFrame;
  return true;
}
