import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:fit_connect_mobile/services/supabase_service.dart';
import 'package:fit_connect_mobile/shared/storage/storage_buckets.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show StorageException, SupabaseStorageClient;
import 'package:uuid/uuid.dart';

/// 画像のアップロードとストレージ管理を行うサービス
class StorageService {
  static final ImagePicker _picker = ImagePicker();
  static const _uuid = Uuid();

  /// バケット名（定義の実体は StorageBuckets。既存呼び出し互換のため別名で公開）
  static const String bucketName = StorageBuckets.messagePhotos;
  static const String avatarBucketName = StorageBuckets.clientAvatars;

  /// 画像の最大サイズ
  static const double maxWidth = 1920;
  static const double maxHeight = 1080;

  /// 画像の圧縮品質 (0-100)
  static const int imageQuality = 80;

  /// 1メッセージあたりの最大画像数
  static const int maxImagesPerMessage = 3;

  /// メッセージの写真 1 枚のアップロードを待つ上限。応答が無いまま待ち続けないよう、過ぎたら失敗として打ち切る
  /// （送信は止め、入力エリアは本文と写真を残す）
  static const Duration messageImageUploadTimeout = Duration(seconds: 60);

  /// カメラまたはギャラリーから画像を選択
  /// [source] - ImageSource.camera または ImageSource.gallery
  /// 戻り値: 選択された画像ファイル、キャンセルされた場合はnull
  static Future<File?> pickImage(ImageSource source) async {
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: source,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality,
      );

