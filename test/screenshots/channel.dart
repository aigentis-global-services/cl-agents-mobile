import 'dart:async';

import 'package:colmenis/features/channel_files/channel_file_models.dart';
import 'package:colmenis/features/channel_files/channel_files_api.dart';
import 'package:colmenis/features/channel_files/channel_files_page.dart';
import 'package:colmenis/features/channels/add_members_sheet.dart';
import 'package:colmenis/features/channels/channel.dart';
import 'package:colmenis/features/channels/channel_actions_sheet.dart';
import 'package:colmenis/features/channels/channel_detail_page.dart';
import 'package:colmenis/features/channels/channel_management_provider.dart';
import 'package:colmenis/features/channels/manage_channel_sheet.dart';
import 'package:colmenis/features/channels/members_sheet.dart';
import 'package:colmenis/features/channels/thread_detail_page.dart';
import 'package:colmenis/features/channels/thread_replies_provider.dart';
import 'package:colmenis/features/channels/timeline_message.dart';
import 'package:colmenis/shared/emoji/emoji_picker.dart';
import 'package:colmenis/shared/l10n/l10n.dart';
import 'package:colmenis/shared/relay/relay.dart';
import 'package:colmenis/shared/reminders/remind_me_later_sheet.dart';
import 'package:colmenis/shared/reminders/reminder_service.dart';
import 'package:colmenis/shared/widgets/modal_presentation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../features/channel_files/channel_files_fakes.dart';
import 'support/harness.dart';
import 'support/world.dart';

Future<Shot> _chat(
  Variant variant,
  Channel channel, {
  List<NostrEvent> messages = const [],
  AsyncValue<List<NostrEvent>>? value,
  List<String> typing = const [],
  Widget? home,
  Future<void> Function(WidgetTester tester)? act,
}) async => Shot(
  overrides: [
    ...await world(variant),
    ...conversation(
      channel,
      messages: messages,
      value: value,
      summaries: channel.id == generalId ? generalSummaries() : const {},
      typing: typing,
    ),
  ],
  home: home ?? pushed(ChannelDetailPage(channel: channel)),
  act: act,
);

/// #general with [open] run on top of it, for sheets.
Future<Shot> _sheet(
  Variant variant,
  void Function(BuildContext context, WidgetRef ref) open, {
  Future<void> Function(WidgetTester tester)? act,
}) => _chat(
  variant,
  general,
  messages: generalMessages(),
  home: Opener(
    open: open,
    child: ChannelDetailPage(channel: general),
  ),
  act: act,
);

Finder get _agentMessage => find.byKey(ValueKey('message-row-${eventId(4)}'));

List<NostrEvent> _directMessages(String other, List<String> lines) => [
  for (final (index, line) in lines.indexed)
    message(
      300 + index,
      index.isEven ? me : other,
      line,
      channelId: other == nizz ? nizzDmId : dmId,
      minutesAgo: 30 - index * 4,
    ),
];

