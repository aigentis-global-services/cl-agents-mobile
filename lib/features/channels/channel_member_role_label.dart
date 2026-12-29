import '../../shared/l10n/l10n.dart';

/// The label of a channel member role. Known roles come from the catalog;
/// an unknown role is shown capitalized as it arrives.
String channelMemberRoleLabel(AppLocalizations l10n, String role) {
  switch (role) {
    case 'bot':
      return l10n.channelsRoleAgent;
    case '':
    case 'member':
      return l10n.channelsRoleMember;
    case 'owner':
      return l10n.channelsRoleOwner;
    case 'admin':
      return l10n.channelsRoleAdmin;
    case 'guest':
      return l10n.channelsRoleGuest;
  }
  return '${role[0].toUpperCase()}${role.substring(1)}';
}
