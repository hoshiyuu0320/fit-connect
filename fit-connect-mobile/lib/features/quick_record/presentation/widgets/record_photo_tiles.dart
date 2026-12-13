import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/form_card.dart';
import 'package:fit_connect_mobile/shared/storage/storage_buckets.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';
import 'package:fit_connect_mobile/shared/widgets/storage_image.dart';

// ============================================
// 記録のシート（食事）の写真の並び（フェーズ10.2 設計 §4.4）
//
// 見た目はチャットの記録フォームの写真（form_card.dart の PhotoTiles）と同じ:
// 72×72・角丸 14 の写真、右上に「×」（押せる範囲 44×44）、最後に「追加」。
// PhotoTiles は端末で選んだ写真（File）だけを並べるので、記録に入っている写真（バケット相対パス）も
// 混ぜて並べられるように、記録のシートの側で持つ
// ============================================

/// 記録のシートの写真 1 枚。端末で選んだ写真（[file]）か、記録に入っている写真（[path]）のどちらか
@immutable
class RecordPhoto {
  /// 端末で選んだ写真（まだ上げていない。上げるのは記録するとき）
  const RecordPhoto.file(File this.file) : path = null;

  /// 記録に入っている写真（message-photos のバケット相対パス。編集のとき）
  const RecordPhoto.stored(String this.path) : file = null;

  final File? file;
  final String? path;
}

/// 記録のシートの写真の並び（写真と「追加」）。
///
/// - 写真は 72×72・角丸 14（[PhotoTiles] と同じ）。読み上げは「写真 1」など
/// - [onRemove] があれば、写真の右上に「×」（読み上げ「写真 1 を削除」。押せる範囲 44×44）
/// - [onAdd] があり、[maxCount] 枚より少ないときだけ、最後に「追加」（読み上げ「写真を追加」）
/// - 写真も「追加」も無いときは何も出さない
class RecordPhotoTiles extends StatelessWidget {
  const RecordPhotoTiles({
    super.key,
    required this.photos,
    this.onRemove,
    this.onAdd,
    this.maxCount = 3,
  });

  final List<RecordPhoto> photos;

  /// 写真の「×」を押したとき（引数は並びの位置）。null なら「×」を出さない
  final ValueChanged<int>? onRemove;

  /// 「追加」を押したとき。null なら「追加」を出さない
  final VoidCallback? onAdd;

  /// 並べられる写真の数（これに達したら「追加」を出さない）
  final int maxCount;

  @override
  Widget build(BuildContext context) {
    final onRemove = this.onRemove;
    final onAdd = this.onAdd;
    final showAdd = onAdd != null && photos.length < maxCount;
    if (photos.isEmpty && !showAdd) return const SizedBox.shrink();

    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (var i = 0; i < photos.length; i++)
          _RecordPhotoTile(
            photo: photos[i],
            index: i,
            onRemove: onRemove == null ? null : () => onRemove(i),
          ),
        if (showAdd) _AddPhotoTile(onTap: onAdd),
      ],
    );
  }
}

/// 写真 1 枚（右上に「×」）
class _RecordPhotoTile extends StatelessWidget {
  const _RecordPhotoTile({
    required this.photo,
    required this.index,
    required this.onRemove,
  });

  final RecordPhoto photo;
  final int index;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    const placeholder = FcPhotoPlaceholder(
      width: PhotoTiles.tileSize,
      height: PhotoTiles.tileSize,
      radius: PhotoTiles.tileRadius,
    );
    final file = photo.file;
    final image = file != null
        ? ClipRRect(
            borderRadius: BorderRadius.circular(PhotoTiles.tileRadius),
            child: Image.file(
              file,
              width: PhotoTiles.tileSize,
              height: PhotoTiles.tileSize,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder,
            ),
          )
        : StorageImage(
            value: photo.path,
            bucket: StorageBuckets.messagePhotos,
            width: PhotoTiles.tileSize,
            height: PhotoTiles.tileSize,
            fit: BoxFit.cover,
            borderRadius: BorderRadius.circular(PhotoTiles.tileRadius),
            placeholder: placeholder,
            errorWidget: placeholder,
          );

    return SizedBox(
      width: PhotoTiles.tileSize,
      height: PhotoTiles.tileSize,
      child: Stack(
        children: [
          Semantics(
            image: true,
            label: '写真 ${index + 1}',
            excludeSemantics: true,
            child: image,
          ),
          if (onRemove != null)
            Positioned(
              top: 0,
              right: 0,
              child: FcPressable(
                onTap: onRemove,
                semanticLabel: '写真 ${index + 1} を削除',
                minSize: const Size.square(AppSizes.minTouch),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: colors.surface,
                    border: Border.all(color: colors.separator),
                  ),
                  // 丸と × の大きさはチャットの PhotoTiles と同じ
                  child: SizedBox.square(
                    dimension: 22,
                    child: Icon(
                      LucideIcons.x,
                      size: 12,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 「追加」（カメラのアイコン + 文字。読み上げ「写真を追加」）
class _AddPhotoTile extends StatelessWidget {
  const _AddPhotoTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return FcPressable(
      onTap: onTap,
      semanticLabel: '写真を追加',
      child: Container(
        width: PhotoTiles.tileSize,
        height: PhotoTiles.tileSize,
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(PhotoTiles.tileRadius),
          border: Border.all(color: colors.separator),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ExcludeSemantics(
              child: Icon(LucideIcons.camera, size: 18, color: colors.accent),
            ),
            const SizedBox(height: AppSpacing.xs),
            ExcludeSemantics(
              child: Text(
                '追加',
                style: AppTextStyles.caption(context)
                    .copyWith(color: colors.accent),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================
// Previews（写真は読み込めないので代替面になる）
// ============================================

class _PreviewPhotoTiles extends StatelessWidget {
  const _PreviewPhotoTiles();

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    return Scaffold(
      backgroundColor: AppColors.of(context).surface,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontal,
            vertical: AppSpacing.xxl,
          ),
          children: [
            // 写真なし（「追加」だけ）
            RecordPhotoTiles(photos: const [], onAdd: () {}),
            const SizedBox(height: AppSpacing.xxl),
            // 記録に入っている写真と、選んだ写真を混ぜて 2 枚
            RecordPhotoTiles(
              photos: [
                const RecordPhoto.stored('preview/photo-1.jpg'),
                RecordPhoto.file(File('preview/photo-2.jpg')),
              ],
              onRemove: (_) {},
              onAdd: () {},
            ),
            const SizedBox(height: AppSpacing.xxl),
            // 3 枚（「追加」は出さない）
            RecordPhotoTiles(
              photos: [
                for (var i = 1; i <= 3; i++)
                  RecordPhoto.file(File('preview/photo-$i.jpg')),
              ],
              onRemove: (_) {},
              onAdd: () {},
            ),
          ],
        ),
      ),
    );
  }
}

@Preview(name: 'RecordPhotoTiles - なし・2 枚・3 枚')
Widget previewRecordPhotoTiles() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewPhotoTiles(),
    );

@Preview(name: 'RecordPhotoTiles - ダーク')
Widget previewRecordPhotoTilesDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewPhotoTiles(),
    );

@Preview(name: 'RecordPhotoTiles - 文字 2.0')
Widget previewRecordPhotoTilesLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewPhotoTiles(),
    );
