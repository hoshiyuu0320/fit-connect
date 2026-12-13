import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart' show Ref;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'package:fit_connect_mobile/services/storage_service.dart';
import 'package:fit_connect_mobile/services/supabase_service.dart';

part 'record_photo_storage.g.dart';

/// 記録のシート（食事）の写真の保存（message-photos のバケット。フェーズ10.2 設計 §5）。
///
/// 画面のテストでは偽物に差し替える（`recordPhotoStorageProvider.overrideWithValue`）
abstract class RecordPhotoStorage {
  /// 記録の写真 [file] を上げ、バケット相対パス（`{uid}/{uuid}.jpg`）を返す。
  ///
  /// 上がらなかったとき（失敗・1 枚 60 秒の時間切れ・ログインしていない）は null。例外は投げない。
  /// 呼ぶ側は 1 枚でも null なら記録しない（写真を黙って落とさない）
  Future<String?> upload(File file);

  /// AI の推定に使う写真 [file] を上げ、バケット相対パス（`{uid}/ai/{uuid}.jpg`）を返す（チャットの推定と同じ）。
  ///
  /// 推定のあとに記録すると、その写真はこのパスのまま記録の写真になる。記録にもメッセージにも使われなかった
  /// 写真は、定期の掃除（cleanup-ai-images。アップロードから 48 時間を過ぎた未参照の `{uid}/ai/` の写真）の対象。
  /// 上がらなかったときは null。例外は投げない
  Future<String?> uploadForEstimate(File file);

  /// 写真 [file] を、決めたバケット相対パス [path]（キューに入れるときに決めた `{uid}/{photoId}.jpg`）へ上げる
  /// （オフラインの送信キュー。フェーズ10.4）。
  ///
  /// 上書きはしない。同じパスにもうある（前の試行で上がっていた）ときは成功（送り直しても写真が増えない）。
  /// ほかの失敗・時間切れ（1 枚 60 秒）は投げる（送る係が、もう一度か送れなかったかに分ける）。
  /// フォルダはパスで決まっているので、ログイン中のユーザーは見ない（アカウントが合っているかは送る係が見る）
  Future<void> uploadToPath(File file, String path);

  /// バケット相対パス [path] の写真を消す。消せなくても投げない（ログに出すだけ。写真は残る）
  Future<void> delete(String path);
}

/// [StorageService] で message-photos に上げる・消す [RecordPhotoStorage]
class SupabaseRecordPhotoStorage implements RecordPhotoStorage {
  /// [currentUserId] はログイン中のユーザーの id（写真のフォルダ。省略時は Supabase の今のセッションのユーザー）。
  /// ストレージのポリシーは、パスの先頭のフォルダがセッションのユーザーのときだけ書かせる。
  /// 上げる・消す関数はテストで差し替えるためのもの（省略時は [StorageService] の関数）
  SupabaseRecordPhotoStorage({
    String? Function()? currentUserId,
    Future<String?> Function(File file, String userId) uploadImage =
        StorageService.uploadImage,
    Future<String?> Function(File file, String userId) uploadAiImage =
        StorageService.uploadAiImage,
    Future<void> Function(File file, String path) uploadImageToPath =
        StorageService.uploadImageToPath,
    Future<bool> Function(String bucket, String path) deleteByPath =
        StorageService.deleteByPath,
  })  : _currentUserId = currentUserId ?? _sessionUserId,
        _uploadImage = uploadImage,
        _uploadAiImage = uploadAiImage,
        _uploadImageToPath = uploadImageToPath,
        _deleteByPath = deleteByPath;

  final String? Function() _currentUserId;
  final Future<String?> Function(File file, String userId) _uploadImage;
  final Future<String?> Function(File file, String userId) _uploadAiImage;
  final Future<void> Function(File file, String path) _uploadImageToPath;
  final Future<bool> Function(String bucket, String path) _deleteByPath;

  static String? _sessionUserId() =>
      SupabaseService.client.auth.currentUser?.id;

  @override
  Future<String?> upload(File file) async {
    final userId = _currentUserId();
    if (userId == null) return null;
    return _uploadImage(file, userId);
  }

  @override
  Future<String?> uploadForEstimate(File file) async {
    final userId = _currentUserId();
    if (userId == null) return null;
    return _uploadAiImage(file, userId);
  }

  @override
  Future<void> uploadToPath(File file, String path) =>
      _uploadImageToPath(file, path);

  @override
  Future<void> delete(String path) async {
    try {
      if (!await _deleteByPath(StorageService.bucketName, path)) {
        debugPrint('[RecordPhotoStorage] 写真 $path を消せませんでした');
      }
    } catch (e) {
      debugPrint('[RecordPhotoStorage] 写真 $path を消せませんでした: $e');
    }
  }
}

/// 記録のシートの写真の保存（アプリで1つ）
@Riverpod(keepAlive: true)
RecordPhotoStorage recordPhotoStorage(Ref ref) => SupabaseRecordPhotoStorage();
