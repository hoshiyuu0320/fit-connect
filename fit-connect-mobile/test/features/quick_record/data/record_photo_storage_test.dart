import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show StorageException, SupabaseStorageClient;

import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/services/storage_service.dart';

/// SupabaseRecordPhotoStorage が、ログイン中のユーザーのフォルダ（決めたパスへ上げるときはそのパス）で
/// StorageService の関数を呼ぶかのテスト。上げる・消す関数とユーザーの id を差し替える（Supabase には出ない）。
///
/// 後半は StorageService.uploadImageToPath（決めたパスへ上げる。同じパスにもうあれば成功）のテスト。
/// 重複の判定と、本物の storage_client（pubspec.lock の版）から Storage API の代わりのサーバー（ループバック）へ
/// 上げて、Storage API の応答がどの例外・どの値になり、成功か失敗かを確かめる
void main() {
  // 中身は読まない（上げる関数は偽物）
  final file = File('meal.jpg');
  late List<String> calls;

  setUp(() => calls = []);

  SupabaseRecordPhotoStorage storage({
    String? userId = 'user-1',
    String? Function(String folder)? uploaded,
    Object? uploadToPathError,
    bool deleted = true,
    Object? deleteError,
  }) {
    final upload = uploaded ?? (folder) => '$folder/photo.jpg';
    return SupabaseRecordPhotoStorage(
      currentUserId: () => userId,
      uploadImage: (file, userId) async {
        calls.add('uploadImage ${file.path} $userId');
        return upload(userId);
      },
      uploadAiImage: (file, userId) async {
        calls.add('uploadAiImage ${file.path} $userId');
        return upload('$userId/ai');
      },
      uploadImageToPath: (file, path) async {
        calls.add('uploadImageToPath ${file.path} $path');
        if (uploadToPathError != null) throw uploadToPathError;
      },
      deleteByPath: (bucket, path) async {
        calls.add('deleteByPath $bucket $path');
        if (deleteError != null) throw deleteError;
        return deleted;
      },
    );
  }

  test('記録の写真は、ログイン中のユーザーのフォルダへ上げる（StorageService.uploadImage）', () async {
    expect(await storage().upload(file), 'user-1/photo.jpg');
    expect(calls, ['uploadImage meal.jpg user-1']);
  });

  test('推定に使う写真は、チャットの推定と同じ ai のフォルダへ上げる（StorageService.uploadAiImage）',
      () async {
    expect(await storage().uploadForEstimate(file), 'user-1/ai/photo.jpg');
    expect(calls, ['uploadAiImage meal.jpg user-1']);
  });

  test('上がらなかったときは null（例外は投げない）', () async {
    final failing = storage(uploaded: (_) => null);

    expect(await failing.upload(file), isNull);
    expect(await failing.uploadForEstimate(file), isNull);
  });

  test('ログインしていなければ、上げずに null（写真のフォルダが決まらない）', () async {
    final signedOut = storage(userId: null);

    expect(await signedOut.upload(file), isNull);
    expect(await signedOut.uploadForEstimate(file), isNull);
    expect(calls, isEmpty);
  });

  test('写真は message-photos のバケットから消す。消せなくても（false・例外）投げない', () async {
    await storage().delete('user-1/a.jpg');
    await storage(deleted: false).delete('user-1/b.jpg');
    await storage(deleteError: StateError('network')).delete('user-1/c.jpg');

    expect(StorageService.bucketName, 'message-photos');
    expect(calls, [
      'deleteByPath message-photos user-1/a.jpg',
      'deleteByPath message-photos user-1/b.jpg',
      'deleteByPath message-photos user-1/c.jpg',
    ]);
  });

  test(
      '決めたパスへ上げるときは、そのパスのまま StorageService.uploadImageToPath を呼ぶ'
      '（フォルダを足さない。何度呼んでも同じパス）', () async {
    final photos = storage();

    await photos.uploadToPath(file, 'user-1/photo-id.jpg');
    await photos.uploadToPath(file, 'user-1/photo-id.jpg');

    expect(calls, [
      'uploadImageToPath meal.jpg user-1/photo-id.jpg',
      'uploadImageToPath meal.jpg user-1/photo-id.jpg',
    ]);
  });

  test('決めたパスへ上げられなかったとき（拒否・時間切れ）は、その例外をそのまま投げる（null にしない）', () async {
    const rejected = StorageException(
      'new row violates row-level security policy',
      statusCode: '403',
      error: 'Unauthorized',
    );
    final timedOut = TimeoutException(
      'upload',
      StorageService.messageImageUploadTimeout,
    );

    await expectLater(
      storage(uploadToPathError: rejected).uploadToPath(file, 'user-1/a.jpg'),
      throwsA(same(rejected)),
    );
    await expectLater(
      storage(uploadToPathError: timedOut).uploadToPath(file, 'user-1/b.jpg'),
      throwsA(same(timedOut)),
    );
  });

  group('StorageService.isDuplicateUploadError（同じパスにもうあるか）', () {
    bool isDuplicate(Object error) =>
        StorageService.isDuplicateUploadError(error);

    test(
        'storage_client 2.4.1 が Storage API の重複（HTTP 400・本文の statusCode "409"）から作る値は重複',
        () {
      expect(
        isDuplicate(const StorageException(
          'The resource already exists',
          statusCode: '409',
          error: 'Duplicate',
        )),
        isTrue,
      );
    });

    test('版の違い: 本文に statusCode が無く HTTP の 400 でも、error が Duplicate なら重複', () {
      expect(
        isDuplicate(const StorageException(
          'The resource already exists',
          statusCode: '400',
          error: 'Duplicate',
        )),
        isTrue,
      );
    });

    test('版の違い: error が重複の code の名前でも、409 で already exists なら重複', () {
      expect(
        isDuplicate(const StorageException(
          'The resource already exists',
          statusCode: '409',
          error: 'KeyAlreadyExists',
        )),
        isTrue,
      );
      expect(
        isDuplicate(const StorageException(
          'The resource already exists',
          statusCode: '409',
        )),
        isTrue,
      );
    });

    test('409 でも重複でないもの・拒否・大きすぎ・サーバーの失敗・ストレージの例外でないものは重複ではない', () {
      const notDuplicates = <Object>[
        // 409 だけでは重複とみない（上がっていない写真を上がったとみない）
        StorageException(
          'The resource could not be updated or removed due to a foreign key constraint',
          statusCode: '409',
          error: 'ResourceReferenced',
        ),
        StorageException(
          'new row violates row-level security policy',
          statusCode: '403',
          error: 'Unauthorized',
        ),
        StorageException(
          'The object exceeded the maximum allowed size',
          statusCode: '413',
          error: 'Payload too large',
        ),
        StorageException('<html>Bad Gateway</html>', statusCode: '502'),
      ];
      for (final error in notDuplicates) {
        expect(isDuplicate(error), isFalse, reason: '$error');
      }
      expect(isDuplicate(const SocketException('Connection refused')), isFalse);
      expect(isDuplicate(TimeoutException('upload')), isFalse);
      expect(isDuplicate(StateError('The resource already exists')), isFalse);
    });
  });

  group(
      'StorageService.uploadImageToPath（本物の storage_client から、Storage API の代わりのサーバーへ）',
      () {
    late Directory dir;
    late File photo;
    late _FakeStorageApi api;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('record_photo_storage_test');
      photo = File('${dir.path}/photo.jpg')
        ..writeAsBytesSync(const [0xFF, 0xD8, 0xFF, 0xD9]);
      api = await _FakeStorageApi.start();
    });

    tearDown(() async {
      await api.close();
      dir.deleteSync(recursive: true);
    });

    Future<void> upload({
      Duration timeout = StorageService.messageImageUploadTimeout,
    }) =>
        StorageService.uploadImageToPathWith(
          api.client,
          photo,
          'user-1/photo-id.jpg',
          timeout: timeout,
        );

    // storage-api v1.79.36 の重複の応答の本文（4xx は HTTP では 400 にまとめ、本当の状態は本文の statusCode）
    const duplicateBody = {
      'statusCode': '409',
      'code': 'KeyAlreadyExists',
      'error': 'Duplicate',
      'message': 'The resource already exists',
    };

    test('決めたパスへ、message-photos のバケットに上書きせず（x-upsert: false）上げる', () async {
      await upload();

      expect(api.requests, [
        'POST /object/message-photos/user-1/photo-id.jpg x-upsert:false',
      ]);
    });

    test(
        '判定の前提: storage_client（pubspec.lock の版）は、重複の応答（HTTP 400）を'
        ' statusCode "409"・error "Duplicate" の StorageException にする', () async {
      api
        ..status = 400
        ..body = duplicateBody;

      await expectLater(
        api.client.from('message-photos').upload('user-1/photo-id.jpg', photo),
        throwsA(isA<StorageException>()
            .having((e) => e.statusCode, 'statusCode', '409')
            .having((e) => e.error, 'error', 'Duplicate')
            .having(
                (e) => e.message, 'message', 'The resource already exists')),
      );
    });

    test('同じパスにもうある（Storage API の重複の応答）ときは、成功として返す', () async {
      api
        ..status = 400
        ..body = duplicateBody;
      await upload();

      // HTTP の状態をそのまま返す版（本文に statusCode が無い）でも同じ
      api
        ..status = 409
        ..body = const {
          'error': 'Duplicate',
          'message': 'The resource already exists',
        };
      await upload();

      expect(api.requests, hasLength(2));
    });

    test('ほかの失敗（ポリシーの拒否）は、storage_client の StorageException のまま投げる', () async {
      api
        ..status = 400
        ..body = const {
          'statusCode': '403',
          'code': 'AccessDenied',
          'error': 'Unauthorized',
          'message': 'new row violates row-level security policy',
        };

      await expectLater(
        upload(),
        throwsA(isA<StorageException>()
            .having((e) => e.statusCode, 'statusCode', '403')
            .having((e) => e.error, 'error', 'Unauthorized')),
      );
    });

    test('応答が無いまま待つ上限を過ぎたら、TimeoutException を投げる', () async {
      api.respond = false;

      await expectLater(
        upload(timeout: const Duration(milliseconds: 100)),
        throwsA(isA<TimeoutException>()),
      );
    });
  });
}

