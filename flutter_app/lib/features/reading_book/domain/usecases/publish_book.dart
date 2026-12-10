import 'package:dartz/dartz.dart';
import '../entities/book_entity.dart';
import '../repositories/reading_book_repository.dart';

class PublishBook {
  final ReadingBookRepository _repo;
  PublishBook(this._repo);
  Future<Either<Exception, Unit>> call(BookEntity book) => _repo.publish(book);
}
