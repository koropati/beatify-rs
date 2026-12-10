import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/reading_book/data/datasources/book_remote_data_source.dart';
import '../../../../mocks.mocks.dart';

Response<dynamic> _resp(int code, [dynamic data]) => Response(
  requestOptions: RequestOptions(path: '/'),
  statusCode: code,
  data: data,
);

DioException _err(int code) => DioException(
  requestOptions: RequestOptions(path: '/'),
  response: _resp(code),
);

const _json = {
  'id': 3,
  'title': 'Buku',
  'file_url': 'https://api/books/file/3',
  'owner_id': 1,
  'owner_username': 'admin',
};

void main() {
  late MockDio dio;
  late BookRemoteDataSourceImpl ds;

  setUp(() {
    dio = MockDio();
    ds = BookRemoteDataSourceImpl(
      dio: dio,
      readBrowserFile: (dir, name) async => [1, 2, 3],
    );
  });

  test('getPublicBooks parses /books', () async {
    when(dio.get('/books')).thenAnswer((_) async => _resp(200, [_json]));
    final books = await ds.getPublicBooks();
    expect(books.single.ownerUsername, 'admin');
  });

  test('upload sends title + pdf_file from a device file', () async {
    final dir = await Directory.systemTemp.createTemp('beatify_book');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/a.pdf';
    await File(path).writeAsBytes([37, 80, 68, 70]);
    when(
      dio.post('/books/upload', data: anyNamed('data')),
    ).thenAnswer((_) async => _resp(200, _json));

    final book = await ds.upload(title: 'Buku', filePath: path);

    expect(book.id, 3);
    final form =
        verify(
              dio.post('/books/upload', data: captureAnyNamed('data')),
            ).captured.single
            as FormData;
    expect(
      (form.fields.single.key, form.fields.single.value),
      ('title', 'Buku'),
    );
    expect(form.files.single.key, 'pdf_file');
  });

  test('upload reads browser storage for opfs: paths', () async {
    when(
      dio.post('/books/upload', data: anyNamed('data')),
    ).thenAnswer((_) async => _resp(200, _json));

    await ds.upload(title: 'Buku', filePath: 'opfs:books/a.pdf');

    final form =
        verify(
              dio.post('/books/upload', data: captureAnyNamed('data')),
            ).captured.single
            as FormData;
    expect(form.files.single.value.filename, 'a.pdf');
    expect(form.files.single.value.length, 3);
  });

  test('delete calls DELETE /books/{id}', () async {
    when(dio.delete('/books/3')).thenAnswer((_) async => _resp(200));
    await ds.delete(3);
    verify(dio.delete('/books/3')).called(1);
  });

  test('delete ignores 404 (already removed)', () async {
    when(dio.delete('/books/3')).thenThrow(_err(404));
    await ds.delete(3);
  });

  test('delete rethrows other errors', () async {
    when(dio.delete('/books/3')).thenThrow(_err(403));
    expect(() => ds.delete(3), throwsA(isA<DioException>()));
  });
}
