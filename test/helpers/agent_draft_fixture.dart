/// A draft as `list-agent-drafts` returns it.
Map<String, dynamic> draftJson({
  String id = 'draft-1',
  String action = 'create',
  String name = 'Research helper',
  String? agentName = 'Jarvis',
  Map<String, dynamic>? payload,
  Map<String, dynamic>? form,
  bool withForm = true,
  bool withResolver = true,
  String communityUrl = 'wss://acme-sales.relay.colmenis.ai',
  String expiresAt = '2099-01-01T00:00:00Z',
}) {
  final Map<String, dynamic> proposed =
      payload ??
      {
        'agent_name': name,
        'purpose': 'Find sources for the sales team',
        'agent_instructions': 'Cite every source.',
        'channel_ids': ['11111111-1111-1111-1111-111111111111'],
      };
  return {
    'draft_id': id,
    'action': action,
    'status': 'pending',
    'org_id': 'org',
    'community_id': 'community',
    'community_url': communityUrl,
    'requested_by_agent_id': 'agent-1',
    'requested_by_agent_name': agentName,
    'requested_by_pubkey': null,
    if (withResolver) 'resolver': 'requester',
    'request_id': 'request',
    'target_agent_id': action == 'update' ? 'target' : null,
    'payload': proposed,
    'edited_payload': null,
    if (withForm) 'form': form ?? proposed,
    'created_at': '2026-12-24T10:00:00Z',
    'expires_at': expiresAt,
    'resolved_at': null,
  };
}
