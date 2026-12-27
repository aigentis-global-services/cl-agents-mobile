import '../../l10n/app_localizations.dart';

/// The catalog text for a server error (D111.2), or null when the client does
/// not know the code yet. The caller then shows `error.message`, which the
/// server localizes by `Accept-Language` (D111.3).
///
/// [code] and [reason] are `error.code` and `error.reason`; [limit] is
/// `error.limit`. Parameters are never parsed out of the message.
String? localizedErrorMessage(
  AppLocalizations l10n, {
  required String code,
  String? reason,
  int? limit,
}) => switch ((code, reason)) {
  ('authorization_denied', 'agent_creation') =>
    l10n.errorAuthorizationDeniedAgentCreation,
  ('limit_reached', 'max_agents_per_member') when limit != null =>
    l10n.errorLimitReachedMaxAgentsPerMember(limit),
  ('organization_suspended', _) => l10n.errorOrganizationSuspended,
  _ => null,
};
