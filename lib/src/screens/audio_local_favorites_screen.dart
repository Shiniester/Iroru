import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../models/audio_source.dart';
import '../models/work.dart';
import '../providers/auth_provider.dart';
import '../providers/collection_layout_provider.dart';
import '../providers/local_favorites_provider.dart';
import '../providers/works_provider.dart' show LayoutType;
import '../services/download_service.dart';
import '../utils/collection_grid_layout.dart';
import '../utils/scroll_optimization.dart';
import '../utils/work_cover_prefetch.dart';
import '../widgets/app_bottom_dock_transition.dart';
import '../widgets/async_state_view.dart';
import '../widgets/local_favorite_button.dart';
import '../widgets/local_history_card.dart';
import '../widgets/privacy_blur_cover.dart';
import '../widgets/virtualized_sliver_collection.dart';
import '../widgets/work_cover_image.dart';
import 'offline_work_detail_screen.dart';
import 'work_detail_screen.dart';

final _downloadedCoverProvider = FutureProvider.autoDispose
    .family<String?, int>(
      (ref, workId) => DownloadService.instance.getDownloadedCoverPath(workId),
    );

class AudioLocalFavoritesScreen extends ConsumerWidget {
  const AudioLocalFavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = S.of(context);
    final favorites = localFavoritesProvider(LocalFavoriteType.audio);
    final layoutType = ref.watch(audioLayoutProvider);
    final isList = layoutType == LayoutType.list;
    return ref
        .watch(favorites)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => ScrollableStateView(
            child: AsyncStateView(
              icon: const Icon(Icons.error_outline),
              title: Text(
                s.localFavoritesLoadFailed,
                textAlign: TextAlign.center,
              ),
              action: FilledButton(
                onPressed: () => ref.invalidate(favorites),
                child: Text(s.retry),
              ),
            ),
          ),
          data: (items) => LayoutBuilder(
            builder: (context, constraints) {
              final metrics = resolveCollectionGridMetrics(
                context,
                layoutType: layoutType,
                availableWidth: constraints.maxWidth,
                availableHeight: constraints.maxHeight,
              );
              return VirtualizedSliverCollection(
                items: items,
                itemId: (item) => item.id,
                layout: isList
                    ? VirtualizedCollectionLayout.list
                    : VirtualizedCollectionLayout.masonry,
                masonryCrossAxisCount: isList ? null : metrics.crossAxisCount,
                masonryMainAxisSpacing: metrics.spacing,
                masonryCrossAxisSpacing: metrics.spacing,
                padding: metrics.padding,
                physics: ScrollOptimization.physics,
                showEndIndicator: false,
                emptyBuilder: (_) => Center(
                  child: Text(s.noLocalFavorites, textAlign: TextAlign.center),
                ),
                itemBuilder: (context, item, _) => LocalFavoriteWorkCard(
                  item: item,
                  work: Work.fromJson(item.details),
                  layoutType: layoutType,
                ),
              );
            },
          ),
        );
  }
}

class LocalFavoriteWorkCard extends ConsumerStatefulWidget {
  const LocalFavoriteWorkCard({
    super.key,
    required this.item,
    required this.work,
    required this.layoutType,
  });

  final LocalMediaItem item;
  final Work work;
  final LayoutType layoutType;

  @override
  ConsumerState<LocalFavoriteWorkCard> createState() =>
      _LocalFavoriteWorkCardState();
}

class _LocalFavoriteWorkCardState extends ConsumerState<LocalFavoriteWorkCard> {
  CancelToken? _lookup;
  Work get work => widget.work;
  bool get _offline => widget.item.details['offline'] == true;

  @override
  void dispose() {
    _lookup?.cancel();
    super.dispose();
  }

  ImageProvider? _cover(int? cacheWidth) {
    if (_offline) {
      final path = ref.watch(_downloadedCoverProvider(work.id)).valueOrNull;
      if (path == null) return null;
      return ResizeImage.resizeIfNeeded(
        cacheWidth,
        null,
        FileImage(File(path)),
      );
    }
    final auth = ref.watch(
      authProvider.select((value) => (value.host ?? '', value.token ?? '')),
    );
    return createWorkCoverImageProvider(
      work: work,
      host: auth.$1,
      token: auth.$2,
      cacheWidth: cacheWidth,
    );
  }

  @override
  Widget build(BuildContext context) {
    final layoutType = widget.layoutType;
    final listCoverSize = layoutType == LayoutType.list
        ? collectionListCoverSizeForTitle(
            context,
            titleStyle: localHistoryCardTitleStyle(context),
          )
        : null;
    final cover = _cover(
      listCoverSize == null
          ? null
          : resolveWorkCoverCacheWidth(
              context,
              crossAxisCount: 1,
              listCoverWidth: listCoverSize.width,
            ),
    );
    const placeholder = Center(child: Icon(Icons.image_outlined));
    return LocalHistoryCard(
      layoutType: layoutType,
      title: work.title,
      sourceLabel: work.sourceLabel,
      cover: PrivacyBlurCover(
        child: cover == null
            ? placeholder
            : WorkCoverImage(
                image: cover,
                placeholder: (_) => placeholder,
                errorBuilder: (_, _, _) =>
                    const Center(child: Icon(Icons.broken_image_outlined)),
              ),
      ),
      coverAction: _lookup != null
          ? const Padding(
              padding: EdgeInsets.all(10),
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : LocalFavoriteButton(
              type: LocalFavoriteType.audio,
              item: widget.item,
              inCollection: true,
            ),
      onOpen: () => _open(cover),
    );
  }

  Future<void> _open(ImageProvider? cover) async {
    if (_lookup != null) return;
    final saved = work;
    final offline = _offline ? await _offlineDetails() : null;
    if (!mounted) return;
    Work? preferred;
    if (offline == null && saved.isJapaneseAsmr && saved.releaseCode != null) {
      final token = CancelToken();
      setState(() => _lookup = token);
      try {
        preferred = await ref
            .read(kikoeruApiServiceProvider)
            .findWorkOnSource(saved, AudioSource.asmrOne, cancelToken: token);
      } catch (_) {
        // The saved source is still usable if ASMR.ONE is unavailable.
      } finally {
        if (mounted) setState(() => _lookup = null);
      }
      if (!mounted) return;
    }
    pushWorkDetailRoute(
      context,
      builder: (_) =>
          offline ??
          WorkDetailScreen(
            work: preferred ?? saved,
            alternateWork: preferred == null ? null : saved,
            initialCoverImageProvider: preferred == null ? cover : null,
          ),
    );
  }

  Future<OfflineWorkDetailScreen?> _offlineDetails() async {
    final downloads = DownloadService.instance;
    final metadata = await downloads.getWorkMetadata(work.id);
    if (metadata == null) return null;
    final directory = await downloads.getWorkDirectory(
      work.id,
      metadata: metadata,
    );
    if (!await directory.exists()) return null;
    return OfflineWorkDetailScreen.fromDownload(
      work: work,
      directory: directory,
      metadata: metadata,
    );
  }
}
