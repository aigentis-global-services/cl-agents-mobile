import 'dart:convert';

import '../hosted/builderlab_account.dart';
import 'agent_drafts.dart';
import 'agent_failure.dart';
import 'remote_agents.dart';

/// What approving a draft produced.
class AgentDraftApproval {
  const AgentDraftApproval({
    required this.draft,
    this.agentPubkey,
    this.agentId,
    this.agentName,
    this.registered = true,
  });

  final AgentDraft draft;

  /// The created agent's key, for a create draft; null for an update draft
  /// whose agent no longer exists.
  final String? agentPubkey;
  final String? agentId;
  final String? agentName;

  /// False when the agent is active but its community registration could not
  /// be published, so it may not answer in the community yet.
  final bool registered;
}

/// Beekeeper draft routes for the person who resolves a draft.
extension AgentDraftRoutes on RemoteAgentController {
  void _replaceDraft(AgentDraft draft) {
    drafts = [for (final row in drafts) row.id == draft.id ? draft : row];
  }

  void _removeDraft(String id) {
    drafts = [
      for (final row in drafts)
        if (row.id != id) row,
    ];
  }

  /// Saves the form's edits on the draft (`update-agent-draft`) and returns
  /// the stored draft, or null with [RemoteAgentController.failure] set.
  Future<AgentDraft?> saveAgentDraft(
    AgentDraft draft,
    AgentDraftForm form,
  ) async {
    AgentDraft? saved;
    final ok = await run(() async {
      final subject = account.account?.subject;
      if (subject == null) throw AccountFailure.signedOut;
      final result = await account.post('/v3/beekeeper/update-agent-draft', {
        'draft_id': draft.id,
        'changes': form.toChanges(),
      }, expectedSubject: subject);
      final stored = AgentDraft.tryParse(result['draft']);
      if (stored == null) {
        throw AgentFailure((l10n) => l10n.agentDraftsErrorInvalidDraft);
      }
      _replaceDraft(stored);
      saved = stored;
    });
    return ok ? saved : null;
  }

  /// Rejects the draft (`reject-agent-draft`). True when it is resolved.
  Future<bool> rejectAgentDraft(AgentDraft draft) => run(() async {
    final subject = account.account?.subject;
    if (subject == null) throw AccountFailure.signedOut;
    await account.post('/v3/beekeeper/reject-agent-draft', {
      'draft_id': draft.id,
    }, expectedSubject: subject);
    _removeDraft(draft.id);
  });

  /// Approves the draft, with the edited [form] for a create draft. A created
  /// agent is UNATTESTED until this person's key attests it in the draft's
  /// community, as after `register-agent`; that happens here, then the agent's
  /// community registration is published. A failure after the approval leaves
  /// the draft listed, so accepting again resumes (the approval is idempotent).
  Future<AgentDraftApproval?> approveAgentDraft(
    AgentDraft draft, {
    AgentDraftForm? form,
  }) async {
    AgentDraftApproval? approval;
    final ok = await run(() async {
      final subject = account.account?.subject;
      if (subject == null) throw AccountFailure.signedOut;
      void check() {
        if (account.account?.subject != subject) {
          throw AgentFailure((l10n) => l10n.agentsErrorAccountChanged);
        }
      }

      final community = draft.communityUrl;
      if (draft.isCreate) {
        if (community == null) {
          throw AgentFailure((l10n) => l10n.agentDraftsErrorNoCommunity);
        }
        // The saved key must be the account's bound identity before anything
        // is created, so an approval never leaves an agent nobody can attest.
        await ensureBinding();
        check();
      }
      final result = await account.post('/v3/beekeeper/approve-agent-draft', {
        'draft_id': draft.id,
        if (form != null && draft.isCreate) 'changes': form.toChanges(),
      }, expectedSubject: subject);
      check();
      final resolved = AgentDraft.tryParse(result['draft']) ?? draft;
      final agent = result['agent'];
      if (!draft.isCreate) {
        _removeDraft(draft.id);
        approval = AgentDraftApproval(draft: resolved);
        return;
      }
      final pubkey = agent is Map ? agent['agent_pubkey'] : null;
      if (pubkey is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(pubkey)) {
        throw AgentFailure((l10n) => l10n.agentDraftsErrorInvalidApproval);
      }
      final status = agent is Map ? agent['status'] : null;
      if (status is! String || status.toLowerCase() != 'active') {
        final auth = await keys.withKeys(
          (key) async => signOwnerAuthorization(key, pubkey),
        );
        final attested = await account.post('/v3/beekeeper/attest-agent', {
          'agent_pubkey': pubkey,
          'owner_auth_tag_json': jsonEncode(auth),
          'community_url': community,
        }, expectedSubject: subject);
        check();
        requireStatus(attested, 'ACTIVE', 1);
      }
      final name = agent is Map && agent['agent_name'] is String
          ? agent['agent_name'] as String
          : resolved.form.name;
      var registered = true;
      try {
        await publishPolicy(community!, {'name': name, 'pubkey': pubkey});
      } catch (_) {
        registered = false;
      }
      registrationRevision++;
      _removeDraft(draft.id);
      approval = AgentDraftApproval(
        draft: resolved,
        agentPubkey: pubkey,
        agentId: agent is Map && agent['agent_id'] is String
            ? agent['agent_id'] as String
            : null,
        agentName: name,
        registered: registered,
      );
      try {
        await refresh();
      } catch (_) {
        // The agent exists; the list reloads on the next refresh.
      }
    });
    return ok ? approval : null;
  }
}
