import 'package:dartz/dartz.dart';
import '../entities/public_book_entity.dart';
import '../repositories/reading_book_repository.dart';

class GetPublicBooks {
  final ReadingBookRepository _repo;
  GetPublicBooks(this._repo);
  Future<Either<Exception, List<PublicBookEntity>>> call() =>
      _repo.getPublicBooks();
}
