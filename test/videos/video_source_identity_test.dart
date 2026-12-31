import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:iroru/src/services/local_history_database.dart';
import 'package:iroru/src/videos/video_library.dart';
import 'package:iroru/src/videos/video_models.dart';
import 'package:iroru/src/videos/video_source_client.dart';
import 'package:iroru/src/videos/ui/video_details_screen.dart';

import 'local_history_database_fake.dart';

class _Catalog extends Fake implements VideoSourceClient {
  @override
  String get sourceKey => 'jable';

  final queries = <String>[];
  final pages = <String>[];
  bool initialized = false;

  @override
  Future<void> initialize() async => initialized = true;

  @override
  Future<VideoCatalogPage> search(String query) async {
    expect(initialized, isTrue);
    queries.add(query);
    return const VideoCatalogPage(
      title: 'Results',
      url: 'first',
      videos: [
        VideoItem(id: 'abc-123', title: 'Different source', pageUrl: ''),
        VideoItem(
          sourceKey: 'jable',
          id: 'abc-1234',
          title: 'Different number',
          pageUrl: '',
        ),
      ],
      nextUrl: 'second',
    );
  }

  @override
  Future<VideoCatalogPage> browse(
    String url, {
    CancelToken? cancelToken,
    void Function(VideoCatalogPage)? onParsed,
  }) async {
    pages.add(url);
    return const VideoCatalogPage(
      title: 'Results',
      url: 'second',
      videos: [
        VideoItem(
          sourceKey: 'jable',
          id: 'entry',
          title: 'ABC_123 Subtitle',
          pageUrl: 'https://jable.tv/videos/entry/',
        ),
      ],
      nextUrl: 'second',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('local stars use catalog numbers and preserve source storage keys', () {
    VideoItem video(String id, {String title = '', String source = 'missav'}) =>
        VideoItem(id: id, sourceKey: source, title: title, pageUrl: '');
    final missav = video('abc-123-uncensored-leak');
    final jable = video('entry', source: 'jable', title: 'ABC_123 Title');
    expect(missav.localFavoriteId, jable.localFavoriteId);
    expect(missav.localFavoriteId, video('abc123').localFavoriteId);
    expect(missav.storageKey, 'abc-123-uncensored-leak');
    expect(jable.storageKey, 'jable:entry');
    for (final other in ['xyz-123', 'abc-0123', 'abc-123-2', 'abc-1234']) {
      expect(video(other).localFavoriteId, isNot(jable.localFavoriteId));
    }
    expect(
      video('010123_001').localFavoriteId,
      isNot(video('010123-001', source: 'jable').localFavoriteId),
    );
    expect(video('entry').localFavoriteId, 'entry');
    expect(video('entry', source: 'jable').localFavoriteId, 'jable:entry');
  });

  test(
    'source lookup requires the exact number on the target catalog',
    () async {
      final catalog = _Catalog();
      const video = VideoItem(
        id: 'abc-123-chinese-subtitle',
        title: '',
        pageUrl: '',
      );
      final match = await catalog.findVideoByCatalogNumber(video);
      expect(catalog.queries, ['ABC-123']);
      expect(catalog.pages, ['second']);
      expect(match?.id, 'entry');
      expect(match?.sourceKey, 'jable');
      expect(match?.pageUrl, 'https://jable.tv/videos/entry/');
    },
  );

  test(
    'source lookup skips missing numbers and stops on repeats or exit',
    () async {
      final catalog = _Catalog();
      const unknown = VideoItem(id: 'entry', title: '', pageUrl: '');
      const absent = VideoItem(id: 'abc-999', title: '', pageUrl: '');
      expect(await catalog.findVideoByCatalogNumber(unknown), isNull);
      expect(catalog.initialized, isFalse);
      expect(await catalog.findVideoByCatalogNumber(absent), isNull);
      expect(catalog.pages, ['second']);
      expect(
        await catalog.findVideoByCatalogNumber(
          absent,
          isCurrent: () => catalog.queries.length < 2,
        ),
        isNull,
      );
      expect(catalog.queries, ['ABC-999', 'ABC-999']);
      expect(catalog.pages, ['second']);
    },
  );

  test(
    'old video JSON defaults to MissAV and keeps its existing storage key',
    () {
      final video = VideoItem.fromJson({
        'id': 'shared-native-id',
        'title': 'Legacy video',
        'pageUrl': 'https://missav.ai/video/shared-native-id',
      });

      expect(video.sourceKey, 'missav');
      expect(video.storageKey, 'shared-native-id');
    },
  );

  test(
    'player verification falls back to the video page for either source',
    () {
      for (final video in [
        const VideoItem(
          id: 'missav-id',
          title: 'MissAV video',
          pageUrl: 'https://missav.ai/cn/video',
        ),
        const VideoItem(
          id: 'jable-id',
          sourceKey: 'jable',
          title: 'Jable video',
          pageUrl: 'https://jable.tv/videos/jable-id/',
        ),
      ]) {
        final verification = videoVerificationFor(video, null);

        expect(verification.sourceUrl, video.pageUrl);
        expect(verification.sourceKey, video.sourceKey);
      }
    },
  );

  test(
    'same native id has separate source storage and playback positions',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final historyDatabase = FakeLocalHistoryDatabase();
      final library = VideoLibrary(
        preferences: preferences,
        historyDatabase: historyDatabase,
      );
      await library.initialize();
      final missav = VideoItem.fromJson({
        'id': 'shared-native-id',
        'title': 'MissAV video',
        'pageUrl': 'https://missav.ai/video/shared-native-id',
      });
      final jable = VideoItem.fromJson({
        'id': 'shared-native-id',
        'sourceKey': 'jable',
        'title': 'Jable video',
        'pageUrl': 'https://jable.tv/videos/shared-native-id/',
      });

      await library.savePosition(
        missav.storageKey,
        const Duration(seconds: 11),
        details: const {'title': 'MissAV video'},
      );
      await library.savePosition(
        jable.storageKey,
        const Duration(seconds: 23),
        details: const {'title': 'Jable video'},
      );

      expect(missav.storageKey, 'shared-native-id');
      expect(jable.storageKey, 'jable:shared-native-id');
      expect(
        library.positionFor(missav.storageKey),
        const Duration(seconds: 11),
      );
      expect(
        library.positionFor(jable.storageKey),
        const Duration(seconds: 23),
      );
      expect(
        historyDatabase
            .entry(LocalHistoryType.video, missav.storageKey)
            ?.position,
        11000,
      );
      expect(
        historyDatabase
            .entry(LocalHistoryType.video, jable.storageKey)
            ?.position,
        23000,
      );
      expect(preferences.getString('video_resume_positions_v1'), isNull);
      library.dispose();
    },
  );
}
