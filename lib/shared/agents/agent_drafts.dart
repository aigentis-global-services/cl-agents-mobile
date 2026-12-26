import '../hosted/builderlab_account.dart';
import 'remote_agents.dart';

/// Agent drafts (guided agent creation, COL-447/COL-448): an agent proposes a
/// new agent or a change to one of its owner's agents, and the person who
/// resolves it reviews a form. See `docs/server-contract.md` §6 "Agent drafts".

const _agentNamePattern = r'^[\w .-]{1,64}$';
const maxAgentInstructionsLength = 20000;
const maxAgentPurposeLength = 200;
const maxAgentDraftChannels = 10;

/// The values of a draft's form: what an approval creates now.
class AgentDraftForm {
  const AgentDraftForm({
    required this.name,
    required this.instructions,
    this.purpose,
    this.modelId,
    this.reasoningEffort,
    this.channelIds = const [],
  });

  final String name;
  final String instructions;
  final String? purpose;
  final String? modelId;
  final String? reasoningEffort;
  final List<String> channelIds;

  /// Reads a draft's `form` or `payload` object. Missing or mistyped fields
  /// read as empty; the server validates what it receives.
  factory AgentDraftForm.fromJson(Object? value) {
    final json = value is Map ? value : const {};
    String? text(String key) {
      final field = json[key];
      return field is String && field.isNotEmpty ? field : null;
    }

    final channels = json['channel_ids'];
    return AgentDraftForm(
      name: text('agent_name') ?? '',
      instructions: text('agent_instructions') ?? '',
      purpose: text('purpose'),
      modelId: text('model_id'),
      reasoningEffort: text('reasoning_effort'),
      channelIds: [
        if (channels is List)
          for (final id in channels)
            if (id is String && id.isNotEmpty) id,
      ],
    );
  }

  /// The form as the user would send it: trimmed, a blank purpose cleared.
  AgentDraftForm normalized() => AgentDraftForm(
    name: name.trim(),
    instructions: instructions.trim(),
    purpose: purpose == null || purpose!.trim().isEmpty
        ? null
        : purpose!.trim(),
    modelId: modelId,
    reasoningEffort: reasoningEffort,
    channelIds: channelIds,
  );

  /// The `changes` of `update-agent-draft` and `approve-agent-draft`. A field
  /// present replaces the draft's value and `null` clears it, so the whole
  /// form is sent; the model is sent only as a pair.
  Map<String, dynamic> toChanges() {
    final form = normalized();
    final model = form.modelId != null && form.reasoningEffort != null;
    return {
      'agent_name': form.name,
      'purpose': form.purpose,
      'agent_instructions': form.instructions,
      'model_id': model ? form.modelId : null,
      'reasoning_effort': model ? form.reasoningEffort : null,
      'channel_ids': form.channelIds.isEmpty ? null : form.channelIds,
    };
  }
}

/// One agent draft as the runtime lists it.
class AgentDraft {
  const AgentDraft({
    required this.id,
    required this.action,
    required this.status,
    required this.form,
    required this.payload,
    this.communityUrl,
    this.requestedByAgentName,
    this.requestedByAgentId,
    this.requestedByPubkey,
    this.targetAgentId,
    this.resolver = 'owner',
    this.createdAt,
    this.expiresAt,
  });

  final String id;

  /// `create` or `update`; anything else is shown read-only.
  final String action;
  final String status;

  /// What an approval creates now: `payload` with the saved edits applied.
  final AgentDraftForm form;

  /// What the agent proposed.
  final AgentDraftForm payload;
  final String? communityUrl;
  final String? requestedByAgentName;
  final String? requestedByAgentId;
  final String? requestedByPubkey;
  final String? targetAgentId;

  /// `requester` or `owner`.
  final String resolver;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  bool get isCreate => action == 'create';
  bool get isPending => status == 'pending';

  /// The community's host, as `x-colmenis-community` expects it.
  String? get communityHost {
    final url = communityUrl;
    if (url == null || url.isEmpty) return null;
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isEmpty ? null : host;
  }

  /// Reads a draft leniently: a missing `form` falls back to `payload` and a
  /// missing `resolver` to the owner. Null when there is no usable id.
  static AgentDraft? tryParse(Object? value) {
    if (value is! Map) return null;
    final id = value['draft_id'];
    if (id is! String || id.isEmpty) return null;
    String? text(String key) {
      final field = value[key];
      return field is String && field.isNotEmpty ? field : null;
    }

    final payload = AgentDraftForm.fromJson(value['payload']);
    return AgentDraft(
      id: id,
      action: text('action') ?? 'create',
      status: text('status') ?? 'pending',
      form: value['form'] is Map
          ? AgentDraftForm.fromJson(value['form'])
          : payload,
      payload: payload,
      communityUrl: text('community_url'),
      requestedByAgentName: text('requested_by_agent_name'),
      requestedByAgentId: text('requested_by_agent_id'),
      requestedByPubkey: text('requested_by_pubkey'),
      targetAgentId: text('target_agent_id'),
      resolver: text('resolver') ?? 'owner',
      createdAt: DateTime.tryParse(text('created_at') ?? ''),
      expiresAt: DateTime.tryParse(text('expires_at') ?? ''),
    );
  }
}

