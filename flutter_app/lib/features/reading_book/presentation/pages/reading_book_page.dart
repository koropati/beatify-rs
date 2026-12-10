import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../domain/entities/book_entity.dart';
import '../../domain/entities/book_file_entity.dart';
import '../../domain/entities/public_book_entity.dart';
import '../providers/reading_book_providers.dart';
import '../widgets/book_cover.dart';
import 'book_reader_page.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/web_files/web_files.dart';
import '../../../auth/presentation/providers/auth_providers.dart';

/// Web: salin PDF pilihan pengguna ke penyimpanan browser lalu masukkan ke galeri.
Future<void> _importPdfs(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final added = await importWebFiles('books', extensions: const ['pdf']);
    if (added.isEmpty) return;
    final controller = ref.read(bookGalleryControllerProvider);
    for (final name in added) {
      await controller.addToGallery(
        BookFileEntity(path: opfsPath('books', name), name: name, sizeBytes: 0),
      );
    }
    ref.invalidate(deviceBookFilesProvider);
    messenger.showSnackBar(
      SnackBar(content: Text('${added.length} PDF ditambahkan ke galeri')),
    );
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('Gagal menambahkan PDF: $e'),
        backgroundColor: AppColors.danger,
      ),
    );
  }
}

class _AddPdfButton extends ConsumerWidget {
  const _AddPdfButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) => FilledButton.icon(
    onPressed: () => _importPdfs(context, ref),
    icon: const Icon(Icons.upload_file_rounded),
    label: const Text('Tambah PDF'),
  );
}

class ReadingBookPage extends ConsumerStatefulWidget {
  const ReadingBookPage({super.key});

  @override
  ConsumerState<ReadingBookPage> createState() => _ReadingBookPageState();
}

