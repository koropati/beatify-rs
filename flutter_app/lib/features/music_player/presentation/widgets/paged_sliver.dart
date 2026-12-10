import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../providers/music_providers.dart';

/// Sliver untuk data ber-halaman ([Paged]): halaman berikutnya dimuat otomatis
/// saat item dekat akhir dibangun (infinite scroll). Isi [gridDelegate] untuk grid.
class PagedSliver<T> extends StatelessWidget {
  const PagedSliver({
    super.key,
    required this.state,
    required this.onLoadMore,
    required this.itemBuilder,
    this.gridDelegate,
    this.empty,
  });

  final Paged<T> state;
  final VoidCallback onLoadMore;
  final Widget Function(BuildContext context, int index, T item) itemBuilder;
  final SliverGridDelegate? gridDelegate;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    final items = state.items;
    final Widget? footer = state.error != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const Text('Gagal memuat data'),
                  TextButton.icon(
                    onPressed: onLoadMore,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
          )
        : state.hasMore
        ? const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        : null;
    if (items.isEmpty) {
      return SliverToBoxAdapter(child: footer ?? empty ?? const SizedBox());
    }

    Widget build(BuildContext context, int i) {
      if (i >= items.length - 8 &&
          state.hasMore &&
          !state.loading &&
          state.error == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => onLoadMore());
      }
      return itemBuilder(context, i, items[i]);
    }

    final delegate = SliverChildBuilderDelegate(
      build,
      childCount: items.length,
    );
    return SliverMainAxisGroup(
      slivers: [
        gridDelegate == null
            ? SliverList(delegate: delegate)
            : SliverGrid(delegate: delegate, gridDelegate: gridDelegate!),
        if (footer != null)
          SliverToBoxAdapter(
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: AppColors.textMuted),
              child: footer,
            ),
          ),
      ],
    );
  }
}
