import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kgka_music_hl/controllers/home_feed_controller.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/services/cache_service.dart';
import 'package:kgka_music_hl/services/music_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object> song(int id) => {
  'hash': 'hash$id',
  'songid': id,
  'songname': 'song$id',
};
http.Response response(List<Map<String, Object>> songs) => http.Response(
  jsonEncode({'status': 1, 'song_list': songs}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'FM collects twelve distinct songs and sends playback feedback only once',
    () async {
      final requests = <http.Request>[];
      final client = ApiClient(
        client: MockClient((request) async {
          final index = requests.length;
          requests.add(request);
          // Overlap between responses must not appear twice in the queue.
          return response(List.generate(5, (i) => song(index * 4 + i)));
        }),
      );
      addTearDown(client.close);
      final songs = await MusicApi(client).personalFm(
        hash: 'playing',
        songId: '123',
        playtime: 30,
        isOverplay: true,
      );
      expect(songs, hasLength(12));
      expect(songs.map((s) => s.hash).toSet(), hasLength(12));
      expect(songs.last.hash, 'hash11');
      expect(requests, hasLength(3));
      expect(requests.first.url.queryParameters['hash'], 'playing');
      expect(requests.first.url.queryParameters['playtime'], '30');
      for (final request in requests.skip(1)) {
        expect(request.url.queryParameters, {
          'mode': 'normal',
          'songPoolId': '0',
        });
      }
    },
  );

  test(
    'FM stops bounded refills when upstream keeps returning the same five',
    () async {
      var calls = 0;
      final client = ApiClient(
        client: MockClient((_) async {
          calls++;
          return response(List.generate(5, song));
        }),
      );
      addTearDown(client.close);
      expect(await MusicApi(client).personalFm(), hasLength(5));
      expect(calls, 6);
    },
  );

  test(
    'FM keeps a usable partial batch but surfaces a failure of the first request',
    () async {
      var calls = 0;
      final client = ApiClient(
        client: MockClient((_) async {
          if (calls++ == 0) return response(List.generate(5, song));
          return http.Response('{"status":0,"error_code":401}', 200);
        }),
      );
      addTearDown(client.close);
      final api = MusicApi(client);
      expect(await api.personalFm(), hasLength(5));
      expect(calls, 2);
      await expectLater(api.personalFm(), throwsA(isA<ApiException>()));
    },
  );

  test('FM does not continue collecting across an account switch', () async {
    var calls = 0;
    late ApiClient client;
    client = ApiClient(
      client: MockClient((_) async {
        if (++calls == 2) client.sessionGeneration++;
        return response(List.generate(5, (i) => song(calls * 5 + i)));
      }),
    );
    addTearDown(client.close);
    await expectLater(
      MusicApi(client).personalFm(),
      throwsA(isA<ApiException>()),
    );
    expect(calls, 2);
  });

  test(
    'normal home refresh requests all six recommendation cards and replaces cached songs',
    () async {
      var revision = 0;
      final cardRequests = <String>[];
      final client = ApiClient(
        client: MockClient((request) async {
          if (request.url.path == '/top/card') {
            final cardId = request.url.queryParameters['card_id']!;
            cardRequests.add(cardId);
            return response([song(revision * 10 + int.parse(cardId))]);
          }
          return response([]);
        }),
      );
      final feed = HomeFeedController(MusicApi(client), CacheService());
      addTearDown(client.close);
      addTearDown(feed.dispose);
      await feed.setAccount(null);
      expect(cardRequests, unorderedEquals(['1', '2', '3', '4', '5', '6']));
      final first = feed.payload['recommendedSongCards'] as List;
      expect(first, hasLength(6));
      expect(first.first['songs'].first['hash'], 'hash1');
      revision++;
      await feed.refresh();
      expect(cardRequests, hasLength(12));
      final updated = feed.payload['recommendedSongCards'] as List;
      expect(updated.first['songs'].first['hash'], 'hash11');
      expect(feed.states[HomeModule.recommendedSongCards]!.failed, isFalse);
    },
  );
}
