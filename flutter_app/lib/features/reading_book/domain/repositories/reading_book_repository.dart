import 'package:dartz/dartz.dart';
import '../entities/book_entity.dart';
import '../entities/book_file_entity.dart';
import '../entities/public_book_entity.dart';

abstract class ReadingBookRepository {
  /// Scans common device folders for PDF files.
  Future<Either<Exception, List<BookFileEntity>>> scanDevicePdfs();

  /// Books the user has added to their gallery.
  Future<Either<Exception, List<BookEntity>>> getGallery();

  Future<Either<Exception, BookEntity>> addToGallery(BookFileEntity file);

  Future<Either<Exception, Unit>> removeFromGallery(int id);

  Future<Either<Exception, Unit>> toggleFavorite(int id, bool isFavorite);

  Future<Either<Exception, Unit>> updateProgress(int id, int lastPage);

  /// Books shared by everyone on the server.
  Future<Either<Exception, List<PublicBookEntity>>> getPublicBooks();

  /// Uploads a gallery book so everyone can read it.
  Future<Either<Exception, Unit>> publish(BookEntity book);

  /// Stops sharing the server book [publicId] (owner or admin).
  Future<Either<Exception, Unit>> unpublish(int publicId);
}
