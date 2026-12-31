import 'package:flutter_test/flutter_test.dart';
import 'package:iroru/src/comics/comic_http.dart';
import 'package:iroru/src/comics/sources/eh_source.dart';
import 'package:iroru/src/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DetailHttp extends ComicHttp {
  _DetailHttp(this.body, {this.loggedIn = true}) : super('ehentai');
  final String body;
  final bool loggedIn;

  @override
  bool get hasSession => loggedIn;

  @override
  Future<String> text(
    String url, {
    Map<String, dynamic>? query,
    Map<String, dynamic>? headers,
  }) async => body;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService.initCritical(
      preferences: await SharedPreferences.getInstance(),
    );
  });

  for (final loggedIn in [false, true]) {
    test(
      'missing favorite control leaves source status unknown (logged in: $loggedIn)',
      () async {
        final http = _DetailHttp('<h1 id="gn">Book</h1>', loggedIn: loggedIn);
        addTearDown(http.dispose);
        final comic = await EhSource(http).details('42/token');
        expect(comic.extra.containsKey('isFavorite'), isFalse);
      },
    );
  }

  for (final text in ['Add to Favorites', 'Favorites 1']) {
    test('signed in favorite control reports its status: $text', () async {
      final http = _DetailHttp('<a id="favoritelink">$text</a>');
      addTearDown(http.dispose);
      final comic = await EhSource(http).details('42/token');
      expect(comic.extra['isFavorite'], text != 'Add to Favorites');
    });
  }

  test(
    'signed out favorite control does not claim an account favorite',
    () async {
      final http = _DetailHttp(
        '<a id="favoritelink">Favorites 1</a>',
        loggedIn: false,
      );
      addTearDown(http.dispose);
      final comic = await EhSource(http).details('42/token');
      expect(comic.extra.containsKey('isFavorite'), isFalse);
    },
  );
}
