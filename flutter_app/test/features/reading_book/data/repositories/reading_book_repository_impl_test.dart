import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/reading_book/data/models/book_file_model.dart';
import 'package:flutter_app/features/reading_book/data/models/book_model.dart';
import 'package:flutter_app/features/reading_book/data/repositories/reading_book_repository_impl.dart';
import 'package:flutter_app/features/reading_book/domain/entities/book_file_entity.dart';
import 'package:flutter_app/features/reading_book/domain/entities/public_book_entity.dart';
import '../../../../mocks.mocks.dart';

void main() {
  late MockBookFileDataSource fileSource;
  late MockBookLibraryDataSource librarySource;
  late MockBookRemoteDataSource remoteSource;
  late ReadingBookRepositoryImpl repo;

  setUp(() {
    fileSource = MockBookFileDataSource();
    librarySource = MockBookLibraryDataSource();
    remoteSource = MockBookRemoteDataSource();
    repo = ReadingBookRepositoryImpl(fileSource, librarySource, remoteSource);
  });

  BookModel book({String title = 'A', String path = '/a.pdf'}) => BookModel(
    id: 1,
    filePath: path,
    title: title,
    addedAt: DateTime.fromMillisecondsSinceEpoch(0),
  );

  group('scanDevicePdfs', () {
    test('returns Right(list) on success', () async {
      when(fileSource.scanPdfs()).thenAnswer(
        (_) async => [
          const BookFileModel(path: '/a.pdf', name: 'a.pdf', sizeBytes: 1),
        ],
      );

      final result = await repo.scanDevicePdfs();

      expect(result.isRight(), true);
      result.fold((_) => fail('expected Right'), (l) => expect(l.length, 1));
    });

    test('returns Left on error', () async {
      when(fileSource.scanPdfs()).thenThrow(Exception('denied'));
      final result = await repo.scanDevicePdfs();
      expect(result.isLeft(), true);
    });
  });

  group('getGallery', () {
    test('returns Right(list) on success', () async {
      when(librarySource.getAll()).thenAnswer((_) async => [book()]);
      final result = await repo.getGallery();
      expect(result.isRight(), true);
    });

    test('returns Left on error', () async {
      when(librarySource.getAll()).thenThrow(Exception('db'));
      final result = await repo.getGallery();
      expect(result.isLeft(), true);
    });
  });

  group('addToGallery', () {
    test('strips .pdf extension to derive title', () async {
      when(
        librarySource.add(
          filePath: anyNamed('filePath'),
          title: anyNamed('title'),
        ),
      ).thenAnswer((_) async => book(title: 'My Novel'));

      final result = await repo.addToGallery(
        const BookFileEntity(
          path: '/x/My Novel.pdf',
          name: 'My Novel.pdf',
          sizeBytes: 1,
        ),
      );

      expect(result.isRight(), true);
      verify(
        librarySource.add(filePath: '/x/My Novel.pdf', title: 'My Novel'),
      ).called(1);
    });

    test('handles uppercase .PDF and trims whitespace', () async {
      when(
        librarySource.add(
          filePath: anyNamed('filePath'),
          title: anyNamed('title'),
        ),
      ).thenAnswer((_) async => book());

      await repo.addToGallery(
        const BookFileEntity(
          path: '/x/  Doc .PDF',
          name: '  Doc .PDF',
          sizeBytes: 1,
        ),
      );

      verify(
        librarySource.add(filePath: '/x/  Doc .PDF', title: 'Doc'),
      ).called(1);
    });

    test('keeps name as title when no .pdf extension', () async {
      when(
        librarySource.add(
          filePath: anyNamed('filePath'),
          title: anyNamed('title'),
        ),
      ).thenAnswer((_) async => book());

      await repo.addToGallery(
        const BookFileEntity(path: '/x/readme', name: 'readme', sizeBytes: 1),
      );

      verify(
        librarySource.add(filePath: '/x/readme', title: 'readme'),
      ).called(1);
    });

    test('returns Left on error', () async {
      when(
        librarySource.add(
          filePath: anyNamed('filePath'),
          title: anyNamed('title'),
        ),
      ).thenThrow(Exception('insert'));

      final result = await repo.addToGallery(
        const BookFileEntity(path: '/a.pdf', name: 'a.pdf', sizeBytes: 1),
      );

      expect(result.isLeft(), true);
    });
  });

  group('removeFromGallery', () {
    test('returns Right(unit) on success', () async {
      when(librarySource.remove(any)).thenAnswer((_) async {});
      final result = await repo.removeFromGallery(1);
      expect(result.isRight(), true);
      verify(librarySource.remove(1)).called(1);
    });

    test('returns Left on error', () async {
      when(librarySource.remove(any)).thenThrow(Exception('x'));
      final result = await repo.removeFromGallery(1);
      expect(result.isLeft(), true);
    });
  });

  group('toggleFavorite', () {
    test('returns Right(unit) on success', () async {
      when(librarySource.setFavorite(any, any)).thenAnswer((_) async {});
      final result = await repo.toggleFavorite(1, true);
      expect(result.isRight(), true);
      verify(librarySource.setFavorite(1, true)).called(1);
    });

    test('returns Left on error', () async {
      when(librarySource.setFavorite(any, any)).thenThrow(Exception('x'));
      final result = await repo.toggleFavorite(1, false);
      expect(result.isLeft(), true);
    });
  });

  group('updateProgress', () {
    test('returns Right(unit) on success', () async {
      when(librarySource.setLastPage(any, any)).thenAnswer((_) async {});
      final result = await repo.updateProgress(1, 10);
      expect(result.isRight(), true);
      verify(librarySource.setLastPage(1, 10)).called(1);
    });

    test('returns Left on error', () async {
      when(librarySource.setLastPage(any, any)).thenThrow(Exception('x'));
      final result = await repo.updateProgress(1, 10);
      expect(result.isLeft(), true);
    });
  });

  const shared = PublicBookEntity(
    id: 9,
    title: 'A',
    fileUrl: 'https://api/books/file/9',
    ownerId: 1,
    ownerUsername: 'admin',
  );

  group('getPublicBooks', () {
    test('returns Right(list) on success', () async {
      when(remoteSource.getPublicBooks()).thenAnswer((_) async => [shared]);
      final result = await repo.getPublicBooks();
      result.fold((_) => fail('expected Right'), (l) => expect(l, [shared]));
    });

    test('returns Left on error', () async {
      when(remoteSource.getPublicBooks()).thenThrow(Exception('net'));
      expect((await repo.getPublicBooks()).isLeft(), true);
    });
  });

  group('publish', () {
    test('uploads the file then stores the public id', () async {
      when(
        remoteSource.upload(
          title: anyNamed('title'),
          filePath: anyNamed('filePath'),
        ),
      ).thenAnswer((_) async => shared);
      when(librarySource.setPublicId(any, any)).thenAnswer((_) async {});

      final result = await repo.publish(book());

      expect(result.isRight(), true);
      verify(remoteSource.upload(title: 'A', filePath: '/a.pdf')).called(1);
      verify(librarySource.setPublicId(1, 9)).called(1);
    });

    test('returns Left and keeps book private when upload fails', () async {
      when(
        remoteSource.upload(
          title: anyNamed('title'),
          filePath: anyNamed('filePath'),
        ),
      ).thenThrow(Exception('403'));

      expect((await repo.publish(book())).isLeft(), true);
      verifyNever(librarySource.setPublicId(any, any));
    });
  });

  group('unpublish', () {
    test('deletes on server then clears the local mark', () async {
      when(remoteSource.delete(any)).thenAnswer((_) async {});
      when(librarySource.clearPublicId(any)).thenAnswer((_) async {});

      expect((await repo.unpublish(9)).isRight(), true);
      verify(remoteSource.delete(9)).called(1);
      verify(librarySource.clearPublicId(9)).called(1);
    });

    test('returns Left on error', () async {
      when(remoteSource.delete(any)).thenThrow(Exception('403'));
      expect((await repo.unpublish(9)).isLeft(), true);
      verifyNever(librarySource.clearPublicId(any));
    });
  });
}
