enum VideoLinkKind {
  navigation,
  category,
  actor,
  tag,
  studio,
  playlist,
  collection,
  video,
  other,
}

enum VideoSearchFilterKind { genre, actor, studio, series }

String? stableVideoHistoryUrl(String? value) {
  final uri = Uri.tryParse(value?.trim() ?? '');
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return null;
  }
  return Uri(
    scheme: uri.scheme,
    host: uri.host,
    port: uri.hasPort ? uri.port : null,
    path: uri.path,
  ).toString();
}

class VideoItem {
  const VideoItem({
    required this.id,
    required this.title,
    required this.pageUrl,
    this.sourceKey = 'missav',
    this.cover = '',
    this.durationSeconds,
    this.releaseDate,
    this.actors = const [],
    this.tags = const [],
    this.makers = const [],
    this.labels = const [],
    this.series = const [],
    this.directors = const [],
    this.hasSubtitles = false,
    this.isUncensored = false,
  });

  final String id;
  final String sourceKey;
  final String title;
  final String pageUrl;
  final String cover;
  final int? durationSeconds;
  final String? releaseDate;
  final List<VideoLink> actors;
  final List<VideoLink> tags;
  final List<String> makers;
  final List<String> labels;
  final List<String> series;
  final List<String> directors;
  final bool hasSubtitles;
  final bool isUncensored;

  String get storageKey => sourceKey == 'missav' ? id : '$sourceKey:$id';

  static final _catalogNumberPattern = RegExp(
    r'^(?:[a-z0-9]+(?:-ppv)?[-_]\d+(?:[-_]\d+)?|[a-z]+\d{3,})(?=$|[-_\s])',
    caseSensitive: false,
  );

  static String? catalogNumberFromText(String value) {
    final match = _catalogNumberPattern.firstMatch(value.trim());
    return match?.group(0)?.toUpperCase();
  }

  String? get catalogNumber =>
      catalogNumberFromText(title) ?? catalogNumberFromText(id);

  static final _letterNumber = RegExp(r'^([A-Z]+)[_-]?(\d{3,})$');

  static String normalizeCatalogNumber(String number) => number
      .toUpperCase()
      .replaceFirstMapped(_letterNumber, (match) => '${match[1]}-${match[2]}');

  String get localFavoriteId {
    final number = catalogNumber;
    if (number == null) return storageKey;
    // ABC123 and ABC-123 share a release. Keep multipart and numeric codes intact.
    return 'catalog:${normalizeCatalogNumber(number)}';
  }

  List<VideoLink> get cardTags =>
      tags.where((tag) => tag.cardMetadataRoute == null).toList();

  List<String> get cardMakers => _cardNames(makers, 'makers');
  List<String> get cardLabels => _cardNames(labels, 'labels');
  List<String> get cardSeries => _cardNames(series, 'series');
  List<String> get cardDirectors => _cardNames(directors, 'directors');

  // Older downloads store these directories together with genre tags.
  List<String> _cardNames(List<String> values, String route) =>
      [
            ...values,
            for (final tag in tags)
              if (tag.cardMetadataRoute == route) tag.label,
          ]
          .map((name) => name.trim())
          .where((name) => name.isNotEmpty)
          .toSet()
          .toList();

  Map<String, dynamic> toJson() => {
    'id': id,
    'sourceKey': sourceKey,
    'title': title,
    'pageUrl': pageUrl,
    'cover': cover,
    'durationSeconds': durationSeconds,
    'releaseDate': releaseDate,
    'actors': actors.map((actor) => actor.toJson()).toList(),
    'tags': tags.map((tag) => tag.toJson()).toList(),
    'makers': makers,
    'labels': labels,
    'series': series,
    'directors': directors,
    'hasSubtitles': hasSubtitles,
    'isUncensored': isUncensored,
  };

  factory VideoItem.fromJson(Map<String, dynamic> json) => VideoItem(
    id: json['id'] as String,
    sourceKey: json['sourceKey'] as String? ?? 'missav',
    title: json['title'] as String,
    pageUrl: json['pageUrl'] as String,
    cover: json['cover'] as String? ?? '',
    durationSeconds: (json['durationSeconds'] as num?)?.toInt(),
    releaseDate: json['releaseDate'] as String?,
    actors: (json['actors'] as List? ?? const [])
        .map(
          (actor) =>
              VideoLink.fromJson(Map<String, dynamic>.from(actor as Map)),
        )
        .toList(),
    tags: (json['tags'] as List? ?? const [])
        .map((tag) => VideoLink.fromJson(Map<String, dynamic>.from(tag as Map)))
        .toList(),
    makers: (json['makers'] as List? ?? const []).whereType<String>().toList(),
    labels: (json['labels'] as List? ?? const []).whereType<String>().toList(),
    series: (json['series'] as List? ?? const []).whereType<String>().toList(),
    directors: (json['directors'] as List? ?? const [])
        .whereType<String>()
        .toList(),
    hasSubtitles: json['hasSubtitles'] as bool? ?? false,
    isUncensored: json['isUncensored'] as bool? ?? false,
  );
}

class VideoLink {
  const VideoLink({
    required this.label,
    required this.url,
    this.cover = '',
    this.kind = VideoLinkKind.other,
    this.sourceKey,
    this.isAdded,
  });

  final String label;
  final String url;
  final String cover;
  final VideoLinkKind kind;
  final String? sourceKey;
  final bool? isAdded;