/// The pending drafts of a `list-agent-drafts` reply; unreadable rows are
/// skipped, so one bad row never hides the others.
List<AgentDraft> parseAgentDrafts(Object? rows) => [
  if (rows is List)
    for (final row in rows)
      if (AgentDraft.tryParse(row) case final draft? when draft.isPending)
        draft,
];

/// "Expires in 6 days", "Expires in 3 hours", or "Expired".
String agentDraftExpiry(DateTime? expiresAt, DateTime now) {
  if (expiresAt == null) return '';
  final left = expiresAt.difference(now);
  if (left.isNegative) return 'Expired';
  if (left.inDays >= 1) {
    return 'Expires in ${left.inDays} ${left.inDays == 1 ? 'day' : 'days'}';
  }
  if (left.inHours >= 1) {
    return 'Expires in ${left.inHours} ${left.inHours == 1 ? 'hour' : 'hours'}';
  }
  final minutes = left.inMinutes < 1 ? 1 : left.inMinutes;
  return 'Expires in $minutes ${minutes == 1 ? 'minute' : 'minutes'}';
}

/// Why a model recommendation is missing, as the form words it.
String? recommendationUnavailableMessage(String? reason) => switch (reason) {
  null => null,
  'none_allowed' =>
    'This community allows no model that your organization offers.',
  'none_available' => 'No model is available right now.',
  'budget_reached' => 'The monthly budget for this community is reached.',
  _ => 'No model can be recommended right now.',
};

/// The catalog's `recommendation`: the model and effort it suggests and why.
class AgentModelRecommendation {
  const AgentModelRecommendation({
    required this.modelId,
    required this.reasoningEffort,
    required this.explanation,
  });

  final String modelId;
  final String reasoningEffort;
  final String explanation;

  static AgentModelRecommendation? tryParse(Object? value) {
    if (value is! Map ||
        value['model_id'] is! String ||
        value['reasoning_effort'] is! String) {
      return null;
    }
    final explanation = value['explanation'];
    return AgentModelRecommendation(
      modelId: value['model_id'] as String,
      reasoningEffort: value['reasoning_effort'] as String,
      explanation: explanation is String ? explanation : '',
    );
  }
}

/// A model catalog with its optional recommendation. Old catalogs, which carry
/// none of the newer fields, read as no recommendation.
class AgentModelCatalog {
  const AgentModelCatalog({
    required this.models,
    this.recommendation,
    this.recommendationUnavailable,
  });

  final List<RemoteAgentModel> models;
  final AgentModelRecommendation? recommendation;

  /// `none_allowed`, `none_available` or `budget_reached`, only when there is
  /// no [recommendation].
  final String? recommendationUnavailable;

  RemoteAgentModel? model(String? id) =>
      models.where((entry) => entry.id == id).firstOrNull;
}

/// The model and effort a draft form starts with: its own model when the
/// catalog lists it, else the available recommendation, else none.
(String?, String?) draftStartingModel(
  AgentModelCatalog catalog,
  AgentDraftForm form,
) {
  final own = catalog.model(form.modelId);
  if (own != null) {
    final effort = own.efforts.contains(form.reasoningEffort)
        ? form.reasoningEffort
        : own.efforts.contains('medium')
        ? 'medium'
        : own.efforts.first;
    return (own.id, effort);
  }
  final recommended = catalog.recommendation;
  final model = catalog.model(recommended?.modelId);
  if (recommended != null && model != null && model.available) {
    return (
      model.id,
      model.efforts.contains(recommended.reasoningEffort)
          ? recommended.reasoningEffort
          : model.efforts.first,
    );
  }
  return (null, null);
}

/// Fields of the draft form that validation can flag.
enum AgentDraftField { name, purpose, instructions, model, channels }

