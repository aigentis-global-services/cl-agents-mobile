import '../../l10n/app_localizations.dart';
import 'hosted_flow.dart';

String hostedFlowProblemMessage(
  AppLocalizations l10n,
  HostedFlowProblem? problem,
) => switch (problem) {
  HostedFlowProblem.communityCreationRejected =>
    l10n.authProblemCommunityCreationRejected,
  HostedFlowProblem.unsupportedEnvironment =>
    l10n.authProblemUnsupportedEnvironment,
  HostedFlowProblem.accountSetupRequired =>
    l10n.authProblemAccountSetupRequired,
  HostedFlowProblem.invitePolicyRequired =>
    l10n.authProblemInvitePolicyRequired,
  HostedFlowProblem.inviteExpired => l10n.authProblemInviteExpired,
  HostedFlowProblem.inviteExhausted => l10n.authProblemInviteExhausted,
  HostedFlowProblem.inviteInvalid => l10n.authProblemInviteInvalid,
  HostedFlowProblem.inviteRestricted => l10n.authProblemInviteRestricted,
  HostedFlowProblem.inviteOwnerMismatch => l10n.authProblemInviteOwnerMismatch,
  HostedFlowProblem.denied => l10n.authProblemDenied,
  HostedFlowProblem.differentAccount => l10n.authProblemDifferentAccount,
  HostedFlowProblem.identityUnreadable => l10n.authProblemIdentityUnreadable,
  HostedFlowProblem.unsupportedPlatform => l10n.authProblemUnsupportedPlatform,
  HostedFlowProblem.backupUnavailable => l10n.authProblemBackupUnavailable,
  HostedFlowProblem.requestRejected => l10n.authProblemRequestRejected,
  HostedFlowProblem.invalidResponse => l10n.authProblemInvalidResponse,
  HostedFlowProblem.identityMismatch => l10n.authProblemIdentityMismatch,
  HostedFlowProblem.backupRequired => l10n.authProblemBackupRequired,
  HostedFlowProblem.bindingRequired => l10n.authProblemBindingRequired,
  HostedFlowProblem.identityUnavailable => l10n.authProblemIdentityUnavailable,
  _ => l10n.authProblemGeneric,
};
