import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/agents/agent_draft_routes.dart';
import '../../shared/agents/agent_drafts.dart';
import '../../shared/agents/remote_agents.dart';
import '../../shared/community/community.dart';
import '../../shared/community/community_provider.dart';
import '../../shared/hosted/organization_selection.dart';
import '../../shared/l10n/l10n.dart';
import '../../shared/theme/colmenis_icons.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/frosted_app_bar.dart';
import '../../shared/widgets/frosted_scaffold.dart';
import '../../shared/widgets/sheet_action_section.dart';
import '../channels/channel_management_provider.dart';
import '../channels/channel.dart';
import '../channels/channels_provider.dart';
import '../channels/linked_channel_badge.dart';
import 'agent_model_picker.dart';

/// Reviews one agent draft. A create draft is an editable form the person
/// saves, accepts or rejects; an update draft is read-only with Approve and
/// Reject. Pops `true` once the draft is resolved.
class AgentDraftPage extends HookConsumerWidget {
  const AgentDraftPage({
    required this.controller,
    required this.draft,
    this.onResolved,
    super.key,
  });

  final RemoteAgentController controller;
  final AgentDraft draft;

  /// Called after an approval created or changed an agent, so listings reload.
  final VoidCallback? onResolved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    useListenable(controller);
    final current = useState(draft);
    final retry = useState(0);
    final directory = ref.watch(organizationDirectoryProvider).value;
    final draftHost = draft.communityHost;
    // Only an organization the Builderlab itself listed is named; a guess
    // would turn a missing listing into a refusal.
    final organizationId = draftHost == null
        ? null
        : directory?.organizationOfRelay('wss://$draftHost')?.id;
    final catalogFuture = useMemoized(
      () => draft.isCreate
          ? controller.modelCatalogFor(
              locale: 'en',
              communityHost: draftHost,
              organizationId: organizationId,
            )
          : Future<AgentModelCatalog>.value(
              const AgentModelCatalog(models: []),
            ),
      [draft.id, retry.value, organizationId],
    );
    final catalogSnapshot = useFuture(catalogFuture, preserveState: false);
    final catalog = catalogSnapshot.data;

    final form = current.value.form;
    final name = useTextEditingController(text: form.name);
    final purpose = useTextEditingController(text: form.purpose ?? '');
    final instructions = useTextEditingController(text: form.instructions);
    useListenable(name);
    useListenable(purpose);
    useListenable(instructions);
    final channelIds = useState<List<String>>(form.channelIds);
    final model = useState<String?>(form.modelId);
    final effort = useState<String?>(form.reasoningEffort);
    final error = useState<String?>(null);
    final working = useState(false);

    // The form's own model, else the recommendation, once the catalog loads.
    final startApplied = useRef(false);
    useEffect(() {
      if (startApplied.value || catalog == null) return null;
      startApplied.value = true;
      final (startModel, startEffort) = draftStartingModel(catalog, form);
      model.value = startModel ?? model.value;
      effort.value = startModel == null ? effort.value : startEffort;
      return null;
    }, [catalog]);

    final channels =
        ref.watch(channelsProvider).asData?.value ?? const <Channel>[];
    final channelNames = {
      for (final channel in channels) channel.id: channel.name,
    };
    final linkedChannelIds = {
      for (final channel in channels)
        if (channel.isLinked) channel.id,
    };
    String channelLabel(String id) =>
        channelNames[id] ??
        l10n.agentDraftsChannelFallback(
          id.length > 8 ? id.substring(0, 8) : id,
        );

    AgentDraftForm edited() => AgentDraftForm(
      name: name.text,
      purpose: purpose.text,
      instructions: instructions.text,
      modelId: model.value,
      reasoningEffort: effort.value,
      channelIds: channelIds.value,
    );

    // An update draft is a read-only review: nothing here is edited.
    final errors = draft.isCreate
        ? validateAgentDraftForm(edited(), catalog: catalog, l10n: l10n)
        : const <AgentDraftField, String>{};
    final blocker = draft.isCreate
        ? agentDraftAcceptBlocker(
            catalog,
            model.value,
            effort.value,
            l10n: l10n,
          )
        : null;
    final busy = controller.busy || working.value;
    final canAccept =
        !busy &&
        errors.isEmpty &&
        blocker == null &&
        (!draft.isCreate || catalog != null);