  String? get cardMetadataRoute {
    final segments = Uri.tryParse(url)?.pathSegments ?? const <String>[];
    for (var index = 0; index + 1 < segments.length; index++) {
      final route = switch (segments[index].toLowerCase()) {
        'maker' || 'makers' || 'studio' || 'studios' => 'makers',
        'label' || 'labels' => 'labels',
        'series' => 'series',
        'director' || 'directors' => 'directors',
        _ => null,
      };
      if (route != null) return route;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'label': label,
    'url': url,
    'cover': cover,
    'kind': kind.name,
    'sourceKey': sourceKey,
    'isAdded': isAdded,
  };

  factory VideoLink.fromJson(Map<String, dynamic> json) => VideoLink(
    label: json['label'] as String,
    url: json['url'] as String,
    cover: json['cover'] as String? ?? '',
    kind: VideoLinkKind.values.firstWhere(
      (kind) => kind.name == json['kind'],
      orElse: () => VideoLinkKind.other,
    ),
    sourceKey: json['sourceKey'] as String?,
    isAdded: json['isAdded'] as bool?,
  );
}

class VideoCatalogPage {
  const VideoCatalogPage({
    required this.title,
    required this.url,
    this.videos = const [],
    this.links = const [],
    this.navigation = const [],
    this.nextUrl,
    this.previousUrl,
    this.currentPage = 1,
    this.jumpMaxPage,
    this.pageUrlBuilder,
  });

  final String title;
  final String url;
  final List<VideoItem> videos;
  final List<VideoLink> links;
  final List<VideoLink> navigation;
  final String? nextUrl;
  final String? previousUrl;
  final int currentPage;
  final int? jumpMaxPage;
  final String Function(int page)? pageUrlBuilder;

  String pageUrl(int page) {
    final buildUrl = pageUrlBuilder;
    if (buildUrl != null) return buildUrl(page);
    final uri = Uri.parse(nextUrl ?? previousUrl ?? url);
    return uri
        .replace(queryParameters: {...uri.queryParameters, 'page': '$page'})
        .toString();
  }
}

class VideoRecommendationPage {
  const VideoRecommendationPage({required this.videos, required this.cursor});

  final List<VideoItem> videos;
  final String? cursor;
}

class VideoStream {
  const VideoStream({
    required this.label,
    required this.url,
    this.headers = const {},
    this.isHls = false,
  });

  final String label;
  final String url;
  final Map<String, String> headers;
  final bool isHls;
}

class VideoDetails {
  const VideoDetails({
    required this.video,
    this.description = '',
    this.metadata = const {},
    this.related = const [],
    this.streams = const [],
    this.sourceId,
    this.isFavorite,
  });

  final VideoItem video;
  final String description;
  final Map<String, String> metadata;
  final List<VideoItem> related;
  final List<VideoStream> streams;
  final String? sourceId;
  final bool? isFavorite;
}

class VideoSourceException implements Exception {
  const VideoSourceException(
    this.message, {
    required this.sourceKey,
    this.sourceUrl,
    this.cause,
  });

  final String sourceKey;
  final String message;
  final String? sourceUrl;
  final Object? cause;

  @override
  String toString() => message;
}

abstract interface class VideoVerificationRequired {
  String get sourceKey;
  String? get sourceUrl;
}

class MissavException extends VideoSourceException {
  const MissavException(super.message, {super.sourceUrl, super.cause})
    : super(sourceKey: 'missav');
}

class MissavUnsupportedException extends MissavException {
  const MissavUnsupportedException({
    required this.capability,
    required String sourceUrl,
  }) : super(
         'MissAV capability is not supported: $capability',
         sourceUrl: sourceUrl,
       );

  final String capability;
}

class MissavAuthenticationException extends MissavException {
  const MissavAuthenticationException({
    String message = 'Sign in to your MissAV account.',
    String? sourceUrl,
  }) : super(message, sourceUrl: sourceUrl);
}

class MissavAccessDeniedException extends MissavException {
  const MissavAccessDeniedException({required String sourceUrl})
    : super('MissAV denied access.', sourceUrl: sourceUrl);
}

class MissavRateLimitException extends MissavException {
  const MissavRateLimitException({required String sourceUrl, this.retryAt})
    : super('MissAV rate limited the request.', sourceUrl: sourceUrl);

  final DateTime? retryAt;
}

class MissavMirrorUnavailableException extends MissavException {
  const MissavMirrorUnavailableException({
    required this.challenged,
    String message = 'MissAV mirror is unavailable.',
    String? sourceUrl,
    Object? cause,
  }) : super(message, sourceUrl: sourceUrl, cause: cause);

  final bool challenged;
}

class MissavVerificationRequiredException extends MissavException
    implements VideoVerificationRequired {
  const MissavVerificationRequiredException({required String sourceUrl})
    : super('MissAV requires browser verification.', sourceUrl: sourceUrl);
}

class JableVerificationRequiredException extends VideoSourceException
    implements VideoVerificationRequired {
  const JableVerificationRequiredException({required String sourceUrl})
    : super(
        'Jable requires browser verification.',
        sourceKey: 'jable',
        sourceUrl: sourceUrl,
      );
}

class JableLoginRequiredException extends VideoSourceException {
  const JableLoginRequiredException({String? sourceUrl})
    : super(
        'Sign in to your Jable account.',
        sourceKey: 'jable',
        sourceUrl: sourceUrl,
      );
}
