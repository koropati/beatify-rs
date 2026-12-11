import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/admin/data/datasources/admin_remote_data_source.dart';
import '../../../../mocks.mocks.dart';

Response<dynamic> _resp(int code, [dynamic data]) => Response(
  requestOptions: RequestOptions(path: '/'),
  statusCode: code,
  data: data,
);

DioException _dioErr([String? detail]) => DioException(
  requestOptions: RequestOptions(path: '/'),
  response: detail == null
      ? null
      : Response(
          requestOptions: RequestOptions(path: '/'),
          data: {'detail': detail},
        ),
);

Map<String, dynamic> _user(int id, String name) => {
  'id': id,
  'username': name,
  'email': '$name@test.com',
  'role': 'user',
  'is_verified': false,
};

Map<String, dynamic> _song(int id) => {
  'id': id,
  'title': 'Song $id',
  'artist': 'Artist',
  'album': null,
  'duration': 100,
  'file_url': 'http://localhost:8000/api/songs/stream/$id',
  'cover_image_url': null,
};

void main() {
  late MockDio dio;
  late AdminRemoteDataSourceImpl ds;

  setUp(() {
    dio = MockDio();
    ds = AdminRemoteDataSourceImpl(dio: dio);
  });

  group('getAllUsers', () {
    test('returns users on 200', () async {
      when(
        dio.get(any),
      ).thenAnswer((_) async => _resp(200, [_user(1, 'a'), _user(2, 'b')]));
      final users = await ds.getAllUsers();
      expect(users.length, 2);
      expect(users.first.username, 'a');
    });

    test('throws on non-200', () async {
      when(dio.get(any)).thenAnswer((_) async => _resp(500));
      expect(() => ds.getAllUsers(), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(dio.get(any)).thenThrow(_dioErr('nope'));
      expect(
        () => ds.getAllUsers(),
        throwsA(predicate((e) => '$e'.contains('nope'))),
      );
    });
  });

  group('getUnverifiedUsers', () {
    test('returns users on 200', () async {
      when(dio.get(any)).thenAnswer((_) async => _resp(200, [_user(2, 'b')]));
      final users = await ds.getUnverifiedUsers();
      expect(users.single.username, 'b');
    });

    test('throws on non-200', () async {
      when(dio.get(any)).thenAnswer((_) async => _resp(403));
      expect(() => ds.getUnverifiedUsers(), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(dio.get(any)).thenThrow(_dioErr('forbidden'));
      expect(
        () => ds.getUnverifiedUsers(),
        throwsA(predicate((e) => '$e'.contains('forbidden'))),
      );
    });
  });

  group('uploadUserPicture', () {
    test('posts image as multipart to admin endpoint', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _user(2, 'b')));
      final u = await ds.uploadUserPicture(2, [1, 2, 3], 'foto.JPG');
      expect(u.id, 2);
      final form =
          verify(
                dio.post(
                  '/admin/users/2/picture',
                  data: captureAnyNamed('data'),
                ),
              ).captured.single
              as FormData;
      final file = form.files.single;
      expect((file.key, file.value.filename), ('file', 'foto.JPG'));
      expect(file.value.contentType.toString(), 'image/jpeg');
    });

    test('throws with detail on DioException', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenThrow(_dioErr('Not an image'));
      expect(
        () => ds.uploadUserPicture(2, [1], 'a.png'),
        throwsA(predicate((e) => '$e'.contains('Not an image'))),
      );
    });
  });

  group('setRegistrationOpen', () {
    test('puts setting and returns saved value', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, {'registration_open': true}));
      expect(await ds.setRegistrationOpen(true), isTrue);
      expect(
        verify(
          dio.put('/admin/settings', data: captureAnyNamed('data')),
        ).captured.single,
        {'registration_open': true},
      );
    });

    test('throws with detail on DioException', () async {
      when(dio.put(any, data: anyNamed('data'))).thenThrow(_dioErr('nope'));
      expect(
        () => ds.setRegistrationOpen(false),
        throwsA(predicate((e) => '$e'.contains('nope'))),
      );
    });
  });

  group('verifyUser', () {
    test('returns user on 200', () async {
      when(dio.put(any)).thenAnswer((_) async => _resp(200, _user(2, 'b')));
      final user = await ds.verifyUser(2);
      expect(user.id, 2);
    });

    test('throws on non-200', () async {
      when(dio.put(any)).thenAnswer((_) async => _resp(404));
      expect(() => ds.verifyUser(2), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(dio.put(any)).thenThrow(_dioErr('not found'));
      expect(
        () => ds.verifyUser(2),
        throwsA(predicate((e) => '$e'.contains('not found'))),
      );
    });
  });

  group('createUser', () {
    Future<void> create() => ds.createUser(
      username: 'budi',
      email: 'b@t.com',
      password: 'rahasia',
      role: 'user',
      isVerified: true,
    );

    test('posts all fields and returns user on 200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _user(3, 'budi')));
      final user = await ds.createUser(
        username: 'budi',
        email: 'b@t.com',
        password: 'rahasia',
        role: 'admin',
        isVerified: false,
      );
      expect(user.username, 'budi');
      final captured =
          verify(
                dio.post('/admin/users', data: captureAnyNamed('data')),
              ).captured.single
              as Map;
      expect(captured, {
        'username': 'budi',
        'email': 'b@t.com',
        'password': 'rahasia',
        'role': 'admin',
        'is_verified': false,
      });
    });

    test('throws on non-200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(400));
      expect(create, throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(dio.post(any, data: anyNamed('data'))).thenThrow(_dioErr('taken'));
      expect(create, throwsA(predicate((e) => '$e'.contains('taken'))));
    });
  });

  group('updateUser', () {
    test('returns user on 200 and sends only provided fields', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _user(2, 'edited')));
      final user = await ds.updateUser(
        2,
        username: 'edited',
        role: 'admin',
        isVerified: true,
      );
      expect(user.username, 'edited');
      final data =
          verify(dio.put(any, data: captureAnyNamed('data'))).captured.single
              as Map;
      expect(data['username'], 'edited');
      expect(data['role'], 'admin');
      expect(data['is_verified'], true);
      expect(data.containsKey('email'), false);
    });

    test('omits empty email', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _user(2, 'b')));
      await ds.updateUser(2, email: '');
      final data =
          verify(dio.put(any, data: captureAnyNamed('data'))).captured.single
              as Map;
      expect(data.containsKey('email'), false);
    });

    test('throws on non-200', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(400));
      expect(() => ds.updateUser(2, username: 'x'), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(dio.put(any, data: anyNamed('data'))).thenThrow(_dioErr('taken'));
      expect(
        () => ds.updateUser(2, username: 'x'),
        throwsA(predicate((e) => '$e'.contains('taken'))),
      );
    });
  });

  group('getSongs', () {
    test('sends paging/query and reads total header', () async {
      when(
        dio.get(
          '/admin/songs',
          queryParameters: {'skip': 20, 'limit': 20, 'q': 'pop'},
        ),
      ).thenAnswer(
        (_) async => Response(
          requestOptions: RequestOptions(path: '/'),
          statusCode: 200,
          data: [_song(1), _song(2)],
          headers: Headers.fromMap({
            'x-total-count': ['42'],
          }),
        ),
      );
      final page = await ds.getSongs(skip: 20, query: 'pop');
      expect(page.songs.map((s) => s.id), ['1', '2']);
      expect(page.total, 42);
    });

    test(
      'without total header, total = skip + count; no q when empty',
      () async {
        when(
          dio.get('/admin/songs', queryParameters: {'skip': 0, 'limit': 20}),
        ).thenAnswer((_) async => _resp(200, [_song(1)]));
        expect((await ds.getSongs()).total, 1);
      },
    );

    test('throws on non-200', () async {
      when(
        dio.get(any, queryParameters: anyNamed('queryParameters')),
      ).thenAnswer((_) async => _resp(500));
      expect(() => ds.getSongs(), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(
        dio.get(any, queryParameters: anyNamed('queryParameters')),
      ).thenThrow(_dioErr('boom'));
      expect(
        () => ds.getSongs(),
        throwsA(predicate((e) => '$e'.contains('boom'))),
      );
    });
  });

  group('updateSong', () {
    test('returns song on 200', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _song(1)));
      final song = await ds.updateSong(
        1,
        title: 'New',
        artist: 'A',
        album: 'Al',
        genre: 'Pop',
      );
      expect(song.id, '1');
      final data =
          verify(dio.put(any, data: captureAnyNamed('data'))).captured.single
              as Map;
      expect(data['title'], 'New');
      expect(data['genre'], 'Pop');
    });

    test('throws on non-200', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(404));
      expect(() => ds.updateSong(1, title: 'x'), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(dio.put(any, data: anyNamed('data'))).thenThrow(_dioErr('missing'));
      expect(
        () => ds.updateSong(1, title: 'x'),
        throwsA(predicate((e) => '$e'.contains('missing'))),
      );
    });
  });

  group('deleteSong', () {
    test('completes on 2xx', () async {
      when(
        dio.delete(any),
      ).thenAnswer((_) async => _resp(200, {'message': 'ok'}));
      await ds.deleteSong(1);
    });

    test('throws on non-2xx', () async {
      when(dio.delete(any)).thenAnswer((_) async => _resp(500));
      expect(() => ds.deleteSong(1), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(dio.delete(any)).thenThrow(_dioErr('not found'));
      expect(
        () => ds.deleteSong(1),
        throwsA(predicate((e) => '$e'.contains('not found'))),
      );
    });
  });

  final aiJson = {
    'active': null,
    'status': 'idle',
    'providers': [],
    'mixes': [],
  };

  group('getAiConfig', () {
    test('returns config', () async {
      when(dio.get('/admin/ai')).thenAnswer((_) async => _resp(200, aiJson));
      expect((await ds.getAiConfig()).status, 'idle');
    });
    test('throws with detail on DioException', () async {
      when(dio.get('/admin/ai')).thenThrow(_dioErr('nope'));
      expect(
        ds.getAiConfig(),
        throwsA(predicate((e) => '$e'.contains('nope'))),
      );
    });
    test('throws default message without detail', () async {
      when(dio.get('/admin/ai')).thenThrow(_dioErr());
      expect(
        ds.getAiConfig(),
        throwsA(predicate((e) => '$e'.contains('Error loading AI settings'))),
      );
    });
  });

  group('updateAi', () {
    test('sends only provided fields', () async {
      when(
        dio.put('/admin/ai', data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, {...aiJson, 'active': 'openai'}));
      final c = await ds.updateAi('openai', apiKey: 'k', active: true);
      expect(c.active, 'openai');
      verify(
        dio.put(
          '/admin/ai',
          data: {'provider': 'openai', 'api_key': 'k', 'active': true},
        ),
      );
      await ds.updateAi('openai', model: 'm');
      verify(dio.put('/admin/ai', data: {'provider': 'openai', 'model': 'm'}));
    });
    test('throws with detail on DioException', () async {
      when(
        dio.put('/admin/ai', data: anyNamed('data')),
      ).thenThrow(_dioErr('API key is required'));
      expect(
        ds.updateAi('openai', active: true),
        throwsA(predicate((e) => '$e'.contains('API key is required'))),
      );
    });
    test('throws default message without detail', () async {
      when(dio.put('/admin/ai', data: anyNamed('data'))).thenThrow(_dioErr());
      expect(
        ds.updateAi('openai'),
        throwsA(predicate((e) => '$e'.contains('Error saving AI settings'))),
      );
    });
  });

  group('runAiAnalysis', () {
    test('returns config', () async {
      when(
        dio.post('/admin/ai/analyze'),
      ).thenAnswer((_) async => _resp(200, {...aiJson, 'status': 'running'}));
      expect((await ds.runAiAnalysis()).running, true);
    });
    test('throws with detail on DioException', () async {
      when(
        dio.post('/admin/ai/analyze'),
      ).thenThrow(_dioErr('No active AI provider'));
      expect(
        ds.runAiAnalysis(),
        throwsA(predicate((e) => '$e'.contains('No active AI provider'))),
      );
    });
    test('throws default message without detail', () async {
      when(dio.post('/admin/ai/analyze')).thenThrow(_dioErr());
      expect(
        ds.runAiAnalysis(),
        throwsA(predicate((e) => '$e'.contains('Error starting analysis'))),
      );
    });
  });

  group('setAiSchedule', () {
    test('puts interval', () async {
      when(
        dio.put('/admin/ai/schedule', data: {'auto_hours': 24}),
      ).thenAnswer((_) async => _resp(200, {...aiJson, 'auto_hours': 24}));
      expect((await ds.setAiSchedule(24)).autoHours, 24);
    });
    test('throws with detail / default', () async {
      when(
        dio.put('/admin/ai/schedule', data: anyNamed('data')),
      ).thenThrow(_dioErr('bad'));
      expect(
        ds.setAiSchedule(1),
        throwsA(predicate((e) => '$e'.contains('bad'))),
      );
      when(
        dio.put('/admin/ai/schedule', data: anyNamed('data')),
      ).thenThrow(_dioErr());
      expect(
        ds.setAiSchedule(1),
        throwsA(predicate((e) => '$e'.contains('Error saving schedule'))),
      );
    });
  });

  group('getAiUsers', () {
    test('returns statuses', () async {
      when(dio.get('/admin/ai/users')).thenAnswer(
        (_) async => _resp(200, [
          {'id': 1, 'username': 'u', 'state': 'done'},
        ]),
      );
      expect((await ds.getAiUsers()).single.state, 'done');
    });
    test('throws with detail / default', () async {
      when(dio.get('/admin/ai/users')).thenThrow(_dioErr('nope'));
      expect(ds.getAiUsers(), throwsA(predicate((e) => '$e'.contains('nope'))));
      when(dio.get('/admin/ai/users')).thenThrow(_dioErr());
      expect(
        ds.getAiUsers(),
        throwsA(predicate((e) => '$e'.contains('Error loading users'))),
      );
    });
  });

  group('analyzeUser', () {
    test('returns status', () async {
      when(dio.post('/admin/ai/users/1/analyze')).thenAnswer(
        (_) async => _resp(200, {'id': 1, 'username': 'u', 'state': 'running'}),
      );
      expect((await ds.analyzeUser(1)).running, true);
    });
    test('throws with detail / default', () async {
      when(dio.post('/admin/ai/users/1/analyze')).thenThrow(_dioErr('busy'));
      expect(
        ds.analyzeUser(1),
        throwsA(predicate((e) => '$e'.contains('busy'))),
      );
      when(dio.post('/admin/ai/users/1/analyze')).thenThrow(_dioErr());
      expect(
        ds.analyzeUser(1),
        throwsA(predicate((e) => '$e'.contains('Error starting analysis'))),
      );
    });
  });
}