    Future<void> reload() async {
      await controller.refreshDrafts();
    }

    Future<void> save() async {
      error.value = null;
      final saved = await controller.saveAgentDraft(
        current.value,
        edited().normalized(),
      );
      if (!context.mounted) return;
      if (saved == null) {
        error.value = controller.failure;
        await reload();
        return;
      }
      current.value = saved;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(l10n.agentDraftsSaved)));
    }

    Future<void> accept() async {
      error.value = null;
      final messenger = ScaffoldMessenger.maybeOf(context);
      final navigator = Navigator.of(context);
      final channels = channelIds.value;
      working.value = true;
      try {
        final approval = await controller.approveAgentDraft(
          current.value,
          form: draft.isCreate ? edited().normalized() : null,
        );
        if (approval == null) {
          if (context.mounted) error.value = controller.failure;
          await reload();
          return;
        }
        // The runtime does not add the agent to channels; this person's key
        // does, in the community the active relay serves.
        final notAdded = <String>[];
        final pubkey = approval.agentPubkey;
        var attempted = false;
        if (pubkey != null && channels.isNotEmpty) {
          // Awaited: nothing here watches the community, so it may still load.
          final active = await ref
              .read(activeCommunityProvider.future)
              .then<Community?>((value) => value, onError: (_) => null);
          if (!context.mounted) return;
          final host = draft.communityHost;
          attempted =
              active != null &&
              host != null &&
              Uri.tryParse(active.relayUrl)?.host == host;
          for (final id in channels) {
            if (!attempted) {
              notAdded.add(channelLabel(id));
              continue;
            }
            try {
              await ref
                  .read(channelActionsProvider)
                  .addMembers(channelId: id, pubkeys: [pubkey]);
            } catch (_) {
              notAdded.add(channelLabel(id));
            }
          }
        }
        onResolved?.call();
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              agentDraftApprovalMessage(
                create: draft.isCreate,
                agentName: approval.agentName ?? edited().normalized().name,
                registered: approval.registered,
                notAdded: notAdded,
                channelsAttempted: attempted,
                l10n: l10n,
              ),
            ),
          ),
        );
        if (navigator.mounted) navigator.pop(true);
      } finally {
        if (context.mounted) working.value = false;
      }
    }

    Future<void> reject() async {
      error.value = null;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(l10n.agentDraftsRejectTitle),
          content: Text(l10n.agentDraftsRejectMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(l10n.commonCancel),
            ),
            TextButton(
              key: const Key('draft-reject-confirm'),
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(l10n.commonReject),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      if (await controller.rejectAgentDraft(current.value)) {
        if (context.mounted) Navigator.pop(context, true);
      } else if (context.mounted) {
        error.value = controller.failure;
        await reload();
      }
    }

    InputDecoration decoration(String hint, AgentDraftField field) =>
        InputDecoration(
          hintText: hint,
          errorText: errors[field],
          contentPadding: const EdgeInsets.symmetric(
            horizontal: Grid.xs,
            vertical: Grid.xs,
          ),
        );

    final title = draft.isCreate
        ? l10n.agentDraftsReviewNew
        : l10n.agentDraftsReviewChange;
    final host = draft.communityHost;
    final expiry = agentDraftExpiry(
      draft.expiresAt,
      DateTime.now().toUtc(),
      l10n: l10n,
    );
    return PopScope(
      canPop: !busy,
      child: FrostedScaffold(
        appBar: FrostedAppBar(
          nativeTitle: title,
          title: Text(title),
          automaticallyImplyLeading: false,
          nativeLeading: IosNavigationAction(
            label: l10n.commonBack,
            symbol: 'chevron.left',
            onPressed: busy ? null : () => Navigator.pop(context),
          ),
          leading: IconButton(
            tooltip: l10n.commonBack,
            onPressed: busy ? null : () => Navigator.pop(context),
            icon: const Icon(ColmenisIcons.arrowLeft),
          ),
        ),
        body: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              Grid.gutter,
              frostedAppBarHeight(context) + Grid.md,
              Grid.gutter,
              Grid.md,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.agentDraftsProposedHeadline(
                    draft.requestedByAgentName ?? l10n.agentDraftsAnAgent,
                    draft.isCreate ? 'create' : 'update',
                  ),
                  style: context.textTheme.titleSmall,
                ),
                if (expiry.isNotEmpty) Text(expiry),
                const SizedBox(height: Grid.sm),
                if (draft.isCreate) ...[
                  SheetActionSection(
                    label: l10n.agentDraftsCommunity,
                    children: [
                      ListTile(
                        key: const Key('draft-community'),
                        title: Text(host ?? l10n.agentDraftsUnknownCommunity),
                      ),
                    ],
                  ),
                  const SizedBox(height: Grid.sm),
                  SheetActionSection(
                    label: l10n.agentDraftsName,
                    children: [
                      TextField(
                        key: const Key('draft-name'),
                        controller: name,
                        enabled: !busy,
                        textCapitalization: TextCapitalization.words,
                        decoration: decoration(
                          l10n.agentDraftsName,
                          AgentDraftField.name,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Grid.sm),
                  SheetActionSection(
                    label: l10n.agentDraftsPurpose,
                    children: [
                      TextField(
                        key: const Key('draft-purpose'),
                        controller: purpose,
                        enabled: !busy,
                        maxLines: 1,
                        decoration: decoration(
                          l10n.agentDraftsPurposeHint,
                          AgentDraftField.purpose,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Grid.sm),
                  SheetActionSection(
                    label: l10n.agentDraftsInstructions,
                    children: [
                      TextField(
                        key: const Key('draft-instructions'),
                        controller: instructions,
                        enabled: !busy,
                        minLines: 4,
                        maxLines: 8,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.newline,
                        decoration: decoration(
                          l10n.agentDraftsInstructionsHint,
                          AgentDraftField.instructions,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Grid.sm),
                  Text(
                    l10n.agentDraftsChannels,
                    style: context.textTheme.labelLarge,
                  ),
                  if (channelIds.value.any(linkedChannelIds.contains)) ...[
                    const SizedBox(height: Grid.xxs),
                    const LinkedAgentWarning(),
                  ],
                  const SizedBox(height: Grid.xxs),
                  if (channelIds.value.isEmpty)
                    Text(l10n.agentDraftsNoChannels)
                  else
                    Wrap(
                      spacing: Grid.xxs,
                      children: [
                        for (final id in channelIds.value)
                          InputChip(
                            key: ValueKey('draft-channel-$id'),
                            label: Text(channelLabel(id)),
                            onDeleted: busy
                                ? null
                                : () => channelIds.value = [
                                    for (final other in channelIds.value)
                                      if (other != id) other,
                                  ],
                          ),
                      ],
                    ),
                  if (errors[AgentDraftField.channels] case final text?)
                    Text(text, style: TextStyle(color: context.colors.error)),
                  const SizedBox(height: Grid.sm),
                  _ModelSection(
                    controller: controller,
                    snapshot: catalogSnapshot,
                    onRetry: () => retry.value++,
                    modelId: model.value,
                    effort: effort.value,
                    busy: busy,
                    error: errors[AgentDraftField.model],
                    onChanged: (id, value) {
                      model.value = id;
                      effort.value = value;
                    },
                  ),
                ] else
                  _ReadOnlyReview(form: current.value.form),
                const SizedBox(height: Grid.sm),
                if (busy) const LinearProgressIndicator(),
                if (error.value != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Grid.xs),
                    child: Text(
                      error.value!,
                      key: const Key('draft-error'),
                      style: TextStyle(color: context.colors.error),
                    ),
                  ),
                if (blocker != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Grid.xs),
                    child: Text(
                      l10n.agentDraftsAcceptUnavailable(blocker),
                      key: const Key('draft-accept-blocker'),
                    ),
                  ),
                const SizedBox(height: Grid.sm),
                Wrap(
                  spacing: Grid.xs,
                  runSpacing: Grid.xs,
                  children: [
                    FilledButton(
                      key: const Key('draft-accept'),
                      onPressed: canAccept ? accept : null,
                      child: Text(
                        draft.isCreate
                            ? l10n.agentDraftsAccept
                            : l10n.agentDraftsApprove,
                      ),
                    ),
                    if (draft.isCreate)
                      OutlinedButton(
                        key: const Key('draft-save'),
                        onPressed: busy || errors.isNotEmpty ? null : save,
                        child: Text(l10n.commonSave),
                      ),
                    TextButton(
                      key: const Key('draft-reject'),
                      onPressed: busy ? null : reject,
                      child: Text(l10n.commonReject),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReadOnlyReview extends StatelessWidget {
  const _ReadOnlyReview({required this.form});
  final AgentDraftForm form;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget row(String label, String? value) => value == null || value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: Grid.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: context.textTheme.labelLarge),
                Text(value),
              ],
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row(l10n.agentDraftsName, form.name),
        row(l10n.agentDraftsPurpose, form.purpose),
        row(l10n.agentDraftsInstructions, form.instructions),
        row(
          l10n.agentDraftsModel,
          form.modelId == null
              ? null
              : l10n.agentDraftsModelWithEffort(
                  form.modelId!,
                  form.reasoningEffort ?? l10n.agentDraftsEffortDefault,
                ),
        ),
      ],
    );
  }
}

/// The model and effort picker with the catalog's recommendation, and each
/// model's description and availability.
class _ModelSection extends StatelessWidget {
  const _ModelSection({
    required this.controller,
    required this.snapshot,
    required this.onRetry,
    required this.modelId,
    required this.effort,
    required this.busy,
    required this.onChanged,
    this.error,
  });

  final RemoteAgentController controller;
  final AsyncSnapshot<AgentModelCatalog> snapshot;
  final VoidCallback onRetry;
  final String? modelId;
  final String? effort;
  final bool busy;
  final String? error;
  final void Function(String?, String?) onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final catalog = snapshot.data;
    final AsyncSnapshot<List<RemoteAgentModel>> models;
    if (catalog != null) {
      models = AsyncSnapshot.withData(ConnectionState.done, [
        for (final model in catalog.models)
          model.available
              ? model
              : RemoteAgentModel(
                  id: model.id,
                  name: l10n.agentDraftsModelUnavailableName(model.name),
                  efforts: model.efforts,
                  available: false,
                ),
      ]);
    } else if (snapshot.hasError) {
      models = AsyncSnapshot.withError(
        ConnectionState.done,
        snapshot.error!,
        snapshot.stackTrace ?? StackTrace.empty,
      );
    } else {
      models = const AsyncSnapshot.waiting();
    }
    final recommendation = catalog?.recommendation;
    final unavailable = recommendationUnavailableMessage(
      catalog?.recommendationUnavailable,
      l10n: l10n,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AgentModelPicker(
          controller: controller,
          catalog: models,
          onRetry: onRetry,
          modelId: modelId,
          effort: effort,
          onChanged: onChanged,
        ),
        if (error != null)
          Text(error!, style: TextStyle(color: context.colors.error)),
        if (recommendation != null && recommendation.explanation.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Grid.xs),
            child: Text(
              l10n.agentDraftsRecommended(recommendation.explanation),
              key: const Key('draft-recommendation'),
            ),
          ),
        if (unavailable != null)
          Padding(
            padding: const EdgeInsets.only(top: Grid.xs),
            child: Text(unavailable, key: const Key('draft-no-model')),
          ),
        if (catalog != null)
          for (final model in catalog.models)
            if (model.description != null || !model.available)
              Padding(
                padding: const EdgeInsets.only(top: Grid.xxs),
                child: Text(
                  '${l10n.agentDraftsModelDescription(model.name, model.description ?? '')}'
                  '${model.costTier == null ? '' : ' ${l10n.agentDraftsModelCost(model.costTier!)}'}'
                  '${model.available ? '' : ' ${l10n.agentDraftsModelUnavailableNow}'}',
                  style: context.textTheme.bodySmall,
                ),
              ),
      ],
    );
  }
}
