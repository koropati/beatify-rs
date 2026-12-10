import 'package:dartz/dartz.dart';
import '../repositories/reading_book_repository.dart';

class UnpublishBook {
  final ReadingBookRepository _repo;
  UnpublishBook(this._repo);
  Future<Either<Exception, Unit>> call(int publicId) =>
      _repo.unpublish(publicId);
}
