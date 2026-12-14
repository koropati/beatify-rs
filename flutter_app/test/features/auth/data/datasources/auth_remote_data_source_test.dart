import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/auth/data/datasources/auth_remote_data_source.dart';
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

final _userJson = {
  'id': 1,
  'username': 'u',
  'email': 'u@test.com',
  'role': 'user',
  'is_verified': false,
};

void main() {
  late MockDio dio;
  late AuthRemoteDataSourceImpl ds;

  setUp(() {
    dio = MockDio();
    ds = AuthRemoteDataSourceImpl(dio: dio);
  });

  test('getCaptcha decodes the PNG data URI', () async {
    when(dio.get('/auth/captcha')).thenAnswer(
      (_) async => _resp(200, {
        'captcha_id': 'c1',
        'image': 'data:image/png;base64,iVBORw0KGgo=',
      }),
    );
    final c = await ds.getCaptcha();
    expect(c.id, 'c1');
    expect(c.image.take(4), [0x89, 0x50, 0x4E, 0x47]);
  });

  test('login sends captcha fields', () async {
    when(
      dio.post(any, data: anyNamed('data')),
    ).thenAnswer((_) async => _resp(200, {'access_token': 'tok'}));
    await ds.login('u', 'p', captchaId: 'c1', captchaAnswer: 'AB2CD');
    final form =
        verify(
              dio.post('/auth/login', data: captureAnyNamed('data')),
            ).captured.single
            as FormData;
    expect(Map.fromEntries(form.fields), {
      'username': 'u',
      'password': 'p',
      'captcha_id': 'c1',
      'captcha_answer': 'AB2CD',
    });
  });

  test('getRegistrationOpen reads /settings', () async {
    when(
      dio.get('/settings'),
    ).thenAnswer((_) async => _resp(200, {'registration_open': true}));
    expect(await ds.getRegistrationOpen(), isTrue);
    when(
      dio.get('/settings'),
    ).thenAnswer((_) async => _resp(200, {'registration_open': false}));
    expect(await ds.getRegistrationOpen(), isFalse);
  });

  group('login', () {
    test('returns access_token on 200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, {'access_token': 'tok'}));
      expect(
        await ds.login('u', 'p', captchaId: 'c', captchaAnswer: 'A'),
        'tok',
      );
    });

    test('throws on non-200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(500));
      expect(
        () => ds.login('u', 'p', captchaId: 'c', captchaAnswer: 'A'),
        throwsA(isA<Exception>()),
      );
    });

    test('throws with detail on DioException', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenThrow(_dioErr('Bad creds'));
      expect(
        () => ds.login('u', 'p', captchaId: 'c', captchaAnswer: 'A'),
        throwsA(predicate((e) => '$e'.contains('Bad creds'))),
      );
    });
  });

  group('register', () {
    test('returns UserEntity on 200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _userJson));
      final user = await ds.register('u', 'u@test.com', 'p');
      expect(user.username, 'u');
    });

    test('throws on non-200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(400));
      expect(() => ds.register('u', 'e', 'p'), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenThrow(_dioErr('Email taken'));
      expect(
        () => ds.register('u', 'e', 'p'),
        throwsA(predicate((e) => '$e'.contains('Email taken'))),
      );
    });
  });

  group('getCurrentUser', () {
    test('returns UserEntity on 200', () async {
      when(dio.get(any)).thenAnswer((_) async => _resp(200, _userJson));
      final user = await ds.getCurrentUser();
      expect(user.id, 1);
    });

    test('throws on non-200', () async {
      when(dio.get(any)).thenAnswer((_) async => _resp(401));
      expect(() => ds.getCurrentUser(), throwsA(isA<Exception>()));
    });

    test('throws when dio throws', () async {
      when(dio.get(any)).thenThrow(Exception('boom'));
      expect(() => ds.getCurrentUser(), throwsA(isA<Exception>()));
    });
  });

  group('updateProfile', () {
    test('returns UserEntity on 200', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _userJson));
      final user = await ds.updateProfile('newname');
      expect(user.email, 'u@test.com');
    });

    test('sends email in payload when provided', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _userJson));
      await ds.updateProfile('newname', email: 'new@test.com');
      final data =
          verify(dio.put(any, data: captureAnyNamed('data'))).captured.single
              as Map;
      expect(data['email'], 'new@test.com');
      expect(data['username'], 'newname');
    });

    test('omits email when empty', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _userJson));
      await ds.updateProfile('newname', email: '');
      final data =
          verify(dio.put(any, data: captureAnyNamed('data'))).captured.single
              as Map;
      expect(data.containsKey('email'), false);
    });

    test('throws on non-200', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(400));
      expect(() => ds.updateProfile('x'), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenThrow(_dioErr('Username taken'));
      expect(
        () => ds.updateProfile('x'),
        throwsA(predicate((e) => '$e'.contains('Username taken'))),
      );
    });
  });

  group('uploadProfilePicture', () {
    const bytes = [1, 2, 3, 4];

    test('returns UserEntity on 2xx and sends image content type', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _userJson));
      final user = await ds.uploadProfilePicture(bytes, 'avatar.JPG');
      expect(user.id, 1);
      final form =
          verify(dio.post(any, data: captureAnyNamed('data'))).captured.single
              as FormData;
      final file = form.files.single;
      expect(file.key, 'file');
      expect(file.value.filename, 'avatar.JPG');
      expect(file.value.contentType.toString(), 'image/jpeg');
    });

    test('keeps other extensions as image subtype', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, _userJson));
      await ds.uploadProfilePicture(bytes, 'a.png');
      final form =
          verify(dio.post(any, data: captureAnyNamed('data'))).captured.single
              as FormData;
      expect(form.files.single.value.contentType.toString(), 'image/png');
    });

    test('throws on non-2xx', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(500));
      expect(
        () => ds.uploadProfilePicture(bytes, 'a.png'),
        throwsA(isA<Exception>()),
      );
    });

    test('throws with detail on DioException', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenThrow(_dioErr('Not an image'));
      expect(
        () => ds.uploadProfilePicture(bytes, 'a.png'),
        throwsA(predicate((e) => '$e'.contains('Not an image'))),
      );
    });
  });

  group('mcp token', () {
    test('create returns token', () async {
      when(
        dio.post('/users/me/mcp-token'),
      ).thenAnswer((_) async => _resp(200, {'token': 'bfy_x'}));
      expect(await ds.createMcpToken(), 'bfy_x');
    });

    test('create throws with detail on DioException', () async {
      when(dio.post('/users/me/mcp-token')).thenThrow(_dioErr('nope'));
      expect(
        () => ds.createMcpToken(),
        throwsA(predicate((e) => '$e'.contains('nope'))),
      );
    });

    test('revoke calls DELETE', () async {
      when(
        dio.delete('/users/me/mcp-token'),
      ).thenAnswer((_) async => _resp(200));
      await ds.revokeMcpToken();
      verify(dio.delete('/users/me/mcp-token')).called(1);
    });

    test('revoke throws with detail on DioException', () async {
      when(dio.delete('/users/me/mcp-token')).thenThrow(_dioErr('gone'));
      expect(
        () => ds.revokeMcpToken(),
        throwsA(predicate((e) => '$e'.contains('gone'))),
      );
    });
  });

  group('changePassword', () {
    test('completes on 200', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200));
      await ds.changePassword('old', 'new');
    });

    test('throws on non-200', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(400));
      expect(() => ds.changePassword('old', 'new'), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(
        dio.put(any, data: anyNamed('data')),
      ).thenThrow(_dioErr('Wrong password'));
      expect(
        () => ds.changePassword('old', 'new'),
        throwsA(predicate((e) => '$e'.contains('Wrong password'))),
      );
    });
  });

  group('forgotPassword', () {
    test('returns token on 200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200, {'token': '123456'}));
      expect(await ds.forgotPassword('u@test.com'), '123456');
    });

    test('throws on non-200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(500));
      expect(() => ds.forgotPassword('e'), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenThrow(_dioErr('Server error'));
      expect(
        () => ds.forgotPassword('e'),
        throwsA(predicate((e) => '$e'.contains('Server error'))),
      );
    });
  });

  group('resetPassword', () {
    test('completes on 200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(200));
      await ds.resetPassword('123456', 'newpass');
    });

    test('throws on non-200', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenAnswer((_) async => _resp(400));
      expect(() => ds.resetPassword('t', 'p'), throwsA(isA<Exception>()));
    });

    test('throws with detail on DioException', () async {
      when(
        dio.post(any, data: anyNamed('data')),
      ).thenThrow(_dioErr('Token expired'));
      expect(
        () => ds.resetPassword('t', 'p'),
        throwsA(predicate((e) => '$e'.contains('Token expired'))),
      );
    });
  });
}