class _ReadingBookPageState extends ConsumerState<ReadingBookPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController = TabController(
    length: 4,
    vsync: this,
  );

  @override
  void initState() {
    super.initState();
    // Rebuild so the view-mode toggle shows/hides as the active tab changes.
    _tabController.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        title: const Text(
          'Reading',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        actions: [
          if (kIsWeb)
            IconButton(
              tooltip: 'Tambah PDF',
              icon: const Icon(Icons.upload_file_rounded),
              onPressed: () => _importPdfs(context, ref),
            ),
          if (_tabController.index < 2)
            Builder(
              builder: (context) {
                final mode = ref.watch(bookViewModeProvider);
                final isList = mode == BookViewMode.list;
                return IconButton(
                  tooltip: isList ? 'Tampilan rak (grid)' : 'Tampilan daftar',
                  icon: Icon(
                    isList ? Icons.grid_view : Icons.view_list,
                    color: Colors.white,
                  ),
                  onPressed: () =>
                      ref.read(bookViewModeProvider.notifier).state = isList
                      ? BookViewMode.grid
                      : BookViewMode.list,
                );
              },
            ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.accent,
          labelColor: Colors.white,
          unselectedLabelColor: AppColors.textMuted,
          tabs: const [
            Tab(text: 'Galeri Buku'),
            Tab(text: 'Favorit'),
            Tab(text: 'Galeri File'),
            Tab(text: 'Publik'),
          ],
        ),
      ),
      body: Column(
        children: [
          const _SearchField(),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: const [
                _GalleryTab(),
                _FavoritesTab(),
                _FileGalleryTab(),
                _PublicTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchField extends ConsumerStatefulWidget {
  const _SearchField();

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = ref.watch(bookSearchQueryProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: TextField(
        controller: _controller,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        onChanged: (v) => ref.read(bookSearchQueryProvider.notifier).state = v,
        decoration: InputDecoration(
          hintText: 'Cari buku atau file...',
          hintStyle: const TextStyle(color: AppColors.textSubtle),
          prefixIcon: const Icon(Icons.search, color: AppColors.textMuted),
          suffixIcon: query.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear, color: AppColors.textMuted),
                  onPressed: () {
                    _controller.clear();
                    ref.read(bookSearchQueryProvider.notifier).state = '';
                  },
                ),
          filled: true,
          fillColor: const Color(0xFF1A1A2E),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}

Future<void> _openBook(
  BuildContext context,
  WidgetRef ref,
  BookEntity book,
) async {
  final lastPage = await Navigator.of(
    context,
  ).push<int>(MaterialPageRoute(builder: (_) => BookReaderPage(book: book)));
  if (book.id > 0 && lastPage != null && lastPage != book.lastPage) {
    await ref
        .read(bookGalleryControllerProvider)
        .updateProgress(book.id, lastPage);
  }
}

class _GalleryTab extends ConsumerWidget {
  const _GalleryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final booksAsync = ref.watch(filteredBookGalleryProvider);
    final searching = ref.watch(bookSearchQueryProvider).trim().isNotEmpty;
    return booksAsync.when(
      data: (books) {
        if (books.isEmpty) {
          return _EmptyState(
            icon: searching ? Icons.search_off : Icons.menu_book_outlined,
            message: searching
                ? 'Tidak ada buku cocok'
                : 'Belum ada buku di galeri',
            hint: searching
                ? 'Coba kata kunci lain'
                : kIsWeb
                ? 'Pilih file PDF dari perangkatmu. File disimpan di browser ini.'
                : 'Tambahkan PDF dari tab Galeri File',
            action: kIsWeb && !searching ? const _AddPdfButton() : null,
          );
        }
        return RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () async => ref.invalidate(bookGalleryProvider),
          child: _BookCollection(books: books),
        );
      },
      loading: () => const _Loading(),
      error: (e, _) =>
          _ErrorState(onRetry: () => ref.invalidate(bookGalleryProvider)),
    );
  }
}

class _FavoritesTab extends ConsumerWidget {
  const _FavoritesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favoritesAsync = ref.watch(filteredFavoriteBooksProvider);
    final searching = ref.watch(bookSearchQueryProvider).trim().isNotEmpty;
    return favoritesAsync.when(
      data: (books) {
        if (books.isEmpty) {
          return _EmptyState(
            icon: searching ? Icons.search_off : Icons.favorite_border,
            message: searching
                ? 'Tidak ada favorit cocok'
                : 'Belum ada buku favorit',
            hint: searching
                ? 'Coba kata kunci lain'
                : 'Tandai buku dengan ikon hati',
          );
        }
        return _BookCollection(books: books);
      },
      loading: () => const _Loading(),
      error: (e, _) =>
          _ErrorState(onRetry: () => ref.invalidate(bookGalleryProvider)),
    );
  }
}

/// Renders a list of books either as rows or as a bookshelf grid, depending on
/// [bookViewModeProvider].
class _BookCollection extends ConsumerWidget {
  const _BookCollection({required this.books});
  final List<BookEntity> books;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(bookViewModeProvider);
    if (mode == BookViewMode.grid) {
      return GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          childAspectRatio: 0.56,
          crossAxisSpacing: 12,
          mainAxisSpacing: 16,
        ),
        itemCount: books.length,
        itemBuilder: (_, i) => _BookGridTile(book: books[i]),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: books.length,
      itemBuilder: (_, i) => _BookTile(book: books[i]),
    );
  }
}

void _showBookActions(BuildContext context, WidgetRef ref, BookEntity book) {
  final controller = ref.read(bookGalleryControllerProvider);
  showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF1A1A2E),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ListTile(
            leading: Icon(
              book.isFavorite ? Icons.favorite : Icons.favorite_border,
              color: const Color(0xFFE91E63),
            ),
            title: Text(
              book.isFavorite ? 'Hapus dari favorit' : 'Tandai favorit',
              style: const TextStyle(color: Colors.white),
            ),
            onTap: () {
              controller.toggleFavorite(book.id, !book.isFavorite);
              Navigator.of(sheetContext).pop();
            },
          ),
          if (!book.isRemote)
            ListTile(
              leading: Icon(
                book.isPublic ? Icons.public_off : Icons.public,
                color: AppColors.accent,
              ),
              title: Text(
                book.isPublic ? 'Berhenti bagikan' : 'Bagikan ke publik',
                style: const TextStyle(color: Colors.white),
              ),
              subtitle: Text(
                book.isPublic
                    ? 'Buku dihapus dari tab Publik'
                    : 'Semua pengguna bisa membaca buku ini',
                style: const TextStyle(color: AppColors.textMuted),
              ),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _run(
                  context,
                  book.isPublic
                      ? controller.unpublish(book.publicId!)
                      : controller.publish(book),
                  book.isPublic
                      ? 'Buku tidak lagi dibagikan'
                      : 'Buku dibagikan ke publik',
                );
              },
            ),
          ListTile(
            leading: const Icon(
              Icons.delete_outline,
              color: AppColors.textMuted,
            ),
            title: const Text(
              'Hapus dari galeri',
              style: TextStyle(color: Colors.white),
            ),
            onTap: () {
              controller.removeFromGallery(book.id);
              Navigator.of(sheetContext).pop();
            },
          ),
        ],
      ),
    ),
  );
}

