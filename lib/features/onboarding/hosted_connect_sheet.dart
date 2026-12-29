import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/hosted/hosted_flow.dart';
import '../../shared/l10n/l10n.dart';
import '../../shared/hosted/hosted_environment.dart';
import '../../shared/widgets/onboarding_step_page.dart';
import '../../shared/widgets/bee_loading_mark.dart';
import '../../shared/widgets/onboarding_loading_page.dart';
import '../../shared/identity_transfer/nsec_import_sheet.dart';
import '../../shared/hosted/hosted_flow_problem_message.dart';
import '../../shared/utils/string_utils.dart';
import '../../shared/theme/grid.dart';
import '../../shared/theme/theme_extensions.dart';
import 'hosted_community_selection.dart';
import 'hosted_join_policy_view.dart';
import 'hosted_profile_setup.dart';

/// Presents the app-scoped real flow without retaining credentials or keys.
class HostedConnectSheet extends HookConsumerWidget {
  const HostedConnectSheet({
    super.key,
    required this.flow,
    this.onAddCommunity,
    this.fullScreen = false,
    this.onBack,
    this.presentedStage,
  });
  final HostedFlow flow;
  final VoidCallback? onAddCommunity;
  final bool fullScreen;
  final VoidCallback? onBack;
  final HostedFlowStage? presentedStage;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    useListenable(flow);
    final l10n = context.l10n;
    final stage = presentedStage ?? flow.stage;
    final showLinkedIdentity = useState(false);
    Future<void> importIdentity() async {
      Future<void>? pendingImport;
      Future<void> save(String nsec) =>
          pendingImport = flow.importIdentity(nsec);
      final mismatch = l10n.authIdentityMismatch;
      if (fullScreen) {
        await Navigator.of(context).push<bool>(
          CupertinoPageRoute(
            builder: (_) => NsecImportSheet(
              onImport: save,
              mismatchMessage: mismatch,
              fullScreen: true,
            ),
          ),
        );
      } else {
        await showNsecImportSheet(
          context,
          mismatchMessage: mismatch,
          onImport: save,
        );
      }
      // Dismissing the sheet does not cancel a secure-store write in flight.
      // Finish that operation before resuming, even when the modal returned null.
      if (pendingImport == null) return;
      try {
        await pendingImport;
      } catch (_) {
        return; // The sheet already presented the import failure.
      }
      if (context.mounted && flow.stage == HostedFlowStage.setupIdentity) {
        await flow.retry();
      }
    }

