import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/admin/data/repositories/admin_repository_impl.dart';
import 'package:flutter_app/features/admin/domain/entities/admin_song_page.dart';
import 'package:flutter_app/features/admin/domain/entities/ai_config_entity.dart';
import 'package:flutter_app/features/auth/domain/entities/user_entity.dart';
import 'package:flutter_app/features/music_player/domain/entities/song_entity.dart';
import '../../../../mocks.mocks.dart';

void main() {
  late MockAdminRemoteDataSource mockRemote;
  late AdminRepositoryImpl repo;

  final user = UserEntity(
    id: 1,
    username: 'u',
    email: 'u@test.com',
    role: 'user',
    isVerified: false,
  );
  final song = SongEntity(
    id: '1',
    title: 'T',
    artist: 'A',
    duration: 100,
    uri: 'http://x/1',
    isLocal: false,
  );

  setUp(() {
    mockRemote = MockAdminRemoteDataSource();
    repo = AdminRepositoryImpl(remoteDataSource: mockRemote);
  });

  group('getAllUsers', () {
    test('Right on success', () async {
      when(mockRemote.getAllUsers()).thenAnswer((_) async => [user]);
      expect((await repo.getAllUsers()).isRight(), true);
    });
    test('Left on error', () async {
      when(mockRemote.getAllUsers()).thenThrow(Exception('x'));
      expect((await repo.getAllUsers()).isLeft(), true);
    });
  });

  group('getUnverifiedUsers', () {
    test('Right on success', () async {
      when(mockRemote.getUnverifiedUsers()).thenAnswer((_) async => [user]);
      expect((await repo.getUnverifiedUsers()).isRight(), true);
    });
    test('Left on error', () async {
      when(mockRemote.getUnverifiedUsers()).thenThrow(Exception('x'));
      expect((await repo.getUnverifiedUsers()).isLeft(), true);
    });
  });

  test('uploadUserPicture Right / Left', () async {
    when(
      mockRemote.uploadUserPicture(1, any, any),
    ).thenAnswer((_) async => user);
    expect((await repo.uploadUserPicture(1, [1], 'a.png')).isRight(), true);
    when(mockRemote.uploadUserPicture(1, any, any)).thenThrow(Exception('x'));
    expect((await repo.uploadUserPicture(1, [1], 'a.png')).isLeft(), true);
  });

  test('setRegistrationOpen Right / Left', () async {
    when(mockRemote.setRegistrationOpen(true)).thenAnswer((_) async => true);
    expect((await repo.setRegistrationOpen(true)).isRight(), true);
    when(mockRemote.setRegistrationOpen(false)).thenThrow(Exception('x'));
    expect((await repo.setRegistrationOpen(false)).isLeft(), true);
  });

  group('verifyUser', () {
    test('Right on success', () async {
      when(mockRemote.verifyUser(any)).thenAnswer((_) async => user);
      expect((await repo.verifyUser(1)).isRight(), true);
    });
    test('Left on error', () async {
      when(mockRemote.verifyUser(any)).thenThrow(Exception('x'));
      expect((await repo.verifyUser(1)).isLeft(), true);
    });
  });

  group('createUser', () {
    Future<dynamic> stub() => mockRemote.createUser(
      username: anyNamed('username'),
      email: anyNamed('email'),
      password: anyNamed('password'),
      role: anyNamed('role'),
      isVerified: anyNamed('isVerified'),
    );
    test('Right on success and forwards args', () async {
      when(stub()).thenAnswer((_) async => user);
      final result = await repo.createUser(
        username: 'n',
        email: 'e@t.com',
        password: 'rahasia',
        role: 'user',
        isVerified: true,
      );
      expect(result.isRight(), true);
      verify(
        mockRemote.createUser(
          username: 'n',
          email: 'e@t.com',
          password: 'rahasia',
          role: 'user',
          isVerified: true,
        ),
      ).called(1);
    });
    test('Left on error', () async {
      when(stub()).thenThrow(Exception('x'));
      final result = await repo.createUser(
        username: 'n',
        email: 'e@t.com',
        password: 'rahasia',
        role: 'user',
        isVerified: true,
      );
      expect(result.isLeft(), true);
    });
  });

  group('updateUser', () {
    test('Right on success and forwards args', () async {
      when(
        mockRemote.updateUser(
          any,
          username: anyNamed('username'),
          email: anyNamed('email'),
          role: anyNamed('role'),
          isVerified: anyNamed('isVerified'),
        ),
      ).thenAnswer((_) async => user);
      final result = await repo.updateUser(
        1,
        username: 'n',
        email: 'e@t.com',
        role: 'admin',
        isVerified: true,
      );
      expect(result.isRight(), true);
      verify(
        mockRemote.updateUser(
          1,
          username: 'n',
          email: 'e@t.com',
          role: 'admin',
          isVerified: true,
        ),
      ).called(1);
    });
    test('Left on error', () async {
      when(
        mockRemote.updateUser(
          any,
          username: anyNamed('username'),
          email: anyNamed('email'),
          role: anyNamed('role'),
          isVerified: anyNamed('isVerified'),
        ),
      ).thenThrow(Exception('x'));
      expect((await repo.updateUser(1, username: 'n')).isLeft(), true);
    });
  });

  group('getSongs', () {
    test('Right on success', () async {
      when(
        mockRemote.getSongs(skip: 20, limit: 20, query: 'q'),
      ).thenAnswer((_) async => AdminSongPage(songs: [song], total: 21));
      final r = await repo.getSongs(skip: 20, limit: 20, query: 'q');
      expect(r.getOrElse(() => throw 'x').total, 21);
    });
    test('Left on error', () async {
      when(
        mockRemote.getSongs(
          skip: anyNamed('skip'),
          limit: anyNamed('limit'),
          query: anyNamed('query'),
        ),
      ).thenThrow(Exception('x'));
      expect((await repo.getSongs()).isLeft(), true);
    });
  });

  group('updateSong', () {
    test('Right on success and forwards args', () async {
      when(
        mockRemote.updateSong(
          any,
          title: anyNamed('title'),
          artist: anyNamed('artist'),
          album: anyNamed('album'),
          genre: anyNamed('genre'),
        ),
      ).thenAnswer((_) async => song);
      final result = await repo.updateSong(
        1,
        title: 'T',
        artist: 'A',
        album: 'Al',
        genre: 'Pop',
      );
      expect(result.isRight(), true);
      verify(
        mockRemote.updateSong(
          1,
          title: 'T',
          artist: 'A',
          album: 'Al',
          genre: 'Pop',
        ),
      ).called(1);
    });
    test('Left on error', () async {
      when(
        mockRemote.updateSong(
          any,
          title: anyNamed('title'),
          artist: anyNamed('artist'),
          album: anyNamed('album'),
        ),
      ).thenThrow(Exception('x'));
      expect((await repo.updateSong(1, title: 'T')).isLeft(), true);
    });
  });

  group('deleteSong', () {
    test('Right on success', () async {
      when(mockRemote.deleteSong(any)).thenAnswer((_) async {});
      expect((await repo.deleteSong(1)).isRight(), true);
    });
    test('Left on error', () async {
      when(mockRemote.deleteSong(any)).thenThrow(Exception('x'));
      expect((await repo.deleteSong(1)).isLeft(), true);
    });
  });

  group('AI', () {
    const config = AiConfig(status: 'idle', providers: [], mixes: []);
    test('Right on success', () async {
      when(mockRemote.getAiConfig()).thenAnswer((_) async => config);
      when(
        mockRemote.updateAi('openai', apiKey: 'k', model: 'm', active: true),
      ).thenAnswer((_) async => config);
      when(mockRemote.runAiAnalysis()).thenAnswer((_) async => config);
      expect((await repo.getAiConfig()).isRight(), true);
      expect(
        (await repo.updateAi(
          'openai',
          apiKey: 'k',
          model: 'm',
          active: true,
        )).isRight(),
        true,
      );
      expect((await repo.runAiAnalysis()).isRight(), true);
    });
    test('Left on error', () async {
      when(mockRemote.getAiConfig()).thenThrow(Exception('x'));
      when(
        mockRemote.updateAi(
          any,
          apiKey: anyNamed('apiKey'),
          model: anyNamed('model'),
          active: anyNamed('active'),
        ),
      ).thenThrow(Exception('x'));
      when(mockRemote.runAiAnalysis()).thenThrow(Exception('x'));
      expect((await repo.getAiConfig()).isLeft(), true);
      expect((await repo.updateAi('openai')).isLeft(), true);
      expect((await repo.runAiAnalysis()).isLeft(), true);
    });
  });

  group('AI per user', () {
    const config = AiConfig(status: 'idle', providers: [], mixes: []);
    const status = AiUserStatus(id: 1, username: 'u', state: 'done');
    test('Right on success', () async {
      when(mockRemote.setAiSchedule(6)).thenAnswer((_) async => config);
      when(mockRemote.getAiUsers()).thenAnswer((_) async => [status]);
      when(mockRemote.analyzeUser(1)).thenAnswer((_) async => status);
      expect((await repo.setAiSchedule(6)).isRight(), true);
      expect((await repo.getAiUsers()).isRight(), true);
      expect((await repo.analyzeUser(1)).isRight(), true);
    });
    test('Left on error', () async {
      when(mockRemote.setAiSchedule(any)).thenThrow(Exception('x'));
      when(mockRemote.getAiUsers()).thenThrow(Exception('x'));
      when(mockRemote.analyzeUser(any)).thenThrow(Exception('x'));
      expect((await repo.setAiSchedule(6)).isLeft(), true);
      expect((await repo.getAiUsers()).isLeft(), true);
      expect((await repo.analyzeUser(1)).isLeft(), true);
    });
  });
}
