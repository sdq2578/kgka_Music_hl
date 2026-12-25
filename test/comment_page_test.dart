import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/comment_models.dart';
import 'package:kgka_music_hl/services/comment_sort.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:kgka_music_hl/ui/pages/comment_page.dart';

MusicCommentItem comment(int id, int likes, String? time) => MusicCommentItem(
  id: id,
  content: '评论-$id',
  userName: '测试用户',
  addtime: time,
  like: CommentLikeInfo(count: likes),
);

final sample = [
  comment(1, 9, '2024-03-04 12:00:00'),
  comment(2, 23, '2026-10-12 12:00:00'),
  comment(3, 9, '2025-01-01 12:00:00'),
];

class CommentApi extends MusicApi {
  CommentApi(super.client);
  final requests = <int>[];
  late Future<MusicCommentResponse> Function(int) load;

  @override
  Future<MusicCommentResponse> musicComments(
    String mixsongid, {
    int page = 1,
    int pageSize = 30,
  }) {
    requests.add(page);
    return load(page);
  }
}

Future<CommentApi> mountComments(
  WidgetTester tester,
  Future<MusicCommentResponse> Function(int) load,
) async {
  await tester.binding.setSurfaceSize(const Size(393, 852));
  final client = ApiClient();
  final api = CommentApi(client)..load = load;
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    client.close();
    await tester.binding.setSurfaceSize(null);
  });
  await tester.pumpWidget(
    MaterialApp(
      home: CommentPage(api: api, mixsongid: 'test-song'),
    ),
  );
  await tester.pump();
  return api;
}

