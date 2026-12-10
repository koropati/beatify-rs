import 'package:dio/dio.dart';
import '../../../../core/web_files/web_files.dart';
import '../../domain/entities/public_book_entity.dart';

/// Buku publik di server (`/api/books`).
abstract class BookRemoteDataSource {
  Future<List<PublicBookEntity>> getPublicBooks();
  Future<PublicBookEntity> upload({
    required String title,
    required String filePath,
  });

  /// Hapus dari server; sudah tidak ada (404) dianggap berhasil.
  Future<void> delete(int id);
}

class BookRemoteDataSourceImpl implements BookRemoteDataSource {
  final Dio dio;

  /// Pembaca file penyimpanan browser (bisa diganti di test).
  final Future<List<int>> Function(String dir, String name) readBrowserFile;

  BookRemoteDataSourceImpl({
    required this.dio,
    this.readBrowserFile = readWebFile,
  });

  @override
  Future<List<PublicBookEntity>> getPublicBooks() async {
    final r = await dio.get('/books');
    return [for (final j in r.data as List) PublicBookEntity.fromJson(j)];
  }

  /// File perangkat (HP) atau salinan di penyimpanan browser (web, `opfs:`).
  Future<MultipartFile> _file(String path) async {
    if (!isOpfsPath(path)) return MultipartFile.fromFile(path);
    final (dir, name) = splitOpfsPath(path);
    return MultipartFile.fromBytes(
      await readBrowserFile(dir, name),
      filename: name,
    );
  }

  @override
  Future<PublicBookEntity> upload({
    required String title,
    required String filePath,
  }) async {
    final r = await dio.post(
      '/books/upload',
      data: FormData.fromMap({
        'title': title,
        'pdf_file': await _file(filePath),
      }),
    );
    return PublicBookEntity.fromJson(r.data);
  }

  @override
  Future<void> delete(int id) async {
    try {
      await dio.delete('/books/$id');
    } on DioException catch (e) {
      if (e.response?.statusCode != 404) rethrow;
    }
  }
}
