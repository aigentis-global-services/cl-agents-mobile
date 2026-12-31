import 'package:colmenis/features/channels/channel_detail_page.dart';
import 'package:colmenis/features/forum/forum_models.dart';
import 'package:colmenis/features/forum/forum_provider.dart';
import 'package:colmenis/features/forum/forum_thread_page.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';
import 'support/world.dart';

ForumPost _post(int index, String pubkey, String content, int replies) =>
    ForumPost(
      eventId: eventId(index),
      pubkey: pubkey,
      content: content,
      kind: 45001,
      createdAt: now() - (index - 599) * 5400,
      channelId: forumId,
      tags: const [
        ['h', forumId],
      ],
      threadSummary: ForumThreadSummary(
        replyCount: replies,
        descendantCount: replies,
        lastReplyAt: now() - 600,
        participants: [carlos, nizz],
      ),
    );

List<ForumPost> get _posts => [
  _post(
    600,
    lucia,
    '**Propuesta para Distribuidora Sol**\n\nPlan anual con soporte '
    'prioritario. ¿Comentarios antes del viernes?',
    3,
  ),
  _post(
    601,
    diego,
    'Cambios al descuento por volumen para el segundo trimestre.',
    1,
  ),
];

Future<Shot> _list(Variant variant, List<ForumPost> posts) async => Shot(
  overrides: [
    ...await world(variant),
    ...conversation(forum),
    forumPostsProvider(
      forumId,
    ).overrideWith((ref) async => ForumPostsResponse(posts: posts)),
  ],
  home: pushed(ChannelDetailPage(channel: forum)),
);

void main() {
  setUpAll(setUpScreenshots);

  screen('forum', area: 'forums', build: (variant) => _list(variant, _posts));
  screen(
    'forum-empty',
    area: 'forums',
    build: (variant) => _list(variant, const []),
  );
  screen(
    'forum-thread',
    area: 'forums',
    build: (variant) async => Shot(
      overrides: [
        ...await world(variant),
        ...conversation(forum),
        forumThreadProvider((
          channelId: forumId,
          eventId: eventId(600),
        )).overrideWith(
          (ref) async => ForumThreadResponse(
            post: _posts.first,
            totalReplies: 2,
            replies: [
              for (final (index, pubkey, content) in [
                (610, carlos, 'Me parece bien. Agregaría la capacitación.'),
                (611, nizz, 'Actualicé el documento con la capacitación.'),
              ])
                ThreadReply(
                  eventId: eventId(index),
                  pubkey: pubkey,
                  content: content,
                  kind: 45003,
                  createdAt: now() - 900,
                  channelId: forumId,
                  tags: const [
                    ['h', forumId],
                  ],
                  parentEventId: eventId(600),
                  rootEventId: eventId(600),
                  depth: 1,
                ),
            ],
          ),
        ),
      ],
      home: pushed(
        ForumThreadPage(
          channelId: forumId,
          postEventId: eventId(600),
          currentPubkey: me,
          isMember: true,
          isArchived: false,
        ),
      ),
    ),
  );
}
