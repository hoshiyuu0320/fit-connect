import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/services/storage_service.dart';

/// SupabaseRecordPhotoStorage が、ログイン中のユーザーのフォルダで StorageService の関数を呼ぶかのテスト。
/// 上げる・消す関数とユーザーの id を差し替える（Supabase には出ない）
void main() {
  // 中身は読まない（上げる関数は偽物）
  final file = File('meal.jpg');
  late List<String> calls;

  setUp(() => calls = []);

  SupabaseRecordPhotoStorage storage({
    String? userId = 'user-1',
    String? Function(String folder)? uploaded,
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
}