class _BookGridTile extends ConsumerWidget {
  const _BookGridTile({required this.book});
  final BookEntity book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(bookGalleryControllerProvider);
    return GestureDetector(
      onTap: () => _openBook(context, ref, book),
      onLongPress: () => _showBookActions(context, ref, book),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black54,
                          blurRadius: 6,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: BookCover(filePath: book.filePath),
                    ),
                  ),
                ),
                Positioned(
                  top: 4,
                  right: 4,
                  child: GestureDetector(
                    onTap: () =>
                        controller.toggleFavorite(book.id, !book.isFavorite),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        book.isFavorite
                            ? Icons.favorite
                            : Icons.favorite_border,
                        size: 16,
                        color: book.isFavorite
                            ? const Color(0xFFE91E63)
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
          Text(
            book.lastPage > 0 ? 'Hal. ${book.lastPage + 1}' : 'Belum dibaca',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _FileGalleryTab extends ConsumerWidget {
  const _FileGalleryTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filesAsync = ref.watch(filteredDeviceBookFilesProvider);
    final galleryAsync = ref.watch(bookGalleryProvider);
    final searching = ref.watch(bookSearchQueryProvider).trim().isNotEmpty;
    final existingPaths = {
      for (final b in (galleryAsync.value ?? const <BookEntity>[])) b.filePath,
    };

    return filesAsync.when(
      data: (files) {
        if (files.isEmpty) {
          return _EmptyState(
            icon: searching ? Icons.search_off : Icons.folder_open,
            message: searching
                ? 'Tidak ada file cocok'
                : kIsWeb
                ? 'Belum ada PDF'
                : 'Tidak ada PDF ditemukan',
            hint: searching
                ? 'Coba kata kunci lain'
                : kIsWeb
                ? 'PDF yang kamu tambahkan akan muncul di sini'
                : 'Tarik ke bawah untuk memindai ulang',
            action: kIsWeb && !searching ? const _AddPdfButton() : null,
            onRefresh: () => ref.invalidate(deviceBookFilesProvider),
          );
        }
        return RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () async => ref.invalidate(deviceBookFilesProvider),
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: files.length,
            itemBuilder: (_, i) => _FileTile(
              file: files[i],
              alreadyAdded: existingPaths.contains(files[i].path),
            ),
          ),
        );
      },
      loading: () => const _Loading(),
      error: (e, _) =>
          _ErrorState(onRetry: () => ref.invalidate(deviceBookFilesProvider)),
    );
  }
}

class _BookTile extends ConsumerWidget {
  const _BookTile({required this.book});
  final BookEntity book;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(bookGalleryControllerProvider);
    return Card(
      color: const Color(0xFF1A1A2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        leading: SizedBox(
          width: 44,
          height: 56,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: BookCover(filePath: book.filePath),
          ),
        ),
        title: Text(
          book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          [
            book.lastPage > 0 ? 'Halaman ${book.lastPage + 1}' : 'Belum dibaca',
            if (book.isPublic) 'Publik',
          ].join(' · '),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        onTap: () => _openBook(context, ref, book),
        onLongPress: () => _showBookActions(context, ref, book),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(
                book.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: book.isFavorite
                    ? const Color(0xFFE91E63)
                    : AppColors.textMuted,
              ),
              onPressed: () =>
                  controller.toggleFavorite(book.id, !book.isFavorite),
            ),
            IconButton(
              icon: const Icon(
                Icons.delete_outline,
                color: AppColors.textMuted,
              ),
              onPressed: () => controller.removeFromGallery(book.id),
            ),
          ],
        ),
      ),
    );
  }
}

class _FileTile extends ConsumerWidget {
  const _FileTile({required this.file, required this.alreadyAdded});
  final BookFileEntity file;
  final bool alreadyAdded;

  String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      color: const Color(0xFF1A1A2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: const Icon(Icons.picture_as_pdf, color: Color(0xFFE91E63)),
        title: Text(
          file.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 14),
        ),
        subtitle: Text(
          _size(file.sizeBytes),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        trailing: alreadyAdded
            ? const Icon(Icons.check_circle, color: AppColors.accent)
            : IconButton(
                icon: const Icon(
                  Icons.add_circle_outline,
                  color: AppColors.accent,
                ),
                tooltip: 'Tambah ke Galeri Buku',
                onPressed: () async {
                  await ref
                      .read(bookGalleryControllerProvider)
                      .addToGallery(file);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Ditambahkan ke Galeri Buku'),
                      ),
                    );
                  }
                },
              ),
      ),
    );
  }
}

