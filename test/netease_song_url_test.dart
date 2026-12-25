import 'package:flutter_test/flutter_test.dart';
import 'package:kgka_music_hl/core/api_client.dart';
import 'package:kgka_music_hl/models/music_models.dart';
import 'package:kgka_music_hl/services/music_api.dart';

class _FakeApiClient extends Fake implements ApiClient {
  _FakeApiClient(this.handler);
  final dynamic Function(Uri uri) handler;
  Uri? lastUri;

  @override
  Future<dynamic> getRaw(Uri uri) async {
    lastUri = uri;
    return handler(uri);
  }
}

Song _neteaseSong({String id = '12345', String hash = 'ne_12345'}) => Song(
  id: id,
  hash: hash,
  title: 'NE Song',
  artist: 'Artist',
  duration: const Duration(minutes: 4),
  source: SongSource.netease,
);

void main() {
  test('returns direct url for full free track and maps bitrate hint', () async {
    final client = _FakeApiClient(
      (_) => {
        'data': [
          {'url': 'https://m7.music.126.net/full.mp3', 'freeTrialInfo': null},
        ],
      },
    );
    final api = MusicApi(client);
    final result = await api.neteaseSongUrl(
      _neteaseSong(),
      quality: AudioQuality.high,
    );
    expect(result?.url, 'https://m7.music.126.net/full.mp3');
    expect(result?.hash, 'ne_12345');
    expect(client.lastUri?.path, '/song/url');
    expect(client.lastUri?.queryParameters['id'], '12345');
    expect(client.lastUri?.queryParameters['br'], '320000');
  });

  test('rejects trial clips and empty urls', () async {
    final trialClient = _FakeApiClient(
      (_) => [
        {
          'url': 'https://m7.music.126.net/trial.mp3',
          'freeTrialInfo': {'start': 0, 'end': 30},
        },
      ],
    );
    final trialApi = MusicApi(trialClient);
    expect(await trialApi.neteaseSongUrl(_neteaseSong()), isNull);

    final emptyClient = _FakeApiClient(
      (_) => [
        {'url': null},
      ],
    );
    final emptyApi = MusicApi(emptyClient);
    expect(await emptyApi.neteaseSongUrl(_neteaseSong()), isNull);
  });

  test('falls back to stripping ne_ prefix and swallows network errors', () async {
    final client = _FakeApiClient(
      (_) => [
        {'url': 'https://m7.music.126.net/ok.mp3'},
      ],
    );
    final api = MusicApi(client);
    final res = await api.neteaseSongUrl(_neteaseSong(id: 'ne_999', hash: 'ne_999'));
    expect(res?.url, 'https://m7.music.126.net/ok.mp3');
    expect(client.lastUri?.queryParameters['id'], '999');

    final failingClient = _FakeApiClient((_) => throw Exception('offline'));
    final failingApi = MusicApi(failingClient);
    expect(await failingApi.neteaseSongUrl(_neteaseSong()), isNull);
  });
}
