import 'dart:async';

import '../../shared/l10n/l10n.dart';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../shared/relay/relay.dart';
import '../../shared/theme/colmenis_icons.dart';
import '../../shared/theme/theme.dart';
import '../../shared/widgets/colmenis_toast.dart';
import '../../shared/widgets/confirmation_dialog.dart';
import '../../shared/widgets/modal_presentation.dart';
import '../channels/channel.dart';
import '../channels/channel_management_provider.dart';
import '../channels/message_content.dart' show openDownloadedFileProvider;
import 'channel_file_models.dart';
import 'channel_file_paths.dart';
import 'channel_files_api.dart';
import 'channel_files_provider.dart';

/// Shown on a channel whose files its agents may search (ADR D88).
const knowledgeActiveLabel = 'Knowledge active';

/// Opens the Files screen of [channel].
Future<void> showChannelFilesPage(BuildContext context, Channel channel) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ChannelFilesPage(channel: channel),
      ),
    );

/// A channel's file area: folders, upload, rename, move, delete, download,
/// indexing state and, for owners and admins, the knowledge switch.
class ChannelFilesPage extends HookConsumerWidget {
  const ChannelFilesPage({super.key, required this.channel});

  final Channel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folder = useState(channelFilesRoot);
    final state = ref.watch(channelFilesProvider(channel.id));
    final controller = ref.read(channelFilesProvider(channel.id).notifier);
    final me = ref.watch(currentPubkeyProvider)?.toLowerCase();
    final members = ref.watch(channelMembersProvider(channel.id)).asData?.value;
    final role = members
        ?.where((member) => member.pubkey.toLowerCase() == me)
        .firstOrNull
        ?.role;
    final permissions = ChannelFilePermissions(
      role: role,
      settings: state.settings,
      archived: channel.isArchived,
      pubkey: me,
    );
    final settings = state.settings;

    useEffect(() {
      unawaited(controller.loadFolder(folder.value));
      return null;
    }, [folder.value]);

    Future<void> run(Future<void> Function() action) async {
      try {
        await action();
      } catch (error) {
        if (context.mounted) _report(context, error);
      }
    }

    Future<void> upload() => run(() async {
      final file = await ref.read(channelFilePickerProvider)();
      if (file == null) return;
      await controller.upload(file, folder: folder.value);
    });

    Future<void> newFolder() => run(() async {
      final name = await _promptText(
        context,
        title: context.l10n.channelFilesNewFolder,
        label: context.l10n.channelFilesFolderName,
        confirmLabel: context.l10n.channelFilesCreate,
        validate: (value) => validateSegment(value, context.l10n),
      );
      if (name == null) return;
      await controller.createFolder(
        joinPath(folder.value, normalizePath(name)),
      );
    });

    Future<void> rename(ChannelFileEntry entry) => run(() async {
      final target = await _promptText(
        context,
        title: context.l10n.channelFilesRenameOrMove,
        label: context.l10n.channelFilesPath,
        initial: entry.path,
        confirmLabel: context.l10n.channelFilesSave,
        validate: (value) => validatePath(normalizePath(value), context.l10n),
      );
      if (target == null) return;
      final next = normalizePath(target);
      if (next == entry.path) return;
      await controller.move(entry.path, next);
    });

    Future<void> remove(ChannelFileEntry entry) => run(() async {
      final confirmed = await showDestructiveConfirmation(
        context: context,
        title: entry.folder
            ? context.l10n.channelFilesDeleteFolderTitle
            : context.l10n.channelFilesDeleteFileTitle,
        message: entry.folder
            ? context.l10n.channelFilesDeleteFolderMessage(entry.name)
            : context.l10n.channelFilesDeleteFileMessage(entry.name),
        confirmLabel: context.l10n.channelFilesDelete,
      );
      if (!confirmed) return;
      await controller.delete(entry.path);
    });

    Future<void> open(ChannelFileEntry entry) => run(() async {
      final location = await ref
          .read(channelFilesApiProvider)
          .downloadLocation(channel.id, entry.path);
      final url = location.toString();
      await ref.read(openDownloadedFileProvider)(
        url,
        ref.read(mediaGetAuthServiceProvider).headersFor(url),
        entry.name,
      );
    });