/// Jalankan aksi lalu tampilkan hasilnya (sukses/gagal) di snackbar.
Future<void> _run(BuildContext context, Future<void> action, String ok) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action;
    messenger.showSnackBar(SnackBar(content: Text(ok)));
  } catch (e) {
    messenger.showSnackBar(
      SnackBar(content: Text('Gagal: $e'), backgroundColor: AppColors.danger),
    );
  }
}

class _PublicTab extends ConsumerWidget {
  const _PublicTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final booksAsync = ref.watch(filteredPublicBooksProvider);
    final searching = ref.watch(bookSearchQueryProvider).trim().isNotEmpty;
    final galleryPaths = {
      for (final b in (ref.watch(bookGalleryProvider).value ?? <BookEntity>[]))
        b.filePath,
    };
    return booksAsync.when(
      data: (books) {
        if (books.isEmpty) {
          return _EmptyState(
            icon: searching ? Icons.search_off : Icons.public,
            message: searching
                ? 'Tidak ada buku cocok'
                : 'Belum ada buku publik',
            hint: searching
                ? 'Coba kata kunci lain'
                : 'Tekan lama buku di Galeri Buku lalu pilih "Bagikan ke publik"',
            onRefresh: () => ref.invalidate(publicBooksProvider),
          );
        }
        return RefreshIndicator(
          color: AppColors.accent,
          onRefresh: () async => ref.invalidate(publicBooksProvider),
          child: ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: books.length,
            itemBuilder: (_, i) => _PublicBookTile(
              book: books[i],
              inGallery: galleryPaths.contains(books[i].fileUrl),
            ),
          ),
        );
      },
      loading: () => const _Loading(),
      error: (e, _) =>
          _ErrorState(onRetry: () => ref.invalidate(publicBooksProvider)),
    );
  }
}

class _PublicBookTile extends ConsumerWidget {
  const _PublicBookTile({required this.book, required this.inGallery});
  final PublicBookEntity book;
  final bool inGallery;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authStateProvider).value;
    final canDelete =
        user != null && (user.id == book.ownerId || user.role == 'admin');
    final controller = ref.read(bookGalleryControllerProvider);
    return Card(
      color: const Color(0xFF1A1A2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        leading: SizedBox(
          width: 44,
          height: 56,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: BookCover(filePath: book.fileUrl),
          ),
        ),
        title: Text(
          book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          'oleh ${book.ownerUsername}',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        // id 0: dibaca langsung tanpa menyimpan progres (bukan baris galeri).
        onTap: () => _openBook(
          context,
          ref,
          BookEntity(
            id: 0,
            filePath: book.fileUrl,
            title: book.title,
            addedAt: DateTime.now(),
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            inGallery
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: Icon(Icons.check_circle, color: AppColors.accent),
                  )
                : IconButton(
                    icon: const Icon(
                      Icons.add_circle_outline,
                      color: AppColors.accent,
                    ),
                    tooltip: 'Tambah ke Galeri Buku',
                    onPressed: () => _run(
                      context,
                      controller.addToGallery(
                        BookFileEntity(
                          path: book.fileUrl,
                          name: book.title,
                          sizeBytes: 0,
                        ),
                      ),
                      'Ditambahkan ke Galeri Buku',
                    ),
                  ),
            if (canDelete)
              IconButton(
                icon: const Icon(Icons.public_off, color: AppColors.textMuted),
                tooltip: 'Berhenti bagikan',
                onPressed: () => _run(
                  context,
                  controller.unpublish(book.id),
                  'Buku tidak lagi dibagikan',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator(color: AppColors.accent));
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.message,
    required this.hint,
    this.onRefresh,
    this.action,
  });
  final Widget? action;
  final IconData icon;
  final String message;
  final String hint;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final content = Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 64, color: AppColors.textMuted),
          const SizedBox(height: 16),
          Text(
            message,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              hint,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSubtle, fontSize: 13),
            ),
          ),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    );
    if (onRefresh == null) return content;
    return RefreshIndicator(
      color: AppColors.accent,
      onRefresh: () async => onRefresh!(),
      child: ListView(children: [SizedBox(height: 340, child: content)]),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: AppColors.textMuted, size: 48),
          const SizedBox(height: 12),
          const Text(
            'Terjadi kesalahan',
            style: TextStyle(color: Colors.white, fontSize: 16),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onRetry,
            child: const Text(
              'Coba lagi',
              style: TextStyle(color: AppColors.accent),
            ),
          ),
        ],
      ),
    );
  }
}