      if (pickedFile == null) return null;
      return File(pickedFile.path);
    } catch (e) {
      debugPrint('[StorageService] pickImage error: $e');
      return null;
    }
  }

  /// 複数の画像をギャラリーから選択
  /// 戻り値: 選択された画像ファイルのリスト
  static Future<List<File>> pickMultipleImages() async {
    try {
      final List<XFile> pickedFiles = await _picker.pickMultiImage(
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        imageQuality: imageQuality,
        limit: maxImagesPerMessage,
      );

      return pickedFiles.map((xFile) => File(xFile.path)).toList();
    } catch (e) {
      debugPrint('[StorageService] pickMultipleImages error: $e');
      return [];
    }
  }

  /// AI 由来の画像を保存するときの相対パス（テスト容易化のため pure に切り出し）
  static String aiImagePath(String userId, String uuid) {
    return '$userId/ai/$uuid.jpg';
  }

  /// 画像をSupabase Storageにアップロード
  /// [file] - アップロードする画像ファイル
  /// [userId] - ユーザーID（フォルダ分けに使用）
  /// 戻り値: バケット相対パス（表示時は署名URLに解決する）。
  /// 失敗したとき・[messageImageUploadTimeout] を過ぎても終わらないときは null
  static Future<String?> uploadImage(File file, String userId) async {
    try {
      final fileName = '${_uuid.v4()}.jpg';
      final filePath = '$userId/$fileName';

      await SupabaseService.client.storage
          .from(bucketName)
          .upload(filePath, file)
          .timeout(messageImageUploadTimeout);

      debugPrint('[StorageService] Uploaded: $filePath');
      return filePath;
    } catch (e) {
      debugPrint('[StorageService] uploadImage error: $e');
      return null;
    }
  }

  /// 複数の画像を並列にアップロード（1 枚ずつ [messageImageUploadTimeout] で打ち切る）
  /// [files] - アップロードする画像ファイルのリスト
  /// [userId] - ユーザーID
  /// 戻り値: [files] と同じ順のバケット相対パス。上がらなかった画像（失敗・時間切れ）は null。
  /// 呼び出し側は 1 枚でも null なら送らないこと（写真を黙って落として送らないため）
  static Future<List<String?>> uploadImages(
      List<File> files, String userId) async {
    if (files.isEmpty) return const [];
    return Future.wait(files.map((file) => uploadImage(file, userId)));
  }

  /// 写真 [file] を、message-photos のバケットの決めたパス [path]（バケット相対。`{userId}/{photoId}.jpg`）へ上げる。
  ///
  /// オフラインの送信キュー（フェーズ10.4）が使う。パスはキューに入れるときに決まり、送り直しても変わらない。
  /// 上書きはしない（upsert しない）。同じパスにもうある（前の試行が上がっていた）ときは成功として返す
  /// （[isDuplicateUploadError]）ので、送り直しても写真は増えない。
  /// ほかの失敗はそのまま投げる（握りつぶさない。送る係が、もう一度か送れなかったかに分ける）。
  /// [messageImageUploadTimeout] を過ぎても終わらないときは `TimeoutException`
  static Future<void> uploadImageToPath(File file, String path) =>
      uploadImageToPathWith(SupabaseService.client.storage, file, path);

  /// [uploadImageToPath] の中身。ストレージのクライアント [storage] と待つ上限 [timeout] を、テストで差し替えるためのもの
  @visibleForTesting
  static Future<void> uploadImageToPathWith(
    SupabaseStorageClient storage,
    File file,
    String path, {
    Duration timeout = messageImageUploadTimeout,
  }) async {
    try {
      await storage.from(bucketName).upload(path, file).timeout(timeout);
      debugPrint('[StorageService] Uploaded to path: $path');
    } catch (e) {
      if (isDuplicateUploadError(e)) {
        debugPrint('[StorageService] Already uploaded (duplicate): $path');
        return;
      }
      debugPrint('[StorageService] uploadImageToPath error: $e');
      rethrow;
    }
  }

  /// ストレージへのアップロードの失敗 [error] が、同じパスにもうある（重複）ためか。
  ///
  /// 根拠（pubspec.lock の storage_client 2.4.1〈supabase 2.10.2・supabase_flutter 2.12.0〉のソースと、
  /// ローカルの storage-api v1.79.36 で確かめた）:
  /// - Storage API は、upsert しないアップロードで同じパスにもうあると、重複（code KeyAlreadyExists。
  ///   httpStatusCode 409・error 'Duplicate'・message 'The resource already exists'）にする。
  ///   HTTP の状態は 400 にまとめ（500 のほかは 400）、本当の状態は本文の statusCode に文字列（'409'）で入れる
  /// - storage_client の `Fetch._handleError` は、JSON の本文を `StorageException.fromJson(本文, 'HTTP の状態')` にする。
  ///   statusCode は本文の statusCode が優先（無ければ HTTP の状態）、error・message は本文のまま。つまり
  ///   `StorageException(message: 'The resource already exists', statusCode: '409', error: 'Duplicate')`
  /// - 版で値が違うことがある（本文に statusCode が無ければ HTTP の '400'。error を持たない版なら error は code の名前）。
  ///   そこで、error が重複の名前か、statusCode が '409' で message が already exists を含むか、のどちらかで重複とみる
  /// - statusCode の '409' だけでは重複とみない。重複でない 409 もある（ResourceReferenced・NotSupported など）。
  ///   上がっていない写真を上がったとみると、写真の無い記録ができる
  static bool isDuplicateUploadError(Object error) {
    if (error is! StorageException) return false;
    final name = error.error?.toLowerCase();
    if (name != null && _duplicateErrorNames.contains(name)) return true;
    return error.statusCode == '409' &&
        error.message.toLowerCase().contains('already exists');
  }

  /// 重複を示す [StorageException.error]（小文字で比べる）。
  /// 'Duplicate' は今の Storage API の値、ほかの 2 つは重複の code の名前
  static const _duplicateErrorNames = {
    'duplicate',
    'keyalreadyexists',
    'resourcealreadyexists',
  };

  /// AI 推定で利用する画像を Supabase Storage にアップロード（プレフィックス分離）
  /// パス形式: `${userId}/ai/${uuid}.jpg`
  /// orphan 識別のため、通常のメッセージ画像 (`${userId}/${uuid}.jpg`) とフォルダで分離する。
  /// 戻り値: バケット相対パス
  static Future<String?> uploadAiImage(File file, String userId) async {
    try {
      final filePath = aiImagePath(userId, _uuid.v4());
      await SupabaseService.client.storage
          .from(bucketName)
          .upload(filePath, file)
          .timeout(const Duration(seconds: 30));
      debugPrint('[StorageService] AI uploaded: $filePath');
      return filePath;
    } catch (e) {
      debugPrint('[StorageService] uploadAiImage error: $e');
      return null;
    }
  }

  /// 複数の AI 用画像を並列アップロード（推定レイテンシ短縮）
  /// 戻り値は files と同じ順序、失敗した要素は null
  static Future<List<String?>> uploadAiImages(
      List<File> files, String userId) async {
    if (files.isEmpty) return const [];
    return Future.wait(files.map((f) => uploadAiImage(f, userId)));
  }

  /// パス指定で Storage 上のファイルを削除
  /// [bucket] - バケット名
  /// [path] - バケット相対パス
  static Future<bool> deleteByPath(String bucket, String path) async {
    try {
      await SupabaseService.client.storage.from(bucket).remove([path]);

      debugPrint('[StorageService] Deleted: $bucket/$path');
      return true;
    } catch (e) {
      debugPrint('[StorageService] deleteByPath error: $e');
      return false;
    }
  }

  /// プロフィール画像をアップロード
  /// [file] - アップロードする画像ファイル
  /// [userId] - ユーザーID
  /// 戻り値: バケット相対パス
  ///
  /// パスは `{userId}/avatar_{timestamp}.jpg`。ファイル名を毎回変えることで
  /// cacheKey（=パス）ベースの画像キャッシュが正しく更新される
  /// （旧 `avatar.jpg` 固定 + `?t=` キャッシュバスター方式は廃止）。
  static Future<String?> uploadProfileImage(File file, String userId) async {
    try {
      final fileName = 'avatar_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final filePath = '$userId/$fileName';

      // 新しい画像をアップロード
      await SupabaseService.client.storage
          .from(avatarBucketName)
          .upload(filePath, file);

      // 旧 avatar ファイルをベストエフォート削除（失敗しても新画像の利用には影響しない）
      try {
        final entries = await SupabaseService.client.storage
            .from(avatarBucketName)
            .list(path: userId);
        final oldPaths = entries
            .where((e) => e.name.startsWith('avatar') && e.name != fileName)
            .map((e) => '$userId/${e.name}')
            .toList();
        if (oldPaths.isNotEmpty) {
          await SupabaseService.client.storage
              .from(avatarBucketName)
              .remove(oldPaths);
        }
      } catch (e) {
        debugPrint('[StorageService] old avatar cleanup skipped: $e');
      }

      debugPrint('[StorageService] Profile image uploaded: $filePath');
      return filePath;
    } catch (e) {
      debugPrint('[StorageService] uploadProfileImage error: $e');
      return null;
    }
  }

  /// プロフィール画像を削除（自フォルダの avatar 系ファイルを一括削除）
  /// [userId] - ユーザーID
  static Future<bool> deleteProfileImage(String userId) async {
    try {
      final entries = await SupabaseService.client.storage
          .from(avatarBucketName)
          .list(path: userId);
      final targets = entries
          .where((e) => e.name.startsWith('avatar'))
          .map((e) => '$userId/${e.name}')
          .toList();
      if (targets.isNotEmpty) {
        await SupabaseService.client.storage
            .from(avatarBucketName)
            .remove(targets);
      }

      debugPrint('[StorageService] Profile image deleted: $targets');
      return true;
    } catch (e) {
      debugPrint('[StorageService] deleteProfileImage error: $e');
      return false;
    }
  }

  /// 画像選択ダイアログを表示
  /// [context] - BuildContext
  /// 戻り値: 選択された画像ファイル、キャンセルされた場合はnull
  static Future<File?> showImagePickerDialog(BuildContext context) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(LucideIcons.camera),
              title: const Text('カメラで撮影'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(LucideIcons.image),
              title: const Text('ギャラリーから選択'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );

    if (source == null) return null;
    return pickImage(source);
  }
}