/// Storage API の代わり（ループバックの HTTP サーバー）。本物の storage_client（[client]）から呼ぶ。
///
/// 来た要求を `'<method> <path> x-upsert:<値>'` で残し、[status] と JSON の [body] を返す
/// （既定は上がったときの応答）。[respond] が false なら応答しない（[close] で切る）
class _FakeStorageApi {
  _FakeStorageApi._(this._server) {
    _server.listen(_handle);
  }

  static Future<_FakeStorageApi> start() async =>
      _FakeStorageApi._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;

  /// 来た要求（来た順）
  final requests = <String>[];

  int status = 200;
  Map<String, Object?> body = const {
    'Key': 'message-photos/user-1/photo-id.jpg',
  };
  bool respond = true;

  /// このサーバーへ向けた本物のストレージのクライアント（本番の `SupabaseService.client.storage` と同じ型）
  SupabaseStorageClient get client => SupabaseStorageClient(
        'http://${_server.address.address}:${_server.port}',
        const {},
      );

  Future<void> _handle(HttpRequest request) async {
    requests.add('${request.method} ${request.uri.path} '
        'x-upsert:${request.headers.value('x-upsert')}');
    try {
      await request.drain<void>();
      if (!respond) return;
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
      await request.response.close();
    } on Object {
      // 後片付けで切った接続（応答しないテスト）
    }
  }

  Future<void> close() => _server.close(force: true);
}
