import 'dart:convert';

enum ComicReadingMode {
  leftToRight,
  rightToLeft,
  vertical,
  continuous,
  spread,
  reverseSpread,
}

enum ComicScreenOrientation { system, portrait, landscape }

class ComicChapter {
  const ComicChapter(this.id, this.title);
  final String id;
  final String title;
  Map<String, dynamic> toJson() => {'id': id, 'title': title};
  factory ComicChapter.fromJson(Map<String, dynamic> json) =>
      ComicChapter('${json['id']}', '${json['title']}');
}

class Comic {
  const Comic({
    required this.source,
    required this.id,
    required this.title,
    this.cover = '',
    this.description = '',
    this.tags = const [],
    this.chapters = const [],
    this.rating,
    this.extra = const {},
  });
  final String source;
  final String id;
  final String title;
  final String cover;
  final String description;
  final List<String> tags;
  final List<ComicChapter> chapters;
  final String? rating;
  final Map<String, dynamic> extra;
  List<String> get authors => switch (extra['authors']) {
    final List values => values.whereType<String>().toList(),
    _ => const [],
  };
  String? get publishedDate => _dateOnly(extra['publishedAt']);
  String? get updatedDate => _dateOnly(extra['updatedAt']);
  ComicPage get coverPage =>
      ComicPage(cover, localPath: extra['localCover'] as String?);
  String? get coverDate => _dateOnly(extra['sourceDate']);

  String get key => jsonEncode([source, id]);

  static final _whitespace = RegExp(r'\s+');

  String? get lookupTitle {
    final value = title.trim().replaceAll(_whitespace, ' ');
    // Some sources use the page ID as a placeholder until details load.
    if (value.isEmpty || value == id) return null;
    return value;
  }

  String? get favoriteTitle => lookupTitle?.toLowerCase();

  String? get favoriteAuthorKey {
    final names = authors
        .map((name) => name.trim().replaceAll(_whitespace, ' ').toLowerCase())
        .where((name) => name.isNotEmpty)
        .toSet();
    if (names.isEmpty) return null;
    return jsonEncode(names.toList()..sort());
  }

  bool hasCompatibleAuthors(Comic other) {
    final mine = favoriteAuthorKey;
    final theirs = other.favoriteAuthorKey;
    return mine == null || theirs == null || mine == theirs;
  }

  bool matchesFavorite(Comic other) =>
      favoriteTitle != null &&
      favoriteTitle == other.favoriteTitle &&
      hasCompatibleAuthors(other);

  Comic withFallbackAuthors(Comic other) {
    if (favoriteAuthorKey != null || other.favoriteAuthorKey == null) {
      return this;
    }
    return Comic.fromJson({
      ...toJson(),
      'extra': {...extra, 'authors': other.authors},
    });
  }

  Comic withSourceAuthors(Iterable<Comic> sources) {
    if (favoriteAuthorKey != null) return this;
    final credited = sources
        .where((page) => page.favoriteAuthorKey != null)
        .firstOrNull;
    return credited == null ? this : withFallbackAuthors(credited);
  }

  String get localFavoriteId {
    final normalized = favoriteTitle;
    if (normalized == null) return key;
    final authorKey = favoriteAuthorKey;
    return authorKey == null
        ? 'title:$normalized'
        : 'authors:$authorKey:$normalized';
  }

  Comic withoutSourceFavorite() {
    if (!extra.containsKey('isFavorite') && !extra.containsKey('favoriteId')) {
      return this;
    }
    final localExtra = {...extra}
      ..remove('isFavorite')
      ..remove('favoriteId');
    return Comic.fromJson({...toJson(), 'extra': localExtra});
  }

  Comic withChapters(List<ComicChapter> value) => Comic(
    source: source,
    id: id,
    title: title,
    cover: cover,
    description: description,
    tags: tags,
    chapters: value,
    rating: rating,
    extra: extra,
  );
  Map<String, dynamic> toJson() => {
    'source': source,
    'id': id,
    'title': title,
    'cover': cover,
    'description': description,
    'tags': tags,
    'chapters': chapters.map((c) => c.toJson()).toList(),
    'rating': rating,
    'extra': extra,
  };
  factory Comic.fromJson(Map<String, dynamic> j) => Comic(
    source: j['source'],
    id: j['id'],
    title: j['title'],
    cover: j['cover'] ?? '',
    description: j['description'] ?? '',
    tags: List<String>.from(j['tags'] ?? []),
    chapters: (j['chapters'] as List? ?? [])
        .map((c) => ComicChapter.fromJson(Map<String, dynamic>.from(c)))
        .toList(),
    rating: j['rating'],
    extra: Map<String, dynamic>.from(j['extra'] ?? {}),
  );
}

class ComicPage {
  const ComicPage(
    this.url, {
    this.headers = const {},
    this.scrambleId,
    this.localPath,
    this.resolveHtml = false,
  });
  final String url;
  final Map<String, String> headers;
  final int? scrambleId;
  final String? localPath;
  final bool resolveHtml;
  Map<String, dynamic> toJson() => {
    'url': url,
    'headers': headers,
    'scrambleId': scrambleId,
    'localPath': localPath,
    'resolveHtml': resolveHtml,
  };
  factory ComicPage.fromJson(Map<String, dynamic> j) => ComicPage(
    j['url'],
    headers: Map<String, String>.from(j['headers'] ?? {}),
    scrambleId: j['scrambleId'],
    localPath: j['localPath'],
    resolveHtml: j['resolveHtml'] ?? false,
  );
}

class ComicResult {
  const ComicResult(this.items, {this.next, this.totalPages});
  final List<Comic> items;
  final String? next;
  final int? totalPages;
}

class ComicComment {
  const ComicComment(
    this.author,
    this.text, {
    this.score,
    this.avatar,
    this.createdAt,
  });
  final String author;
  final String text;
  final String? score;
  final ComicPage? avatar;
  final DateTime? createdAt;
}

class ComicProgress {
  const ComicProgress(
    this.comic,
    this.chapterId,
    this.page,
    this.updatedAt, {
    this.pageCount,
  });
  final Comic comic;
  final String chapterId;
  final int page;
  final DateTime updatedAt;
  final int? pageCount;

  ComicChapter? get chapter {
    for (final chapter in comic.chapters) {
      if (chapter.id == chapterId) return chapter;
    }
    return null;
  }

  String? get chapterTitle => chapter?.title;
}

class ComicCategory {
  const ComicCategory(this.id, this.title);
  final String id;
  final String title;
}

class ComicSourceException implements Exception {
  const ComicSourceException(this.message, {this.loginRequired = false});
  final String message;
  final bool loginRequired;
  @override
  String toString() => message;
}

String? _dateOnly(dynamic value) {
  if (value is String) {
    final parts = RegExp(
      r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})',
    ).firstMatch(value);
    if (parts == null) return null;
    final year = int.parse(parts[1]!);
    final month = int.parse(parts[2]!);
    final day = int.parse(parts[3]!);
    final parsed = DateTime.utc(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
  }
  if (value is! num || !value.isFinite || value <= 0 || value > 253402300799) {
    return null;
  }
  final date = DateTime.fromMillisecondsSinceEpoch(
    (value * 1000).toInt(),
    isUtc: true,
  );
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}