void main() {
  setUpAll(setUpScreenshots);

  screen(
    'chat',
    area: 'chat',
    english: true,
    build: (variant) => _chat(variant, general, messages: generalMessages()),
  );
  screen(
    'chat-agent-typing',
    area: 'chat',
    build: (variant) =>
        _chat(variant, general, messages: generalMessages(), typing: [nizz]),
  );
  screen(
    'chat-shared-channel',
    area: 'chat',
    build: (variant) => _chat(
      variant,
      keyAccounts,
      messages: [
        message(
          400,
          carlos,
          'Compartimos este canal con el equipo de Operaciones.',
          channelId: privateId,
          minutesAgo: 20,
        ),
      ],
    ),
  );
  screen('chat-empty', area: 'chat', build: (variant) => _chat(variant, sales));
  screen(
    'chat-loading',
    area: 'chat',
    build: (variant) => _chat(variant, general, value: const AsyncLoading()),
  );
  screen(
    'chat-error',
    area: 'chat',
    build: (variant) => _chat(
      variant,
      general,
      value: AsyncError('Connection failed', StackTrace.empty),
    ),
  );
  screen(
    'dm',
    area: 'dm',
    build: (variant) => _chat(
      variant,
      directMessage,
      messages: _directMessages(carlos, [
        '¿Tienes cinco minutos para revisar el contrato?',
        'Sí, dame diez y te marco.',
        'Perfecto, gracias.',
      ]),
    ),
  );
  screen(
    'dm-agent',
    area: 'dm',
    english: true,
    build: (variant) => _chat(
      variant,
      nizzMessage,
      messages: _directMessages(nizz, [
        'Prepara un resumen de la cuenta Grupo Norte.',
        'Grupo Norte renovó esta semana. Tiene dos pendientes: la factura '
            'de marzo y la capacitación del equipo nuevo.',
        'Agenda la capacitación para el viernes.',
      ]),
    ),
  );
  screen(
    'thread',
    area: 'threads',
    english: true,
    build: (variant) async {
      final root = generalMessages()[3];
      final replies = [
        message(
          500,
          me,
          'Sí, prepara el borrador de la cotización.',
          channelId: generalId,
          minutesAgo: 30,
          replyTo: root.id,
        ),
        message(
          501,
          nizz,
          'Listo. Lo dejé en los archivos del canal.',
          channelId: generalId,
          minutesAgo: 10,
          replyTo: root.id,
        ),
      ];
      final timeline = formatTimeline([root, ...replies]);
      return Shot(
        overrides: [
          ...await world(variant),
          ...conversation(general, messages: [root, ...replies]),
          threadRepliesProvider(
            ThreadRepliesArgs(channelId: generalId, rootId: root.id),
          ).overrideWith((ref) async => replies),
        ],
        home: pushed(
          ThreadDetailPage(
            threadHead: timeline.first,
            allMessages: timeline,
            channelId: generalId,
            currentPubkey: me,
            isMember: true,
            isArchived: false,
          ),
        ),
      );
    },
  );
  screen(
    'message-actions',
    area: 'chat',
    build: (variant) => _chat(
      variant,
      general,
      messages: generalMessages(),
      act: (tester) => tester.longPress(_agentMessage),
    ),
  );
  screen(
    'emoji-picker',
    area: 'chat',
    build: (variant) => _sheet(
      variant,
      (context, _) => showEmojiPicker(context: context, onSelect: (_) {}),
      act: (tester) async {
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      },
    ),
  );
  screen(
    'remind-me-later-sheet',
    area: 'chat',
    build: (variant) => _sheet(
      variant,
      (context, ref) => showRemindMeLaterSheet(
        context: context,
        ref: ref,
        target: ReminderTarget(
          eventId: eventId(4),
          channelId: generalId,
          preview: 'Estos son los pendientes',
          authorPubkey: nizz,
        ),
      ),
    ),
  );
  screen(
    'channel-details',
    area: 'channel',
    english: true,
    build: (variant) => _sheet(
      variant,
      (context, _) => showChannelDetailsPage(
        context: context,
        channel: general,
        currentPubkey: me,
        onMemberTap: (_, _) {},
      ),
    ),
  );
  screen(
    'channel-actions-sheet',
    area: 'channel',
    build: (variant) => _sheet(
      variant,
      (context, _) => showChannelActionsSheet(
        context: context,
        channel: general,
        isUnread: false,
      ),
    ),
  );
  screen(
    'leave-channel-dialog',
    area: 'channel',
    build: (variant) => _sheet(
      variant,
      (context, _) => showChannelActionsSheet(
        context: context,
        channel: general,
        isUnread: false,
      ),
      act: (tester) async {
        final leave = find.text(variant.l10n.channelsLeaveChannel);
        await tester.ensureVisible(leave);
        await tester.tap(leave);
      },
    ),
  );
  screen(
    'manage-channel-sheet',
    area: 'channel',
    build: (variant) => _sheet(
      variant,
      (context, _) => showManageChannelSheet(
        context: context,
        channel: general,
        canEditDetails: true,
      ),
      act: unfocus,
    ),
  );
  screen(
    'members-sheet',
    area: 'channel',
    build: (variant) => _sheet(
      variant,
      (context, _) => unawaited(
        showColmenisModalBottomSheet<void>(
          context: context,
          title: context.l10n.channelsMembersTitle,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => MembersSheet(channel: general, currentPubkey: me),
        ),
      ),
    ),
  );
  screen(
    'add-members-sheet',
    area: 'channel',
    build: (variant) => _sheet(
      variant,
      (context, _) => showAddChannelMembersSheet(
        context: context,
        channelId: generalId,
        existingPubkeys: {me},
      ),
    ),
  );
  for (final (id, entries) in [
    ('channel-files', _files),
    ('channel-files-empty', const <ChannelFileEntry>[]),
  ]) {
    screen(
      id,
      area: 'channel',
      build: (variant) async => Shot(
        overrides: [
          ...await world(variant, relay: FakeFilesRelaySession.new),
          channelFilesApiProvider.overrideWithValue(
            FakeChannelFilesApi(entries: entries),
          ),
          channelFilesSupportedProvider.overrideWith((ref) async => true),
          channelMembersProvider(
            generalId,
          ).overrideWith((ref) async => members()),
        ],
        home: pushed(ChannelFilesPage(channel: general)),
      ),
    );
  }
}

const _files = [
  ChannelFileEntry(path: '/Cotizaciones', name: 'Cotizaciones', folder: true),
  ChannelFileEntry(path: '/Contratos', name: 'Contratos', folder: true),
  ChannelFileEntry(
    path: '/Lista de precios 2026.pdf',
    name: 'Lista de precios 2026.pdf',
    size: 482133,
  ),
  ChannelFileEntry(
    path: '/Plan comercial Q1.docx',
    name: 'Plan comercial Q1.docx',
    size: 96211,
  ),
];