List<String> displayedComments(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((text) => text.data ?? '')
    .where((text) => text.startsWith('评论-'))
    .toList();

Future<void> selectSort(WidgetTester tester, String label) async {
  await tester.tap(find.widgetWithText(ChoiceChip, label));
  await tester.pumpAndSettle();
}

void main() {
  test(
    'sorts likes and dates without changing server order, including ties and unknown dates',
    () {
      final input = [
        ...sample,
        comment(4, 2, '无法解析的时间'),
        const MusicCommentItem(id: 5, like: CommentLikeInfo(likenum: 30)),
      ];
      List<int> ids(CommentSort sort) =>
          sortLoadedComments(input, sort).map((c) => c.id).toList();
      expect(ids(CommentSort.likes), [5, 2, 1, 3, 4]);
      expect(ids(CommentSort.newest), [2, 3, 1, 4, 5]);
      expect(ids(CommentSort.oldest), [1, 3, 2, 4, 5]);
      expect(ids(CommentSort.recommended), [1, 2, 3, 4, 5]);
      expect(input.map((c) => c.id), [1, 2, 3, 4, 5]);
      expect(commentLikeCount(const MusicCommentItem(id: 6)), 0);
    },
  );

  test(
    'API requests Kugou song comments and rejects business failures',
    () async {
      var fail = false;
      final client = ApiClient(
        client: MockClient((request) async {
          expect(request.url.path, '/comment/music');
          expect(request.url.queryParameters, {
            'mixsongid': 'song',
            'page': '2',
            'pagesize': '5',
          });
          return http.Response(
            jsonEncode(
              fail
                  ? {'status': 0, 'err_code': 1}
                  : {
                      'status': 1,
                      'count': 1,
                      'list': [
                        {
                          'id': 1,
                          'addtime': '2026-10-12 12:00:00',
                          'like': {'count': '12', 'likenum': 12},
                        },
                      ],
                    },
            ),
            200,
          );
        }),
      );
      addTearDown(client.close);
      final api = MusicApi(client);
      final response = await api.musicComments('song', page: 2, pageSize: 5);
      expect(response.list!.single.like!.count, 12);
      fail = true;
      await expectLater(
        api.musicComments('song', page: 2, pageSize: 5),
        throwsA(isA<ApiException>()),
      );
    },
  );

  testWidgets(
    'shows source and scope and switches loaded comment ordering without extra requests',
    (tester) async {
      final api = await mountComments(
        tester,
        (_) async => MusicCommentResponse(list: sample, count: 3, maxPage: 1),
      );
      expect(find.text('来源：酷狗音乐 · 已加载 3 条 / 共 3 条'), findsOneWidget);
      expect(displayedComments(tester), ['评论-1', '评论-2', '评论-3']);
      await selectSort(tester, '点赞数');
      expect(displayedComments(tester), ['评论-2', '评论-1', '评论-3']);
      expect(find.text('仅对已加载的评论排序，加载更多可扩大范围'), findsOneWidget);
      await selectSort(tester, '最新');
      expect(displayedComments(tester), ['评论-2', '评论-3', '评论-1']);
      await selectSort(tester, '最早');
      expect(displayedComments(tester), ['评论-1', '评论-3', '评论-2']);
      await selectSort(tester, '默认');
      expect(displayedComments(tester), ['评论-1', '评论-2', '评论-3']);
      expect(api.requests, [1]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual pagination deduplicates and sorts new comments with previous pages',
    (tester) async {
      final api = await mountComments(
        tester,
        (page) async => MusicCommentResponse(
          list: page == 1
              ? sample
              : [sample[1], comment(4, 80, '2026-10-12 13:00:00')],
          count: 4,
          maxPage: 2,
        ),
      );
      await selectSort(tester, '点赞数');
      final more = find.text('加载更多并排序');
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('来源：酷狗音乐 · 已加载 4 条 / 共 4 条'), findsOneWidget);
      expect(displayedComments(tester).first, '评论-4');
      expect(find.text('评论-2'), findsOneWidget);
      expect(api.requests, [1, 2]);
      expect(find.text('加载更多并排序'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('load more errors retain comments and offer a retry', (
    tester,
  ) async {
    var failed = false;
    final api = await mountComments(tester, (page) async {
      if (page == 2 && !failed) {
        failed = true;
        throw Exception('网络中断');
      }
      return MusicCommentResponse(
        list: page == 1 ? sample : [comment(4, 80, null)],
        count: 4,
        maxPage: 2,
      );
    });
    await selectSort(tester, '点赞数');
    await tester.ensureVisible(find.text('加载更多并排序'));
    await tester.tap(find.text('加载更多并排序'));
    await tester.pumpAndSettle();
    expect(find.text('更多评论加载失败'), findsOneWidget);
    expect(find.text('评论-2'), findsOneWidget);
    await tester.tap(find.text('重试加载更多'));
    await tester.pumpAndSettle();
    expect(api.requests, [1, 2, 2]);
    expect(displayedComments(tester).first, '评论-4');
  });

  testWidgets('refresh discards a late pagination response', (tester) async {
    final pending = Completer<MusicCommentResponse>();
    var firstPages = 0;
    await mountComments(tester, (page) async {
      if (page == 2) return pending.future;
      firstPages++;
      return MusicCommentResponse(
        list: firstPages == 1 ? sample : [comment(5, 100, null)],
        count: firstPages == 1 ? 4 : 1,
        maxPage: 2,
      );
    });
    await selectSort(tester, '最新');
    await tester.ensureVisible(find.text('加载更多并排序'));
    await tester.tap(find.text('加载更多并排序'));
    await tester.pump();
    await tester.tap(find.byTooltip('刷新评论'));
    await tester.pumpAndSettle();
    pending.complete(
      MusicCommentResponse(list: [comment(4, 80, null)], count: 4, maxPage: 2),
    );
    await tester.pumpAndSettle();
    expect(displayedComments(tester), ['评论-5']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switches between Kugou default, Kugou hot, and NetEase hot feeds', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    final client = ApiClient();
    final api = CommentApi(client)
      ..load = (_) async => MusicCommentResponse(list: sample, count: 3, maxPage: 1);
    final kugouHot = _FakeCommentService('酷狗热评-1', 999);
    final neteaseHot = _FakeCommentService('网易热评-1', 888);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      client.close();
      await tester.binding.setSurfaceSize(null);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: CommentPage(
          api: api,
          mixsongid: 'test-song',
          song: const Song(
            id: '12345',
            hash: 'ne_12345',
            title: 'NE',
            artist: 'Artist',
            duration: Duration(minutes: 3),
            source: SongSource.netease,
          ),
          kugouHotService: kugouHot,
          neteaseCommentService: neteaseHot,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(displayedComments(tester), ['评论-1', '评论-2', '评论-3']);

    await tester.tap(find.widgetWithText(ChoiceChip, '酷狗热门'));
    await tester.pumpAndSettle();
    expect(find.textContaining('来源：酷狗热门评论'), findsOneWidget);
    expect(find.text('酷狗热评-1'), findsOneWidget);
    expect(find.text('999'), findsOneWidget);

    await tester.tap(find.widgetWithText(ChoiceChip, '网易云热门'));
    await tester.pumpAndSettle();
    expect(find.textContaining('来源：网易云热门评论'), findsOneWidget);
    expect(find.text('网易热评-1'), findsOneWidget);
    expect(find.text('888'), findsOneWidget);
  });
}

class _FakeCommentService implements MusicCommentService {
  _FakeCommentService(this.content, this.likes);
  final String content;
  final int likes;

  @override
  List<CommentTab> get tabs => const [CommentTab(CommentKind.hot, '热门')];

  @override
  Future<CommentPageData> fetchComments({
    required Song song,
    required CommentKind kind,
    required int page,
    required int pageSize,
  }) async => CommentPageData(
    comments: [
      CommentItem(
        id: '100',
        content: content,
        userName: '热评用户',
        likedCount: likes,
        time: '2026-12-01 10:00:00',
      ),
    ],
    total: 1,
    page: page,
    pageSize: pageSize,
  );

  @override
  Future<List<CommentItem>> fetchReplies({
    required Song song,
    required CommentItem comment,
    required int page,
    required int pageSize,
  }) async => const [];

  @override
  void dispose() {}
}