    final actionStyle = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      shape: const StadiumBorder(),
    );
    final working = stage == HostedFlowStage.working;
    final message = switch (stage) {
      HostedFlowStage.idle => l10n.onboardingConnectContinue,
      HostedFlowStage.working =>
        flow.addingCommunityName == null
            ? l10n.onboardingConnectSecuring
            : l10n.onboardingConnectAdding(flow.addingCommunityName!),
      HostedFlowStage.setupIdentity =>
        flow.requiredIdentityPubkey == null
            ? flow.canCreateIdentity
                  ? l10n.onboardingConnectCreateOrImportBody
                  : l10n.onboardingConnectImportBody
            : l10n.onboardingConnectNoBackupBody,
      HostedFlowStage.confirmBackup =>
        flow.bindingOnly
            ? l10n.onboardingConnectLinkBody
            : l10n.onboardingConnectBackupBody(HostedEnvironment.origin.host),
      HostedFlowStage.chooseCommunities =>
        l10n.onboardingConnectSelectCommunity,
      HostedFlowStage.communityConflict => l10n.onboardingConnectConflictBody(
        flow.addingCommunityName ?? '',
      ),
      HostedFlowStage.chooseIdentity =>
        flow.identityChoices.where((choice) => choice.fromCloud).length > 1
            ? l10n.onboardingConnectChooseCloudManyBody
            : flow.identityChoices.any((choice) => choice.fromCloud)
            ? l10n.onboardingConnectChooseCloudOneBody
            : flow.canCreateIdentity
            ? l10n.onboardingConnectChooseOrCreateBody
            : l10n.onboardingConnectChooseBody,
      HostedFlowStage.profile => l10n.onboardingConnectProfileBody,
      HostedFlowStage.acceptPolicy => l10n.onboardingConnectPolicyBody,
      HostedFlowStage.signIn => l10n.onboardingConnectSignInBody,
      HostedFlowStage.browserReturned =>
        l10n.onboardingConnectBrowserReturnedBody,
      HostedFlowStage.complete => l10n.onboardingConnectComplete,
      HostedFlowStage.blocked => hostedFlowProblemMessage(l10n, flow.problem),
    };
    if (fullScreen && stage == HostedFlowStage.chooseCommunities) {
      return HostedCommunitySelection(
        flow: flow,
        fullScreen: true,
        onAddCommunity: onAddCommunity,
        onBack: onBack,
      );
    }
    if (fullScreen &&
        stage == HostedFlowStage.acceptPolicy &&
        flow.joinPolicy != null) {
      return HostedJoinPolicyView(
        key: ValueKey(flow.joinPolicy!.version),
        policy: flow.joinPolicy!,
        onAccept: flow.acceptJoinPolicy,
        fullScreen: true,
        onBack: onBack,
      );
    }
    final children = <Widget>[
      if (!fullScreen && stage == HostedFlowStage.setupIdentity) ...[
        Text(
          flow.requiredIdentityPubkey == null
              ? flow.canCreateIdentity
                    ? l10n.onboardingConnectCreateOrImportTitle
                    : l10n.onboardingConnectImportTitle
              : l10n.onboardingConnectBringIdentityTitle,
          style: context.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: Grid.twelve),
      ],
      if (!fullScreen) Text(message, style: context.textTheme.bodyLarge),
      const SizedBox(height: Grid.sm),
      if (stage == HostedFlowStage.confirmBackup) ...[
        Text(
          flow.backupAccountEmail == null
              ? l10n.onboardingConnectNoReceivingAccount
              : l10n.onboardingConnectReceivingAccount(
                  flow.backupAccountEmail!,
                ),
          style: context.textTheme.bodyLarge,
        ),
        const SizedBox(height: Grid.twelve),
        SelectableText(
          fullNpub(flow.backupPubkey ?? '') ?? '',
          style: context.textTheme.bodySmall,
        ),
        const SizedBox(height: Grid.twelve),
        FilledButton(
          style: actionStyle,
          onPressed: flow.confirmBackup,
          child: Text(
            flow.bindingOnly
                ? l10n.onboardingConnectLinkAndContinue
                : l10n.onboardingConnectBackUpAndContinue,
          ),
        ),
        TextButton(
          style: actionStyle,
          onPressed: () => flow.leave(),
          child: Text(l10n.onboardingConnectCancelSetup),
        ),
        TextButton(
          style: actionStyle,
          onPressed: flow.signOutAccount,
          child: Text(l10n.authSignOut),
        ),
      ],
      for (final choice in flow.identityChoices)
        Padding(
          padding: const EdgeInsets.only(bottom: Grid.sm),
          child: OutlinedButton(
            onPressed: () => flow.chooseIdentity(choice.pubkey),
            child: Padding(
              padding: const EdgeInsets.all(Grid.sm),
              child: Column(
                children: [
                  Text(choice.label),
                  Text(fullNpub(choice.pubkey) ?? choice.pubkey),
                ],
              ),
            ),
          ),
        ),
      if (stage == HostedFlowStage.chooseIdentity && flow.canCreateIdentity)
        FilledButton(
          style: actionStyle,
          onPressed: flow.createIdentity,
          child: Text(l10n.onboardingConnectCreateNewIdentity),
        ),
      if (stage == HostedFlowStage.setupIdentity) ...[
        if (flow.canCreateIdentity) ...[
          FilledButton(
            style: actionStyle,
            onPressed: flow.createIdentity,
            child: Text(l10n.onboardingConnectCreateMyIdentity),
          ),
          const SizedBox(height: Grid.xxs),
        ],
        FilledButton(
          style: actionStyle.copyWith(
            backgroundColor: WidgetStatePropertyAll(context.colors.primary),
            foregroundColor: WidgetStatePropertyAll(context.colors.onPrimary),
          ),
          onPressed: importIdentity,
          child: Text(l10n.onboardingConnectImportExisting),
        ),
        const SizedBox(height: Grid.twelve),
        Text(
          flow.bindingOnly
              ? l10n.onboardingConnectLinkNote
              : l10n.onboardingConnectNewIdentityNote,
          textAlign: TextAlign.center,
          style: context.textTheme.bodySmall,
        ),
        if (flow.requiredIdentityPubkey != null) ...[
          const SizedBox(height: Grid.xxs),
          TextButton(
            onPressed: () =>
                showLinkedIdentity.value = !showLinkedIdentity.value,
            child: Text(
              showLinkedIdentity.value
                  ? l10n.onboardingConnectHideLinked
                  : l10n.onboardingConnectViewLinked,
            ),
          ),
          if (showLinkedIdentity.value)
            SelectableText(
              fullNpub(flow.requiredIdentityPubkey!) ??
                  flow.requiredIdentityPubkey!,
              style: context.textTheme.bodySmall,
            ),
        ],
      ],
      if (stage == HostedFlowStage.profile && flow.saveProfile != null)
        HostedProfileSetup(save: flow.saveProfile!, skip: flow.finishProfile),
      if (stage == HostedFlowStage.acceptPolicy && flow.joinPolicy != null)
        HostedJoinPolicyView(
          key: ValueKey(flow.joinPolicy!.version),
          policy: flow.joinPolicy!,
          onAccept: flow.acceptJoinPolicy,
        ),
      if (stage == HostedFlowStage.chooseCommunities)
        HostedCommunitySelection(flow: flow, onAddCommunity: onAddCommunity),
      if (stage == HostedFlowStage.communityConflict)
        FilledButton(
          onPressed: flow.skipConflictingCommunity,
          child: Text(l10n.onboardingConnectKeepSavedSkip),
        ),
      if (flow.canChooseDifferentIdentity)
        FilledButton(
          onPressed: flow.chooseDifferentIdentity,
          child: Text(l10n.onboardingConnectChooseDifferent),
        ),
      if (flow.canSkipFailedCommunity)
        TextButton(
          onPressed: flow.skipFailedCommunity,
          child: Text(l10n.onboardingConnectSkipCommunity),
        ),
      if (flow.canChangeCommunities)
        TextButton(
          onPressed: flow.backToCommunityChoices,
          child: Text(l10n.onboardingConnectBackToChoices),
        ),
      if ((stage == HostedFlowStage.blocked ||
              stage == HostedFlowStage.communityConflict) &&
          flow.addedCommunityCount > 0)
        Text(
          flow.canRetry && stage == HostedFlowStage.blocked
              ? l10n.onboardingConnectAddedKeptRetry(flow.addedCommunityCount)
              : l10n.onboardingConnectAddedKept(flow.addedCommunityCount),
        ),
      if (working && !fullScreen) const Center(child: BeeLoadingMark()),
      if (!working &&
          stage != HostedFlowStage.profile &&
          stage != HostedFlowStage.acceptPolicy &&
          stage != HostedFlowStage.chooseIdentity &&
          stage != HostedFlowStage.setupIdentity &&
          stage != HostedFlowStage.confirmBackup &&
          stage != HostedFlowStage.chooseCommunities &&
          stage != HostedFlowStage.communityConflict &&
          stage != HostedFlowStage.complete &&
          stage != HostedFlowStage.browserReturned &&
          flow.canRetry)
        FilledButton(
          onPressed: flow.retry,
          child: Text(
            stage == HostedFlowStage.signIn
                ? l10n.onboardingConnectStartLoginAgain
                : l10n.authTryAgain,
          ),
        ),
    ];
    if (!fullScreen) {
      return SingleChildScrollView(
        padding: const EdgeInsets.all(Grid.gutter),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      );
    }
    final title = switch (stage) {
      HostedFlowStage.setupIdentity =>
        flow.requiredIdentityPubkey == null
            ? flow.canCreateIdentity
                  ? l10n.onboardingConnectCreateOrImportTitle
                  : l10n.onboardingConnectImportTitle
            : l10n.onboardingConnectBringIdentityTitle,
      HostedFlowStage.confirmBackup =>
        flow.bindingOnly
            ? l10n.onboardingConnectLinkTitle
            : l10n.onboardingConnectBackUpTitle,
      HostedFlowStage.chooseIdentity =>
        l10n.onboardingConnectChooseIdentityTitle,
      HostedFlowStage.working =>
        flow.addingCommunityName == null
            ? l10n.onboardingConnectGettingReady
            : l10n.onboardingConnectJoining,
      HostedFlowStage.blocked =>
        flow.failedCommunityName == null
            ? l10n.onboardingConnectTryAgainTitle
            : l10n.onboardingConnectCouldntOpen(flow.failedCommunityName!),
      HostedFlowStage.communityConflict => l10n.onboardingConnectKeepSavedTitle,
      HostedFlowStage.browserReturned =>
        l10n.onboardingConnectContinueBrowserTitle,
      _ => l10n.onboardingConnectTitle,
    };
    if (working) return OnboardingLoadingPage(title: title, onCancel: onBack);
    bool isAction(Widget widget) => widget is ButtonStyleButton;
    return OnboardingStepPage(
      title: title,
      subtitle: message,
      onBack: onBack ?? () {},
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children.where((widget) => !isAction(widget)).toList(),
      ),
      actions: children.where(isAction).toList(),
    );
  }
}
