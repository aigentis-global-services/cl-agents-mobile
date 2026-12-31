part of 'channel_actions_sheet.dart';

const _channelMemberPreviewLimit = 5;
const _channelDetailsHeaderFrostScrollDistance = Grid.xxl;
const _channelDetailsSectionPadding = Grid.twelve;

/// Opens the combined mobile channel settings page.
Future<bool?> showChannelDetailsPage({
  required BuildContext context,
  required Channel channel,
  required String? currentPubkey,
  required FutureOr<void> Function(BuildContext context, String pubkey)
  onMemberTap,
  String? sectionId,
  bool personalChat = false,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute<bool>(
    builder: (_) => CoveredRouteKeyboardInsets(
      child: ChannelDetailsPage(
        channel: channel,
        currentPubkey: currentPubkey,
        onMemberTap: onMemberTap,
        sectionId: sectionId,
        personalChat: personalChat,
      ),
    ),
  ),
);

/// Opens the channel settings page as a bottom sheet, presented like the
/// channel list's long-press actions sheet.
Future<bool?> showChannelDetailsSheet({
  required BuildContext context,
  required Channel channel,
  required String? currentPubkey,
  required FutureOr<void> Function(BuildContext context, String pubkey)
  onMemberTap,
  String? sectionId,
  bool personalChat = false,
}) {
  final native = _usesNativeChannelSheet(context);
  Widget content(BuildContext context) => ChannelDetailsPage(
    channel: channel,
    currentPubkey: currentPubkey,
    onMemberTap: onMemberTap,
    sectionId: sectionId,
    personalChat: personalChat,
    inSheet: true,
    nativePresentation: native,
  );
  if (native) return _showNativeChannelSheet(context, content);
  return _showChannelLongPressSheet(context: context, builder: content);
}

/// Combined channel identity, membership, organization, and lifecycle page.
class ChannelDetailsPage extends HookConsumerWidget {
  const ChannelDetailsPage({
    super.key,
    required this.channel,
    required this.currentPubkey,
    required this.onMemberTap,
    this.sectionId,
    this.personalChat = false,
    this.inSheet = false,
    this.nativePresentation = false,
  });

  final Channel channel;
  final String? currentPubkey;
  final FutureOr<void> Function(BuildContext context, String pubkey)
  onMemberTap;
  final String? sectionId;

  /// Solo chats are organized into Solo workspaces, not channel sections, so
  /// their details omit the channel-section move.
  final bool personalChat;

  /// Renders only the scrolling content, without the page's app bar, for a
  /// bottom sheet that supplies its own drag handle.
  final bool inSheet;
  final bool nativePresentation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final displayedChannel = useState(channel);
    final resolvedChannel = displayedChannel.value;
    final scrollController = useScrollController();
    final heroNameKey = useMemoized(GlobalKey.new);
    final collapsedTitleOffset = useRef<double?>(null);
    final showCollapsedTitle = useState(false);
    final headerFrostProgress = useState(0.0);
    final isJoining = useState(false);
    final isMuted =
        ref
            .watch(channelMutesProvider)
            .store
            .channels[resolvedChannel.id]
            ?.muted ==
        true;
    final isStarred =
        ref
            .watch(channelStarsProvider)
            .store
            .channels[resolvedChannel.id]
            ?.starred ==
        true;
    final membersAsync = ref.watch(channelMembersProvider(resolvedChannel.id));
    final members = membersAsync.asData?.value ?? const <ChannelMember>[];
    final agentOwnersAsync = ref.watch(agentOwnersProvider);
    final sectionState = ref.watch(channelSectionsProvider);
    final resolvedCurrentPubkey =
        currentPubkey?.toLowerCase() ??
        ref.watch(currentPubkeyProvider)?.toLowerCase();
    final currentMember = members.cast<ChannelMember?>().firstWhere(
      (member) => member?.pubkey.toLowerCase() == resolvedCurrentPubkey,
      orElse: () => null,
    );
    final ownsOwnerAgent =
        resolvedCurrentPubkey != null &&
        members.any(
          (member) =>
              member.isOwner &&
              agentOwnersAsync.value?[member.pubkey.toLowerCase()]
                      ?.toLowerCase() ==
                  resolvedCurrentPubkey,
        );
    final canManageLifecycle =
        currentMember?.isElevated == true || ownsOwnerAgent;
    final canEdit =
        !resolvedChannel.isDm &&
        canManageLifecycle &&
        !resolvedChannel.isArchived;
    final canJoin =
        resolvedChannel.visibility == 'open' &&
        !resolvedChannel.isArchived &&
        !resolvedChannel.isMember &&
        !resolvedChannel.joinsAsGuest;
    final canAddMembers =
        membersAsync.hasValue &&
        !membersAsync.isLoading &&
        !membersAsync.hasError &&
        !resolvedChannel.isArchived &&
        resolvedChannel.canAddMembers(currentMember?.role);
    final canArchive = !resolvedChannel.isArchived && canManageLifecycle;
    final canUnarchive = resolvedChannel.isArchived && canManageLifecycle;
    final canDelete =
        !resolvedChannel.isArchived &&
        (currentMember?.isOwner == true || ownsOwnerAgent);
    final lifecycleCapabilitiesLoading =
        membersAsync.isLoading || agentOwnersAsync.isLoading;
    final lifecycleCapabilitiesUnavailable =
        membersAsync.hasError || agentOwnersAsync.hasError;
    final memberCount =
        membersAsync.value?.length ?? resolvedChannel.memberCount;
    final memberLabel =
        '$memberCount ${memberCount == 1 ? 'member' : 'members'}';
    // People, agents, then known-archived people and agents, as in the
    // members sheet.
    final archived = ref.watch(hiddenArchivedIdentitiesProvider);
    bool isArchived(ChannelMember member) =>
        archived.contains(member.pubkey.toLowerCase());
    final previewMembers = [
      for (final archivedPart in [false, true])
        for (final bot in [false, true])
          ...members.where(
            (member) =>
                member.isBot == bot && isArchived(member) == archivedPart,
          ),
    ].take(_channelMemberPreviewLimit).toList();
    final userCache = ref.watch(userCacheProvider);
    final memberLabels = watchChannelIdentityLabels(
      ref,
      resolvedChannel.id,
      previewMembers.map((member) => member.pubkey),
    );
    final participants = resolvedChannel.participantPubkeys
        .map((pubkey) => pubkey.toLowerCase())
        .toSet();
    final isDirectDm = resolvedChannel.isDm && participants.length == 2;
    final counterpart =
        isDirectDm && participants.contains(resolvedCurrentPubkey)
        ? participants.where((pubkey) => pubkey != resolvedCurrentPubkey).single
        : null;
    final counterpartProfile = userCache[counterpart];
    final identityNames = ref.watch(identityNameSourcesProvider);
    final displayName = counterpart != null
        ? dmParticipantNames(
            resolvedChannel,
            identityNames,
          ).labelFor(counterpart)
        : resolveDmChannelDisplayLabel(
            resolvedChannel,
            currentPubkey: resolvedCurrentPubkey,
            names: identityNames,
          );
    final participantKey = participants.join('|');
    useEffect(() {
      if (resolvedChannel.isDm && participants.isNotEmpty) {
        ref.read(userCacheProvider.notifier).preload(participants.toList());
      }
      return null;
    }, [resolvedChannel.isDm, participantKey]);
    final currentSectionId = sectionState.isReady
        ? sectionState.store.assignments[resolvedChannel.id]
        : sectionId;
    final previewPubkeyKey = previewMembers
        .map((member) => member.pubkey.toLowerCase())
        .join('|');

    useEffect(() {
      if (previewMembers.isNotEmpty) {
        ref
            .read(userCacheProvider.notifier)
            .preload(previewMembers.map((member) => member.pubkey).toList());
      }
      return null;
    }, [previewPubkeyKey]);

    useEffect(() {
      void updateCollapsedTitle() {
        final nextFrostProgress = !scrollController.hasClients
            ? 0.0
            : (scrollController.offset /
                      _channelDetailsHeaderFrostScrollDistance)
                  .clamp(0.0, 1.0)
                  .toDouble();
        if ((headerFrostProgress.value - nextFrostProgress).abs() > 0.001) {
          headerFrostProgress.value = nextFrostProgress;
        }

        final threshold = collapsedTitleOffset.value;
        if (threshold == null || !context.mounted) return;
        final nextValue = scrollController.offset >= threshold;
        if (showCollapsedTitle.value != nextValue) {
          showCollapsedTitle.value = nextValue;
        }
      }

      collapsedTitleOffset.value = null;
      scrollController.addListener(updateCollapsedTitle);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final nameContext = heroNameKey.currentContext;
        final renderBox = nameContext?.findRenderObject() as RenderBox?;
        if (renderBox == null || !renderBox.hasSize || !context.mounted) {
          return;
        }
        final nameBottom = renderBox
            .localToGlobal(Offset(0, renderBox.size.height))
            .dy;
        collapsedTitleOffset.value =
            scrollController.offset + nameBottom - frostedAppBarHeight(context);
        updateCollapsedTitle();
      });
      return () => scrollController.removeListener(updateCollapsedTitle);
    }, [scrollController, displayName]);

    // Files are a member feature of channels; DMs have no file area (D84).
    final showFiles = resolvedChannel.isMember && !resolvedChannel.isDm;
    Future<void> openFiles() => showChannelFilesPage(context, resolvedChannel);

    Future<void> openMembers() => showColmenisModalBottomSheet<void>(
      context: context,
      title: context.l10n.channelsMembersTitle,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => MembersSheet(
        channel: resolvedChannel,
        currentPubkey: resolvedCurrentPubkey,
        onMemberTap: onMemberTap,
      ),
    );

    Future<void> openAddMembers() async {
      await showAddChannelMembersSheet(
        context: context,
        channelId: resolvedChannel.id,
        existingPubkeys: {
          for (final member in members) member.pubkey.toLowerCase(),
        },
        isLinked: resolvedChannel.isLinked,
      );
    }

    Future<void> openManageChannel() async {
      final shouldClose = await showManageChannelSheet(
        context: context,
        channel: resolvedChannel,
        canEditDetails: canEdit,
        onChannelUpdated: (updated) => displayedChannel.value = updated,
      );
      if (shouldClose == true && context.mounted) {
        Navigator.of(context).pop(true);
      }
    }

    void toggleStar() {
      final notifier = ref.read(channelStarsProvider.notifier);
      isStarred
          ? notifier.unstarChannel(resolvedChannel.id)
          : notifier.starChannel(resolvedChannel.id);
    }

    void toggleMute() {
      final notifier = ref.read(channelMutesProvider.notifier);
      isMuted
          ? notifier.unmuteChannel(resolvedChannel.id)
          : notifier.muteChannel(resolvedChannel.id);
    }

    Future<void> joinChannel() async {
      if (isJoining.value) return;
      isJoining.value = true;
      try {
        await ref.read(channelActionsProvider).joinChannel(resolvedChannel.id);
        if (context.mounted) Navigator.of(context).pop(false);
      } on ChannelJoinUnconfirmed {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showFeedbackSnackBar(
            SnackBar(
              content: Text(context.l10n.channelsJoinUnconfirmedTryAgain),
            ),
            kind: ToastKind.generic,
          );
        }
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showFeedbackSnackBar(
            SnackBar(content: Text(context.l10n.channelsCouldNotJoinChannel)),
            kind: ToastKind.error,
          );
        }
      } finally {
        isJoining.value = false;
      }
    }

    if (nativePresentation) {
      Widget action(
        String label,
        IconData icon,
        FutureOr<void> Function()? callback, {
        bool destructive = false,
      }) => _ActionTile(
        icon: icon,
        label: label,
        onTap: callback,
        destructive: destructive,
      );
      return _NativeChannelActions(
        title: displayName,
        detailsChannel: resolvedChannel,
        heroAvatarUrl: counterpartProfile?.avatarUrl,
        heroIsAgent: counterpartProfile?.isAgent ?? false,
        memberLabel: isDirectDm ? null : memberLabel,
        groups: [
          SheetActionSection(
            children: [
              action(
                isStarred
                    ? context.l10n.channelsUnstar
                    : context.l10n.channelsStar,
                ColmenisIcons.star,
                toggleStar,
              ),
              action(
                isMuted
                    ? context.l10n.channelsUnmute
                    : context.l10n.channelsMute,
                isMuted ? ColmenisIcons.bell : ColmenisIcons.bellOff,
                toggleMute,
              ),
              if (!resolvedChannel.isDm)
                action(
                  context.l10n.channelsEdit,
                  ColmenisIcons.pencil,
                  canEdit ? openManageChannel : null,
                ),
            ],
          ),
          if (!isDirectDm)
            SheetActionSection(
              children: [
                if (canAddMembers)
                  action(
                    context.l10n.channelsAddMembers,
                    ColmenisIcons.plus,
                    openAddMembers,
                  ),
                if (membersAsync.isLoading && members.isEmpty)
                  action(
                    context.l10n.channelsMembersLoadingRow,
                    ColmenisIcons.loaderCircle,
                    null,
                  )
                else if (membersAsync.hasError && members.isEmpty)
                  action(
                    context.l10n.channelsMembersUnavailable,
                    ColmenisIcons.triangleAlert,
                    null,
                  )
                else ...[
                  for (final member in previewMembers)
                    _ChannelMemberPreviewRow(
                      member: member,
                      currentPubkey: resolvedCurrentPubkey,
                      onMemberTap: onMemberTap,
                      displayName:
                          userCache[member.pubkey.toLowerCase()]?.displayName,
                      contextualLabel:
                          memberLabels[member.pubkey.toLowerCase()],
                      avatarUrl:
                          userCache[member.pubkey.toLowerCase()]?.avatarUrl,
                      isArchived: isArchived(member),
                    ),
                  if (memberCount > _channelMemberPreviewLimit)
                    action(
                      context.l10n.channelsSeeAll,
                      ColmenisIcons.users,
                      openMembers,
                    ),
                ],
              ],
            ),
          SheetActionSection(
            children: [
              if (showFiles)
                action(
                  context.l10n.channelsFiles,
                  ColmenisIcons.folder,
                  openFiles,
                ),
              if (!personalChat)
                action(
                  context.l10n.channelsMoveToSection,
                  ColmenisIcons.folderInput,
                  () => _showMoveSectionSheet(
                    context,
                    ref,
                    channel: resolvedChannel,
                    sectionId: currentSectionId,
                  ),
                ),
              action(
                context.l10n.channelsCopyChannelName,
                ColmenisIcons.copy,
                () => copyToClipboard(
                  context,
                  resolvedChannel.name,
                  message: context.l10n.channelsChannelNameCopied,
                ),
              ),
              action(
                context.l10n.channelsCopyChannelId,
                ColmenisIcons.hash,
                () => copyToClipboard(
                  context,
                  resolvedChannel.id,
                  message: context.l10n.channelsChannelIdCopied,
                ),
              ),
            ],
          ),
          SheetActionSection(
            children: [
              if (canJoin)
                action(
                  isJoining.value
                      ? context.l10n.channelsJoiningChannel
                      : context.l10n.channelsJoinChannel,
                  ColmenisIcons.logIn,
                  isJoining.value ? null : joinChannel,
                ),
              if (resolvedChannel.isMember && !resolvedChannel.isArchived)
                action(
                  context.l10n.channelsLeaveChannel,
                  ColmenisIcons.logOut,
                  () => _confirmAndRun(
                    context,
                    ref,
                    title: context.l10n.channelsLeaveChannelTitle(
                      resolvedChannel.name,
                    ),
                    body: context.l10n.channelsLeaveChannelBody,
                    confirmLabel: context.l10n.channelsLeave,
                    action: () => ref
                        .read(channelActionsProvider)
                        .leaveChannel(resolvedChannel.id),
                  ),
                  destructive: true,
                ),
              if (lifecycleCapabilitiesLoading)
                action(
                  context.l10n.channelsLoadingChannelActions,
                  ColmenisIcons.loaderCircle,
                  null,
                )
              else if (lifecycleCapabilitiesUnavailable)
                action(
                  context.l10n.channelsChannelActionsUnavailable,
                  ColmenisIcons.triangleAlert,
                  null,
                )
              else ...[
                if (canArchive)
                  action(
                    context.l10n.channelsArchiveChannel,
                    ColmenisIcons.archive,
                    () => _confirmAndRun(
                      context,
                      ref,
                      title: context.l10n.channelsArchiveChannelTitle(
                        resolvedChannel.name,
                      ),
                      body: context.l10n.channelsArchiveChannelBody,
                      confirmLabel: context.l10n.channelsArchive,
                      action: () => ref
                          .read(channelActionsProvider)
                          .archiveChannel(resolvedChannel.id),
                    ),
                  ),
                if (canUnarchive)
                  action(
                    context.l10n.channelsUnarchiveChannel,
                    ColmenisIcons.archiveRestore,
                    () => _confirmAndRun(
                      context,
                      ref,
                      title: context.l10n.channelsUnarchiveChannelTitle(
                        resolvedChannel.name,
                      ),
                      body: context.l10n.channelsUnarchiveChannelBody,
                      confirmLabel: context.l10n.channelsUnarchive,
                      action: () => ref
                          .read(channelActionsProvider)
                          .unarchiveChannel(resolvedChannel.id),
                    ),
                  ),
                if (canDelete)
                  action(
                    context.l10n.channelsDeleteChannel,
                    ColmenisIcons.trash2,
                    () => _confirmAndRun(
                      context,
                      ref,
                      title: context.l10n.channelsDeleteChannelTitle(
                        resolvedChannel.name,
                      ),
                      body: context.l10n.channelsDeleteChannelBody,
                      confirmLabel: context.l10n.channelsDelete,
                      action: () => ref
                          .read(channelActionsProvider)
                          .deleteChannel(resolvedChannel.id),
                    ),
                    destructive: true,
                  ),
              ],
            ],
          ),
        ],
      );
    }

    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final usesNativeIosGlassBackButton =
        Navigator.canPop(context) &&
        Theme.of(context).platform == TargetPlatform.iOS;
    final content = ListView(
      key: const ValueKey('channel-details-page-list'),
      controller: scrollController,
      shrinkWrap: inSheet,
      padding: EdgeInsets.only(
        top: inSheet ? 0 : frostedAppBarHeight(context) + Grid.xs,
        bottom: MediaQuery.viewPaddingOf(context).bottom + Grid.xs,
      ),
      children: [
        _ChannelDetailsHero(
          channel: resolvedChannel,
          nameKey: heroNameKey,
          displayName: displayName,
          avatar: counterpart == null
              ? null
              : AvatarImage(
                  key: const ValueKey('dm-details-avatar'),
                  imageUrl: counterpartProfile?.avatarUrl,
                  radius: 40,
                  isAgent: counterpartProfile?.isAgent ?? false,
                  backgroundColor: context.controlSurface,
                  fallback: Text(
                    counterpartProfile?.initial ??
                        dmAvatarInitial(
                          resolvedChannel,
                          currentPubkey: resolvedCurrentPubkey,
                        ),
                    style: context.textTheme.headlineMedium?.copyWith(
                      color: context.colors.onPrimaryContainer,
                    ),
                  ),
                ),
        ),
        Padding(
          key: const ValueKey('channel-details-actions'),
          padding: const EdgeInsets.fromLTRB(
            Grid.gutter,
            _channelDetailsSectionPadding,
            Grid.gutter,
            _channelDetailsSectionPadding,
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ColmenisActionTile(
                    key: const ValueKey('channel-details-star-action'),
                    icon: null,
                    iconWidget: TablerStarIcon(
                      filled: isStarred,
                      color: isStarred
                          ? context.colors.primary
                          : context.colors.onSurface,
                    ),
                    label: isStarred
                        ? context.l10n.channelsUnstar
                        : context.l10n.channelsStar,
                    onTap: toggleStar,
                  ),
                ),
                const SizedBox(width: Grid.xxs),
                Expanded(
                  child: ColmenisActionTile(
                    key: const ValueKey('channel-details-mute-action'),
                    icon: isMuted ? ColmenisIcons.bell : ColmenisIcons.bellOff,
                    iconColor: isMuted ? context.colors.primary : null,
                    label: isMuted
                        ? context.l10n.channelsUnmute
                        : context.l10n.channelsMute,
                    onTap: toggleMute,
                  ),
                ),
                if (!resolvedChannel.isDm) ...[
                  const SizedBox(width: Grid.xxs),
                  Expanded(
                    child: ColmenisActionTile(
                      key: const ValueKey('channel-details-edit-action'),
                      icon: ColmenisIcons.pencil,
                      label: context.l10n.channelsEdit,
                      isEnabled: canEdit,
                      onTap: openManageChannel,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!isDirectDm)
          AppListCard(
            key: const ValueKey('channel-details-members-card'),
            label: memberLabel,
            dividerIndent: Grid.xs + 40 + Grid.xs,
            verticalPadding: _channelDetailsSectionPadding,
            children: [
              if (canAddMembers)
                AppListRowRaw(
                  key: const ValueKey('channel-details-add-members-row'),
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: context.colors.surfaceContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      ColmenisIcons.plus,
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                  title: Text(
                    context.l10n.channelsAddMembers,
                    style: context.textTheme.bodyLarge,
                  ),
                  trailing: const _ChannelDetailsChevron(),
                  onTap: openAddMembers,
                  verticalPadding: Grid.xxs,
                ),
              if (membersAsync.isLoading && members.isEmpty)
                AppListRow(
                  icon: ColmenisIcons.loaderCircle,
                  title: context.l10n.channelsMembersLoadingRow,
                  trailing: ColmenisLoadingIndicator(
                    size: 20,
                    semanticLabel: context.l10n.channelsMembersLoading,
                  ),
                )
              else if (membersAsync.hasError && members.isEmpty)
                AppListRow(
                  icon: ColmenisIcons.triangleAlert,
                  title: context.l10n.channelsMembersUnavailable,
                )
              else ...[
                for (final member in previewMembers)
                  _ChannelMemberPreviewRow(
                    key: ValueKey('channel-details-member-${member.pubkey}'),
                    member: member,
                    currentPubkey: resolvedCurrentPubkey,
                    onMemberTap: onMemberTap,
                    displayName:
                        userCache[member.pubkey.toLowerCase()]?.displayName,
                    contextualLabel: memberLabels[member.pubkey.toLowerCase()],
                    avatarUrl:
                        userCache[member.pubkey.toLowerCase()]?.avatarUrl,
                    isArchived: isArchived(member),
                  ),
                if (memberCount > _channelMemberPreviewLimit)
                  AppListRowRaw(
                    key: const ValueKey('channel-details-members-row'),
                    leading: const SizedBox.square(dimension: 40),
                    title: Text(
                      context.l10n.channelsSeeAll,
                      style: context.textTheme.bodyLarge,
                    ),
                    trailing: const _ChannelDetailsChevron(),
                    onTap: openMembers,
                    verticalPadding: Grid.xxs,
                  ),
              ],
            ],
          ),
        AppListCard(
          key: const ValueKey('channel-details-channel-card'),
          verticalPadding: _channelDetailsSectionPadding,
          children: [
            if (showFiles)
              AppListRow(
                key: const ValueKey('channel-details-files-row'),
                icon: ColmenisIcons.folder,
                title: context.l10n.channelsFiles,
                trailing: const _ChannelDetailsChevron(),
                onTap: openFiles,
              ),
            if (!personalChat)
              AppListRow(
                icon: ColmenisIcons.folderInput,
                title: context.l10n.channelsMoveToSection,
                trailing: const _ChannelDetailsChevron(),
                onTap: () async {
                  await _showMoveSectionSheet(
                    context,
                    ref,
                    channel: resolvedChannel,
                    sectionId: currentSectionId,
                  );
                },
              ),
            AppListRow(
              icon: ColmenisIcons.copy,
              title: context.l10n.channelsCopyChannelName,
              onTap: () {
                copyToClipboard(
                  context,
                  resolvedChannel.name,
                  message: context.l10n.channelsChannelNameCopied,
                );
              },
            ),
            AppListRow(
              icon: ColmenisIcons.hash,
              title: context.l10n.channelsCopyChannelId,
              onTap: () {
                copyToClipboard(
                  context,
                  resolvedChannel.id,
                  message: context.l10n.channelsChannelIdCopied,
                );
              },
            ),
          ],
        ),
        if (resolvedChannel.isMember ||
            canJoin ||
            lifecycleCapabilitiesLoading ||
            lifecycleCapabilitiesUnavailable ||
            canArchive ||
            canUnarchive ||
            canDelete)
          AppListCard(
            key: const ValueKey('channel-details-lifecycle-card'),
            verticalPadding: _channelDetailsSectionPadding,
            children: [
              if (canJoin)
                AppListRow(
                  icon: ColmenisIcons.logIn,
                  title: isJoining.value
                      ? context.l10n.channelsJoiningChannel
                      : context.l10n.channelsJoinChannel,
                  onTap: isJoining.value ? null : joinChannel,
                ),
              if (resolvedChannel.isMember && !resolvedChannel.isArchived)
                AppListRow(
                  icon: ColmenisIcons.logOut,
                  title: context.l10n.channelsLeaveChannel,
                  titleColor: context.colors.error,
                  onTap: () => _confirmAndRun(
                    context,
                    ref,
                    title: context.l10n.channelsLeaveChannelTitle(
                      resolvedChannel.name,
                    ),
                    body: context.l10n.channelsLeaveChannelBody,
                    confirmLabel: context.l10n.channelsLeave,
                    action: () => ref
                        .read(channelActionsProvider)
                        .leaveChannel(resolvedChannel.id),
                  ),
                ),
              if (lifecycleCapabilitiesLoading)
                AppListRow(
                  icon: ColmenisIcons.loaderCircle,
                  title: context.l10n.channelsLoadingChannelActions,
                  trailing: ColmenisLoadingIndicator(
                    size: 20,
                    semanticLabel:
                        context.l10n.channelsLoadingChannelActionsSemantic,
                  ),
                )
              else if (lifecycleCapabilitiesUnavailable)
                AppListRow(
                  icon: ColmenisIcons.triangleAlert,
                  title: context.l10n.channelsChannelActionsUnavailable,
                )
              else ...[
                if (canArchive)
                  AppListRow(
                    icon: ColmenisIcons.archive,
                    title: context.l10n.channelsArchiveChannel,
                    onTap: () => _confirmAndRun(
                      context,
                      ref,
                      title: context.l10n.channelsArchiveChannelTitle(
                        resolvedChannel.name,
                      ),
                      body: context.l10n.channelsArchiveChannelBody,
                      confirmLabel: context.l10n.channelsArchive,
                      action: () => ref
                          .read(channelActionsProvider)
                          .archiveChannel(resolvedChannel.id),
                    ),
                  ),
                if (canUnarchive)
                  AppListRow(
                    icon: ColmenisIcons.archiveRestore,
                    title: context.l10n.channelsUnarchiveChannel,
                    onTap: () => _confirmAndRun(
                      context,
                      ref,
                      title: context.l10n.channelsUnarchiveChannelTitle(
                        resolvedChannel.name,
                      ),
                      body: context.l10n.channelsUnarchiveChannelBody,
                      confirmLabel: context.l10n.channelsUnarchive,
                      action: () => ref
                          .read(channelActionsProvider)
                          .unarchiveChannel(resolvedChannel.id),
                    ),
                  ),
                if (canDelete)
                  AppListRow(
                    icon: ColmenisIcons.trash2,
                    title: context.l10n.channelsDeleteChannel,
                    titleColor: context.colors.error,
                    onTap: () => _confirmAndRun(
                      context,
                      ref,
                      title: context.l10n.channelsDeleteChannelTitle(
                        resolvedChannel.name,
                      ),
                      body: context.l10n.channelsDeleteChannelBody,
                      confirmLabel: context.l10n.channelsDelete,
                      action: () => ref
                          .read(channelActionsProvider)
                          .deleteChannel(resolvedChannel.id),
                    ),
                  ),
              ],
            ],
          ),
      ],
    );
    if (inSheet) return content;

    return FrostedScaffold(
      useUtilitySurfaceTheme: true,
      appBar: FrostedAppBar(
        nativeTitle: showCollapsedTitle.value ? displayName : '',
        centerTitle: true,
        leading: usesNativeIosGlassBackButton
            ? IosGlassNavigationButton(
                key: const ValueKey('channel-details-ios-glass-back'),
                icon: IosGlassNavigationIcon.back,
                semanticLabel: context.l10n.channelsBack,
                onPressed: () => Navigator.of(context).maybePop(),
                width: iosGlassChannelHeaderLeadingWidth,
                buttonCenterX: iosGlassChannelHeaderButtonCenterX,
              )
            : null,
        iconColor: context.colors.primary,
        actions: [
          SizedBox(
            width: usesNativeIosGlassBackButton
                ? iosGlassChannelHeaderLeadingWidth
                : 48,
            height: 48,
          ),
        ],
        frosted: headerFrostProgress.value > 0,

        title: AnimatedSwitcher(
          duration: reducedMotion
              ? Duration.zero
              : const Duration(milliseconds: 160),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeOutCubic,
          child: showCollapsedTitle.value
              ? Text(
                  displayName,
                  key: const ValueKey('channel-details-collapsed-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                )
              : const SizedBox(
                  key: ValueKey('channel-details-expanded-title-space'),
                ),
        ),
      ),
      body: content,
    );
  }
}

class _ChannelDetailsHero extends StatelessWidget {
  const _ChannelDetailsHero({
    required this.channel,
    required this.nameKey,
    required this.displayName,
    this.avatar,
  });

  final Channel channel;
  final GlobalKey nameKey;
  final String displayName;
  final Widget? avatar;

  @override
  Widget build(BuildContext context) {
    final description = channel.description.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Grid.gutter,
        Grid.xs,
        Grid.gutter,
        _channelDetailsSectionPadding,
      ),
      child: Column(
        children: [
          avatar ??
              Container(
                key: const ValueKey('channel-details-avatar'),
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: context.controlSurface,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _channelDetailsIcon(channel),
                  size: 32,
                  color: context.colors.onPrimaryContainer,
                ),
              ),
          const SizedBox(height: Grid.xxs),
          KeyedSubtree(
            key: const ValueKey('channel-details-name'),
            child: Text(
              displayName,
              key: nameKey,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: context.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: Grid.half),
            Text(
              description,
              key: const ValueKey('channel-details-description'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ChannelMemberPreviewRow extends StatelessWidget {
  const _ChannelMemberPreviewRow({
    super.key,
    required this.member,
    required this.currentPubkey,
    required this.onMemberTap,
    required this.displayName,
    required this.contextualLabel,
    required this.avatarUrl,
    this.isArchived = false,
  });

  final ChannelMember member;
  final String? currentPubkey;
  final FutureOr<void> Function(BuildContext context, String pubkey)
  onMemberTap;
  final String? displayName;

  /// The channel's contextual label for this member, when resolved.
  final String? contextualLabel;
  final String? avatarUrl;

  /// Known-archived: the row says so, in text a screen reader reads too.
  final bool isArchived;

  @override
  Widget build(BuildContext context) {
    final isSelf = member.pubkey.toLowerCase() == currentPubkey?.toLowerCase();
    final hasName = displayName?.trim().isNotEmpty == true;
    final l10n = context.l10n;
    final name = isSelf
        ? l10n.channelsYou
        : hasName
        ? displayName!.trim()
        : member.labelFor(currentPubkey);
    final label = isSelf ? name : contextualLabel ?? name;
    // Self/named initials come from the visible label; unnamed members stay
    // keyed to the hex public key so the compact-npub label doesn't render
    // `N` for everyone.
    final initial = isSelf || hasName
        ? name[0].toUpperCase()
        : (member.pubkey.isNotEmpty ? member.pubkey[0].toUpperCase() : '?');
    final roleLabel = isArchived
        ? l10n.channelsArchivedWithRole(
            channelMemberRoleLabel(l10n, member.role),
          )
        : channelMemberRoleLabel(l10n, member.role);
    final titleStyle = context.textTheme.bodyLarge;
    final roleStyle = context.textTheme.bodySmall?.copyWith(
      color: context.colors.onSurfaceVariant,
    );

    return AppListRowRaw(
      leading: AvatarImage(
        imageUrl: avatarUrl,
        radius: 20,
        backgroundColor: context.controlSurface,
        fallback: Text(initial),
        isAgent: member.isBot,
      ),
      title: Text.rich(
        TextSpan(
          style: titleStyle,
          children: [
            TextSpan(text: label),
            TextSpan(text: ' · $roleLabel', style: roleStyle),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const _ChannelDetailsChevron(),
      onTap: () => onMemberTap(context, member.pubkey),
      verticalPadding: Grid.xxs,
    );
  }
}

IconData _channelDetailsIcon(Channel channel) {
  if (channel.isPrivate) return ColmenisIcons.lock;
  if (channel.isForum) return ColmenisIcons.messageSquareText;
  return ColmenisIcons.hash;
}

class _ChannelDetailsChevron extends StatelessWidget {
  const _ChannelDetailsChevron();

  @override
  Widget build(BuildContext context) => Icon(
    ColmenisIcons.chevronRight,
    size: 18,
    color: context.colors.onSurfaceVariant,
  );
}
