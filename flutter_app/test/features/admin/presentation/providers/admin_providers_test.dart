import 'package:dartz/dartz.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:flutter_app/features/admin/domain/entities/admin_song_page.dart';
import 'package:flutter_app/features/admin/domain/entities/ai_config_entity.dart';
import 'package:flutter_app/features/admin/presentation/providers/admin_providers.dart';
import 'package:flutter_app/features/auth/domain/entities/user_entity.dart';
import 'package:flutter_app/features/auth/presentation/providers/auth_providers.dart';
import 'package:flutter_app/features/music_player/domain/entities/song_entity.dart';
import '../../../../mocks.mocks.dart';

void main() {
  late MockAdminRepositoryImpl mockRepo;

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
    mockRepo = MockAdminRepositoryImpl();
  });

  ProviderContainer makeContainer() => ProviderContainer(
    overrides: [
      adminRepositoryProvider.overrideWithValue(mockRepo),
      currentUserIdProvider.overrideWithValue(99),
    ],
  );

  group('allUsersProvider', () {
    test('returns users on success', () async {
      when(mockRepo.getAllUsers()).thenAnswer((_) async => Right([user]));
      final container = makeContainer();
      addTearDown(container.dispose);
      final result = await container.read(allUsersProvider.future);
      expect(result.single.username, 'u');
    });

    test('excludes the signed-in user', () async {
      final me = UserEntity(
        id: 99,
        username: 'me',
        email: 'me@test.com',
        role: 'admin',
        isVerified: true,
      );
      when(mockRepo.getAllUsers()).thenAnswer((_) async => Right([me, user]));
      final container = makeContainer();
      addTearDown(container.dispose);
      final result = await container.read(allUsersProvider.future);
      expect(result.map((u) => u.id), [1]);
    });

    test('throws on failure', () async {
      when(
        mockRepo.getAllUsers(),
      ).thenAnswer((_) async => Left(Exception('boom')));
      final container = makeContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(allUsersProvider.future),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('unverifiedUsersProvider', () {
    test('returns users on success', () async {
      when(
        mockRepo.getUnverifiedUsers(),
      ).thenAnswer((_) async => Right([user]));
      final container = makeContainer();
      addTearDown(container.dispose);
      final result = await container.read(unverifiedUsersProvider.future);
      expect(result.length, 1);
    });

    test('throws on failure', () async {
      when(
        mockRepo.getUnverifiedUsers(),
      ).thenAnswer((_) async => Left(Exception('boom')));
      final container = makeContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(unverifiedUsersProvider.future),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('adminSongsProvider', () {
    test('requests the page for the given index and query', () async {
      when(
        mockRepo.getSongs(skip: 40, limit: adminSongsPageSize, query: 'pop'),
      ).thenAnswer((_) async => Right(AdminSongPage(songs: [song], total: 41)));
      final container = makeContainer();
      addTearDown(container.dispose);
      final page = await container.read(
        adminSongsProvider((page: 2, query: 'pop')).future,
      );
      expect((page.songs.single.id, page.total), ('1', 41));
    });

    test('throws on failure', () async {
      when(
        mockRepo.getSongs(
          skip: anyNamed('skip'),
          limit: anyNamed('limit'),
          query: anyNamed('query'),
        ),
      ).thenAnswer((_) async => Left(Exception('boom')));
      final container = makeContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(adminSongsProvider((page: 0, query: '')).future),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('provider wiring', () {
    test('data source and repository build', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(adminRemoteDataSourceProvider), isNotNull);
      expect(container.read(adminRepositoryProvider), isNotNull);
    });
  });

  group('aiConfigProvider', () {
    test('returns config on success', () async {
      when(mockRepo.getAiConfig()).thenAnswer(
        (_) async =>
            const Right(AiConfig(status: 'done', providers: [], mixes: [])),
      );
      final container = makeContainer();
      addTearDown(container.dispose);
      expect((await container.read(aiConfigProvider.future)).status, 'done');
    });
    test('throws on failure', () async {
      when(
        mockRepo.getAiConfig(),
      ).thenAnswer((_) async => Left(Exception('boom')));
      final container = makeContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(aiConfigProvider.future),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('aiUsersProvider', () {
    test('returns statuses on success', () async {
      when(mockRepo.getAiUsers()).thenAnswer(
        (_) async =>
            const Right([AiUserStatus(id: 1, username: 'u', state: 'idle')]),
      );
      final container = makeContainer();
      addTearDown(container.dispose);
      expect(
        (await container.read(aiUsersProvider.future)).single.username,
        'u',
      );
    });
    test('throws on failure', () async {
      when(
        mockRepo.getAiUsers(),
      ).thenAnswer((_) async => Left(Exception('boom')));
      final container = makeContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(aiUsersProvider.future),
        throwsA(isA<Exception>()),
      );
    });
  });
}