/// Validates a draft form as `register-agent` and `update-agent` do before it
/// is sent. [catalog] is null while it has not loaded, which leaves the model
/// unchecked. An empty result means the form can be sent.
Map<AgentDraftField, String> validateAgentDraftForm(
  AgentDraftForm form, {
  AgentModelCatalog? catalog,
}) {
  final errors = <AgentDraftField, String>{};
  final value = form.normalized();
  if (!RegExp(_agentNamePattern).hasMatch(value.name)) {
    errors[AgentDraftField.name] =
        'Use 1 to 64 letters, numbers, spaces, dots, hyphens or underscores.';
  }
  if (value.instructions.isEmpty) {
    errors[AgentDraftField.instructions] = 'Add instructions for the agent.';
  } else if (value.instructions.length > maxAgentInstructionsLength) {
    errors[AgentDraftField.instructions] =
        'Use at most 20,000 characters for instructions.';
  }
  final purpose = value.purpose;
  if (purpose != null) {
    if (RegExp(r'[\u0000-\u001F\u007F]').hasMatch(purpose)) {
      errors[AgentDraftField.purpose] = 'Write the purpose on one line.';
    } else if (purpose.length > maxAgentPurposeLength) {
      errors[AgentDraftField.purpose] = 'Use at most 200 characters.';
    }
  }
  if (value.channelIds.toSet().length > maxAgentDraftChannels) {
    errors[AgentDraftField.channels] = 'Choose at most 10 channels.';
  }
  final modelId = value.modelId;
  final effort = value.reasoningEffort;
  if (modelId != null || effort != null) {
    if (modelId == null || effort == null) {
      errors[AgentDraftField.model] = 'Choose a model and a reasoning effort.';
    } else if (catalog != null) {
      final model = catalog.model(modelId);
      if (model == null) {
        errors[AgentDraftField.model] =
            'This model is not offered in this community.';
      } else if (!model.available) {
        errors[AgentDraftField.model] = 'This model is not available now.';
      } else if (!model.efforts.contains(effort)) {
        errors[AgentDraftField.model] =
            'This model does not support that reasoning effort.';
      }
    }
  }
  return errors;
}

/// Why Accept must stay disabled for the chosen model, or null. The catalog
/// reports `recommendation_unavailable` when no model qualifies; then Accept
/// needs an available catalog model to be chosen.
String? agentDraftAcceptBlocker(
  AgentModelCatalog? catalog,
  String? modelId,
  String? effort,
) {
  if (catalog == null || catalog.recommendationUnavailable == null) {
    return null;
  }
  final model = catalog.model(modelId);
  if (model != null && model.available && model.efforts.contains(effort)) {
    return null;
  }
  return recommendationUnavailableMessage(catalog.recommendationUnavailable);
}

/// Words a failed draft route for the user, or null when the failure is not a
/// draft route's. Reads only the stable codes the account client keeps.
String? agentDraftFailure(Object error, BuilderlabAccountClient account) {
  bool draftRoute(String? path) =>
      path != null && path.contains('-agent-draft');
  if (error == AccountFailure.denied && draftRoute(account.lastRefusal?.path)) {
    final refusal = account.lastRefusal!;
    if (refusal.code == 'organization_suspended') {
      return "This community's organization is suspended.";
    }
    if (account.lastRefusalReason == 'agent_creation') {
      return 'You cannot create agents in this community. '
          'Ask a community admin for permission.';
    }
    return 'Your account cannot resolve this proposal.';
  }
  final rejected = account.lastRejectedRequest;
  if (error == AccountFailure.rejected && draftRoute(rejected?.path)) {
    return switch (account.lastRejectionCode) {
      'model_not_offered' =>
        'This community no longer offers the chosen model. Choose another.',
      'limit_reached' =>
        'You reached your agent limit. Delete an agent or ask an admin '
            'to raise it.',
      'draft_expired' => 'This proposal expired.',
      'draft_resolved' => 'This proposal was already resolved.',
      'name_conflict' =>
        'You already have an agent with this name. Choose another name.',
      'pending_registration' =>
        'Another agent setup is unfinished. Finish it first.',
      'community_unavailable' =>
        'This community is not available right now. Try again later.',
      'not_found' => 'This proposal no longer exists.',
      'invalid_request' => 'The server rejected a value in this proposal.',
      _ => 'The server rejected this proposal (HTTP ${rejected!.status}).',
    };
  }
  return null;
}

/// What to tell the person after an approval. [notAdded] names the channels
/// the agent is not in; [channelsAttempted] says whether the app tried to add
/// it (it can only do so in the active community).
String agentDraftApprovalMessage({
  required bool create,
  required String agentName,
  required bool registered,
  required List<String> notAdded,
  required bool channelsAttempted,
}) {
  if (!create) return 'Change approved.';
  final text = StringBuffer('Created $agentName.');
  if (!registered) {
    text.write(
      ' It may not answer in the community yet. Pull to refresh Agents.',
    );
  }
  if (notAdded.isNotEmpty) {
    final channels = notAdded.join(', ');
    text.write(
      channelsAttempted
          ? ' Could not add it to $channels. Add it from each channel’s members.'
          : ' Add it to $channels from the channel’s members: this app adds '
                'agents only in the active community.',
    );
  }
  return text.toString();
}
