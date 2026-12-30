import 'package:flutter/material.dart';

import '../../../shared/l10n/l10n.dart';

import '../../../shared/me/me_sync.dart';

/// Offers an explicit choice for conflicting pending Solo organization edits.
Future<void> offerMeRecovery(BuildContext context, MeSync sync) async {
  final pending = sync.prefs?.getString(sync.pendingKey);
  if (pending == null) return;
  final discard = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l10n.channelsMeConflictTitle),
      content: Text(context.l10n.channelsMeConflictBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.l10n.channelsMeKeepPending),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(context.l10n.channelsMeDiscardPhoneChange),
        ),
      ],
    ),
  );
  if (discard == true) await sync.discardPending(pending);
}