    final supported =
        ref.watch(channelFilesSupportedProvider).asData?.value ?? true;
    if (!supported) {
      return Scaffold(
        appBar: AppBar(
          title: Text(context.l10n.channelFilesScreenTitle(channel.name)),
        ),
        body: Center(
          key: const ValueKey('channel-files-unsupported'),
          child: Padding(
            padding: const EdgeInsets.all(Grid.gutter * 2),
            child: Text(
              context.l10n.channelFilesUnsupported,
              textAlign: TextAlign.center,
              style: context.textTheme.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }

    final children = childrenOf(state.entries.values, folder.value);

    return PopScope(
      canPop: folder.value == channelFilesRoot,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) folder.value = parentOfPath(folder.value);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.l10n.channelFilesScreenTitle(channel.name)),
          actions: [
            if (permissions.canWrite)
              IconButton(
                key: const ValueKey('channel-files-new-folder'),
                tooltip: context.l10n.channelFilesNewFolder,
                icon: const Icon(ColmenisIcons.folderPlus),
                onPressed: newFolder,
              ),
          ],
        ),
        floatingActionButton: permissions.canWrite
            ? FloatingActionButton.extended(
                key: const ValueKey('channel-files-upload'),
                onPressed: state.uploading > 0 ? null : upload,
                icon: const Icon(ColmenisIcons.plus),
                label: Text(context.l10n.channelFilesUpload),
              )
            : null,
        body: Column(
          children: [
            if (state.uploading > 0)
              const LinearProgressIndicator(
                key: ValueKey('channel-files-uploading'),
              ),
            if (settings?.knowledge ?? false) const _KnowledgeBadge(),
            if (permissions.canManageSettings && settings != null)
              _SettingsCard(
                settings: settings,
                onKnowledge: (value) =>
                    run(() => controller.updateSettings(knowledge: value)),
                onFilesWrite: (value) =>
                    run(() => controller.updateSettings(filesWrite: value)),
              ),
            if (role != null && !permissions.canWrite)
              _ReadOnlyNote(archived: channel.isArchived),
            _Breadcrumbs(
              folder: folder.value,
              onSelect: (path) => folder.value = path,
            ),
            const Divider(height: 1),
            Expanded(
              child: _body(
                context,
                state: state,
                children: children,
                permissions: permissions,
                onRefresh: controller.refresh,
                onFolder: (path) => folder.value = path,
                onOpen: open,
                onRename: rename,
                onDelete: remove,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context, {
    required ChannelFilesState state,
    required List<ChannelFileEntry> children,
    required ChannelFilePermissions permissions,
    required Future<void> Function() onRefresh,
    required ValueChanged<String> onFolder,
    required ValueChanged<ChannelFileEntry> onOpen,
    required ValueChanged<ChannelFileEntry> onRename,
    required ValueChanged<ChannelFileEntry> onDelete,
  }) {
    if (state.loading && state.entries.isEmpty) {
      return const Center(
        key: ValueKey('channel-files-loading'),
        child: CircularProgressIndicator(),
      );
    }
    final error = state.error;
    if (error != null && state.entries.isEmpty) {
      return Center(
        key: const ValueKey('channel-files-error'),
        child: Padding(
          padding: const EdgeInsets.all(Grid.gutter),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(error.localized(context.l10n), textAlign: TextAlign.center),
              const SizedBox(height: Grid.xs),
              if (error.kind != ChannelFilesErrorKind.notFound)
                TextButton(
                  onPressed: onRefresh,
                  child: Text(context.l10n.channelFilesRetry),
                ),
            ],
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: children.isEmpty
          ? ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.all(Grid.gutter * 2),
                  child: Text(
                    key: const ValueKey('channel-files-empty'),
                    permissions.canWrite
                        ? context.l10n.channelFilesEmptyCanWrite
                        : context.l10n.channelFilesEmpty,
                    textAlign: TextAlign.center,
                    style: context.textTheme.bodyMedium?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            )
          : ListView.builder(
              itemCount: children.length,
              itemBuilder: (context, index) {
                final entry = children[index];
                return _EntryTile(
                  key: ValueKey('channel-file-${entry.path}'),
                  entry: entry,
                  showIndexState: state.settings?.knowledge ?? false,
                  canEdit: permissions.canWrite && !_isImplied(entry, state),
                  canDelete:
                      permissions.canDelete(
                        entry,
                        tree: state.entries.values,
                      ) &&
                      !_isImplied(entry, state),
                  onTap: () =>
                      entry.folder ? onFolder(entry.path) : onOpen(entry),
                  onOpen: () => onOpen(entry),
                  onRename: () => onRename(entry),
                  onDelete: () => onDelete(entry),
                );
              },
            ),
    );
  }

  /// A folder only implied by deeper paths has no entry of its own to rename
  /// or delete; its children are acted on directly.
  bool _isImplied(ChannelFileEntry entry, ChannelFilesState state) =>
      entry.folder && !state.entries.containsKey(entry.path);

  void _report(BuildContext context, Object error) {
    final message = error is ChannelFilesException
        ? error.localized(context.l10n)
        : context.l10n.channelFilesErrorOther;
    showColmenisToast(context, message, kind: ToastKind.error);
  }
}

class _KnowledgeBadge extends StatelessWidget {
  const _KnowledgeBadge();

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('channel-files-knowledge-active'),
      padding: const EdgeInsets.fromLTRB(
        Grid.gutter,
        Grid.xs,
        Grid.gutter,
        Grid.xxs,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Chip(
          avatar: Icon(
            ColmenisIcons.sparkles,
            size: 16,
            color: context.colors.primary,
          ),
          label: Text(context.l10n.channelFilesKnowledgeActive),
        ),
      ),
    );
  }
}

class _ReadOnlyNote extends StatelessWidget {
  const _ReadOnlyNote({required this.archived});

  final bool archived;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('channel-files-read-only'),
      padding: const EdgeInsets.symmetric(
        horizontal: Grid.gutter,
        vertical: Grid.xs,
      ),
      child: Text(
        archived
            ? context.l10n.channelFilesReadOnlyArchived
            : context.l10n.channelFilesReadOnlyNoUpload,
        style: context.textTheme.bodySmall?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.settings,
    required this.onKnowledge,
    required this.onFilesWrite,
  });

  final ChannelFileSettings settings;
  final ValueChanged<bool> onKnowledge;
  final ValueChanged<String> onFilesWrite;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('channel-files-settings'),
      children: [
        SwitchListTile(
          key: const ValueKey('channel-files-knowledge-switch'),
          title: Text(context.l10n.channelFilesKnowledgeTitle),
          subtitle: Text(context.l10n.channelFilesKnowledgeSubtitle),
          value: settings.knowledge,
          onChanged: onKnowledge,
        ),
        ListTile(
          title: Text(context.l10n.channelFilesWhoCanUpload),
          trailing: DropdownButton<String>(
            key: const ValueKey('channel-files-write-select'),
            value: settings.filesWrite,
            onChanged: (value) {
              if (value != null && value != settings.filesWrite) {
                onFilesWrite(value);
              }
            },
            items: [
              DropdownMenuItem(
                value: 'members',
                child: Text(context.l10n.channelFilesWriteMembers),
              ),
              DropdownMenuItem(
                value: 'admins',
                child: Text(context.l10n.channelFilesWriteAdmins),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({required this.folder, required this.onSelect});

  final String folder;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final crumbs = breadcrumbsFor(
      folder,
      rootLabel: context.l10n.channelFilesTitle,
    );
    return SingleChildScrollView(
      key: const ValueKey('channel-files-breadcrumbs'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Grid.xs),
      child: Row(
        children: [
          for (var i = 0; i < crumbs.length; i++) ...[
            if (i > 0)
              Icon(
                ColmenisIcons.chevronRight,
                size: 16,
                color: context.colors.onSurfaceVariant,
              ),
            TextButton(
              key: ValueKey('channel-files-crumb-${crumbs[i].path}'),
              onPressed: i == crumbs.length - 1
                  ? null
                  : () => onSelect(crumbs[i].path),
              child: Text(crumbs[i].label),
            ),
          ],
        ],
      ),
    );
  }
}

enum _EntryAction { open, rename, delete }

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    super.key,
    required this.entry,
    required this.showIndexState,
    required this.canEdit,
    required this.canDelete,
    required this.onTap,
    required this.onOpen,
    required this.onRename,
    required this.onDelete,
  });

  final ChannelFileEntry entry;
  final bool showIndexState;
  final bool canEdit;
  final bool canDelete;
  final VoidCallback onTap;
  final VoidCallback onOpen;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final hasMenu = !entry.folder || canEdit || canDelete;
    return ListTile(
      leading: Icon(entry.folder ? ColmenisIcons.folder : ColmenisIcons.file),
      title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: entry.folder
          ? null
          : Text(
              formatFileSize(entry.size),
              style: context.textTheme.bodySmall,
            ),
      onTap: onTap,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!entry.folder && showIndexState) FileIndexBadge(entry: entry),
          if (hasMenu)
            PopupMenuButton<_EntryAction>(
              key: ValueKey('channel-file-menu-${entry.path}'),
              onSelected: (action) {
                switch (action) {
                  case _EntryAction.open:
                    onOpen();
                  case _EntryAction.rename:
                    onRename();
                  case _EntryAction.delete:
                    onDelete();
                }
              },
              itemBuilder: (_) => [
                if (!entry.folder)
                  PopupMenuItem(
                    value: _EntryAction.open,
                    child: Text(context.l10n.channelFilesDownloadOpen),
                  ),
                if (canEdit)
                  PopupMenuItem(
                    value: _EntryAction.rename,
                    child: Text(context.l10n.channelFilesRenameOrMove),
                  ),
                if (canDelete)
                  PopupMenuItem(
                    value: _EntryAction.delete,
                    child: Text(context.l10n.channelFilesDelete),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// The indexing state of one file, shown when the channel's knowledge is on.
class FileIndexBadge extends StatelessWidget {
  const FileIndexBadge({super.key, required this.entry});

  final ChannelFileEntry entry;

  @override
  Widget build(BuildContext context) {
    final state = entry.indexState;
    if (state == FileIndexState.off) return const SizedBox.shrink();
    final (label, color) = switch (state) {
      FileIndexState.pending => (
        context.l10n.channelFilesIndexPending,
        context.colors.onSurfaceVariant,
      ),
      FileIndexState.indexing => (
        context.l10n.channelFilesIndexIndexing,
        context.colors.primary,
      ),
      FileIndexState.indexed => (
        context.l10n.channelFilesIndexIndexed,
        context.colors.primary,
      ),
      FileIndexState.failed => (
        context.l10n.channelFilesIndexFailed,
        context.colors.error,
      ),
      FileIndexState.tooLarge => (
        context.l10n.channelFilesIndexTooLarge,
        context.colors.error,
      ),
      FileIndexState.unsupported => (
        context.l10n.channelFilesIndexUnsupported,
        context.colors.onSurfaceVariant,
      ),
      FileIndexState.off => ('', context.colors.onSurfaceVariant),
    };
    final reason = entry.indexReason;
    final badge = Container(
      key: ValueKey('channel-file-index-${entry.path}'),
      padding: const EdgeInsets.symmetric(horizontal: Grid.xxs, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(Grid.xxs),
      ),
      child: Text(
        label,
        style: context.textTheme.labelSmall?.copyWith(color: color),
      ),
    );
    return reason == null || reason.isEmpty
        ? badge
        : Tooltip(message: reason, child: badge);
  }
}

Future<String?> _promptText(
  BuildContext context, {
  required String title,
  required String label,
  required String confirmLabel,
  required String? Function(String value) validate,
  String initial = '',
}) => showColmenisDialog<String>(
  context: context,
  builder: (_) => _PromptDialog(
    title: title,
    label: label,
    confirmLabel: confirmLabel,
    validate: validate,
    initial: initial,
  ),
);

class _PromptDialog extends HookWidget {
  const _PromptDialog({
    required this.title,
    required this.label,
    required this.confirmLabel,
    required this.validate,
    required this.initial,
  });

  final String title;
  final String label;
  final String confirmLabel;
  final String? Function(String value) validate;
  final String initial;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController(text: initial);
    final error = useState<String?>(null);

    void submit() {
      final value = controller.text;
      final problem = validate(value);
      if (problem != null) {
        error.value = problem;
        return;
      }
      Navigator.of(context).pop(value);
    }

    return AlertDialog(
      title: Text(title),
      content: TextField(
        key: const ValueKey('channel-files-prompt-field'),
        controller: controller,
        autofocus: true,
        decoration: InputDecoration(labelText: label, errorText: error.value),
        onSubmitted: (_) => submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.channelFilesCancel),
        ),
        FilledButton(
          key: const ValueKey('channel-files-prompt-confirm'),
          onPressed: submit,
          child: Text(confirmLabel),
        ),
      ],
    );
  }
}
