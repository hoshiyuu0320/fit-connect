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
    Future<bool> Function(String bucket, String path) deleteByPath =
        StorageService.deleteByPath,
  })  : _currentUserId = currentUserId ?? _sessionUserId,
        _uploadImage = uploadImage,
        _uploadAiImage = uploadAiImage,
        _deleteByPath = deleteByPath;

  final String? Function() _currentUserId;
  final Future<String?> Function(File file, String userId) _uploadImage;
  final Future<String?> Function(File file, String userId) _uploadAiImage;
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
