import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/shared/storage/storage_buckets.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/full_screen_image_viewer.dart';
import 'package:fit_connect_mobile/shared/widgets/storage_image.dart';
import 'meal_type.dart';
import 'record_date_format.dart';

/// 食事の記録 1 件のカード。正本は `record-screens.js` の `MealCard`。
///
/// - 写真があるときは上に写真 176（角丸 0・カード上端でクリップ）。読込中・読込失敗のときだけ
///   [FcPhotoPlaceholder]。**写真が 1 枚も無い記録は写真欄を出さない**（文字だけのカード）
/// - 文字の部分は余白 上 14・左右 20・下 18（写真の有無で変えない）: 見出し（utensils + 区分、右に日時「9月13日（日）12:30」）、メモ（16）、
///   栄養の行（13・textSecondary・tabular）
/// - **AI が推定した値は「推定」と明記**する（`estimatedByAi`）。栄養の値が 1 つも無ければ行ごと出さない
/// - 写真は押すと全画面で見られる。複数枚は横にめくれる（下に点）
/// - 区分の色分け・絵文字・写真の枚数バッジはやめ、アイコンと言葉で示す
/// - [onEdit] があれば文字の部分を押せる（右に矢印）。押せるかは呼ぶ側が決める（食事のタブは、直接記録の行・
///   送信待ちの作成と編集の行は編集のシート、送れなかった行はダイアログを渡し、メッセージから入った行・
///   削除を送信待ちの行には渡さない）。写真を押したときは、押せる行でも今のまま写真を開く
/// - 読み上げ（押せる行）は「昼食、12月5日（金）12:30、メモ、推定…。編集する」。送信キューのラベルがあれば
///   その前に足す（「…。送信待ち。編集する」）。送れなかった行は「…。送れませんでした」（押すとダイアログなので
///   「編集する」は付けない）。押せない行でラベルがあるときは、ラベルまでを 1 つに読む（ボタンとは読まない）
/// - 送信キューのラベル（[statusLabel]）は、出どころと同じ所（文字の部分の最後）に文字とアイコンで出す
///   （[OutboxRowStatusLabel]。色だけで伝えない）
/// - まだ端末にしかない写真（[localPhotos]。送信待ちの写真のコピー）は、そのファイルで出す（署名 URL を読まない）。
///   大きさ・角丸・読み込み中と失敗の面・読み上げはストレージの写真と同じ。拡大の画面もそのファイルで出す
/// - メッセージから入った行は「メッセージから」と小さく出す（直接記録の行には出どころを出さない）
class MealCard extends StatefulWidget {
  final MealRecord record;

  /// 押したとき（編集のシートを開く・送れなかったときのダイアログを開く）。null なら押せない
  /// （矢印を出さず、読み上げでもボタンにしない）
  final VoidCallback? onEdit;

  /// 送信キューのラベル（送信待ち・変更を送信待ち・削除を送信待ち・送れませんでした）。null なら届いている行のまま
  final OutboxRowLabel? statusLabel;

  /// まだ端末にしかない写真（上げる先のパス → 端末のコピー）。`record.images` のパスがここにあれば、
  /// その写真は端末のファイルで出す（ストレージにまだ無いので署名 URL を読まない）。既定は空
  final Map<String, File> localPhotos;

  const MealCard({
    super.key,
    required this.record,
    this.onEdit,
    this.statusLabel,
    this.localPhotos = const {},
  });

  /// 写真の高さ（正本 `Photo height={176}`）
  static const double photoHeight = 176;

  /// 押せるか（[onEdit] があるとき）
  bool get editable => onEdit != null;

  @override
  State<MealCard> createState() => _MealCardState();
}

class _MealCardState extends State<MealCard> {
  int _currentImageIndex = 0;

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final memo = record.notes?.trim();
    final estimate = mealEstimateLabel(record);
    final source = _sourceLabel(record.source);
    final statusLabel = widget.statusLabel;
    final photo = _buildPhoto(context);
    final onEdit = widget.onEdit;

    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        FcCardHead(
          icon: LucideIcons.utensils,
          label: mealTypeLabel(record.mealType),
          note: recordDateTimeLabel(record.recordedAt),
          bottomSpacing: 4,
        ),
        if (memo != null && memo.isNotEmpty)
          Text(
            memo,
            style: AppTextStyles.body(context).copyWith(height: 1.6),
          ),
        if (estimate != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              estimate,
              style: AppTextStyles.supplement(context).copyWith(
                fontFeatures: AppTextStyles.tabularFigures,
              ),
            ),
          ),
        // 送信キューのラベル（出どころと同じ所。文字とアイコン）
        if (statusLabel != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: OutboxRowStatusLabel(label: statusLabel),
          ),
        // 出どころ（メッセージから入った行だけ。直接記録の行には出さない）
        if (source != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(source, style: AppTextStyles.caption(context)),
          ),
      ],
    );

    Widget text = Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      child: onEdit != null
          ? Row(
              children: [
                Expanded(child: details),
                const SizedBox(width: AppSpacing.md),
                // 押せることを示す矢印（一覧の押せる行と同じ）
                ExcludeSemantics(
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: 16,
                    color: AppColors.of(context).textSecondary,
                  ),
                ),
              ],
            )
          : details,
    );
    if (onEdit != null) {
      // 写真は自分の押せる範囲（拡大して見る）を持つので、文字の部分だけを押せるようにする
      text = FcPressable(
        onTap: onEdit,
        semanticLabel: _spokenLabel(record, statusLabel, pressable: true),
        minSize: const Size(0, AppSizes.minTouch),
        child: text,
      );
    } else if (statusLabel != null) {
      // 押せない行（削除を送信待ち）は、ラベルまでを 1 つに読む（ボタンとは読まない）
      text = Semantics(
        container: true,
        label: _spokenLabel(record, statusLabel, pressable: false),
        excludeSemantics: true,
        child: text,
      );
    }

    return FcCard(
      padding: FcCardPadding.none,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (photo != null) photo,
          text,
        ],
      ),
    );
  }

  /// 出どころの小さなラベル（直接記録 `manual` は出さない）
  static String? _sourceLabel(String source) {
    switch (source) {
      case 'message':
        return 'メッセージから';
      case 'healthkit':
        return 'ヘルスケアから';
      default:
        return null;
    }
  }

  /// 文字の部分の読み上げ（区分・日時・メモ・推定、送信キューのラベル、押すと編集できること）。
  ///
  /// 例「昼食、12月5日（金）12:30、メモ。送信待ち。編集する」。「編集する」は押せる行で、ラベルが無い・
  /// 送信待ち・変更を送信待ちのときだけ（送れなかった行は押すとダイアログなので「…。送れませんでした」）
  static String _spokenLabel(
    MealRecord record,
    OutboxRowLabel? label, {
    required bool pressable,
  }) {
    final memo = record.notes?.trim();
    final estimate = mealEstimateLabel(record);
    final parts = [
      mealTypeLabel(record.mealType),
      recordDateTimeLabel(record.recordedAt),
      if (memo != null && memo.isNotEmpty) memo,
      if (estimate != null) estimate,
    ].join('、');
    final opensEditor = pressable &&
        (label == null ||
            label == OutboxRowLabel.pending ||
            label == OutboxRowLabel.pendingUpdate);
    return [
      parts,
      if (label != null) label.text,
      if (opensEditor) '編集する',
    ].join('。');
  }

  /// 写真の欄。写真が 1 枚も無いときは null（欄ごと出さない）
  Widget? _buildPhoto(BuildContext context) {
    final images = widget.record.images;
    if (images == null || images.isEmpty) return null;
    final localPhotos = widget.localPhotos;

    Widget photoAt(int index) {
      final file = localPhotos[images[index]];
      return FcPressable(
        onTap: () => FullScreenImageViewer.show(
          context: context,
          values: images,
          bucket: StorageBuckets.messagePhotos,
          initialIndex: index,
          localFiles: localPhotos,
        ),
        semanticLabel: images.length > 1
            ? '食事の写真 ${index + 1} / ${images.length}、拡大して見る'
            : '食事の写真、拡大して見る',
        // まだ端末にしかない写真は、そのファイルで（ストレージにまだ無いので署名 URL を読まない）
        child: file != null
            ? Image.file(
                file,
                width: double.infinity,
                height: MealCard.photoHeight,
                fit: BoxFit.cover,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
                    frame == null && !wasSynchronouslyLoaded
                        ? _photoLoading
                        : child,
                errorBuilder: (_, __, ___) => _photoFailed,
              )
            : StorageImage(
                value: images[index],
                bucket: StorageBuckets.messagePhotos,
                width: double.infinity,
                height: MealCard.photoHeight,
                fit: BoxFit.cover,
                placeholder: _photoLoading,
                errorWidget: _photoFailed,
              ),
      );
    }

    if (images.length == 1) {
      return SizedBox(height: MealCard.photoHeight, child: photoAt(0));
    }

    return SizedBox(
      height: MealCard.photoHeight,
      child: Stack(
        children: [
          PageView.builder(
            itemCount: images.length,
            onPageChanged: (index) =>
                setState(() => _currentImageIndex = index),
            itemBuilder: (context, index) => photoAt(index),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 10,
            child: ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < images.length; i++)
                    Container(
                      width: 6,
                      height: 6,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        // 写真の上に重ねる点なので、テーマ色ではなく白（現在の写真だけ不透明）
                        color: i == _currentImageIndex
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 2,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 写真の読み込み中の面（ストレージの写真・端末の写真で同じ）
const Widget _photoLoading = FcPhotoPlaceholder(
  height: MealCard.photoHeight,
  radius: 0,
  label: '写真を読み込み中',
);

/// 写真を表示できないときの面（ストレージの写真・端末の写真で同じ）
const Widget _photoFailed = FcPhotoPlaceholder(
  height: MealCard.photoHeight,
  radius: 0,
  label: '写真を表示できません',
);

/// 栄養の行。例:「推定 640 kcal · たんぱく質 38 g · 脂質 18 g · 炭水化物 82 g」
///
/// - 値がある項目だけを「 · 」でつなぐ。1 つも無ければ null（行ごと出さない）
/// - AI が推定した値（`estimatedByAi`）のときだけ先頭に「推定」を付ける。
///   手で入力した値に「推定」とは書かない
String? mealEstimateLabel(MealRecord record) {
  final number = NumberFormat('#,###');
  final parts = <String>[
    if (record.calories != null)
      '${number.format(record.calories!.round())} kcal',
    if (record.proteinG != null)
      'たんぱく質 ${number.format(record.proteinG!.round())} g',
    if (record.fatG != null) '脂質 ${number.format(record.fatG!.round())} g',
    if (record.carbsG != null)
      '炭水化物 ${number.format(record.carbsG!.round())} g',
  ];
  if (parts.isEmpty) return null;
  final line = parts.join(' · ');
  return record.estimatedByAi ? '推定 $line' : line;
}

// ============================================
// Previews
// ============================================

Widget _previewApp(Brightness brightness, double textScale, Widget child) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.lightTheme,
    darkTheme: AppTheme.darkTheme,
    themeMode: brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, c) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: c!,
    ),
    home: Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: child,
        ),
      ),
    ),
  );
}

@Preview(name: 'MealCard - 推定あり（写真なし = 文字だけ）')
Widget previewMealCardEstimated() =>
    _previewApp(Brightness.light, 1, MealCard(record: _mockLunch));

@Preview(name: 'MealCard - 推定なし・メモだけ')
Widget previewMealCardMemoOnly() =>
    _previewApp(Brightness.light, 1, MealCard(record: _mockBreakfast));

@Preview(name: 'MealCard - ダーク')
Widget previewMealCardDark() =>
    _previewApp(Brightness.dark, 1, MealCard(record: _mockLunch));

@Preview(name: 'MealCard - 文字拡大 1.35')
Widget previewMealCardLargeText() =>
    _previewApp(Brightness.light, 1.35, MealCard(record: _mockLunch));

@Preview(name: 'MealCard - 直接記録（押せる・右に矢印）とメッセージの行')
Widget previewMealCardEditable() => _previewApp(
      Brightness.light,
      1,
      Column(
        children: [
          MealCard(record: _mockManual, onEdit: () {}),
          const SizedBox(height: AppSpacing.cardGap),
          // メッセージから入った行は押せない（タブと同じく onEdit を渡さない）
          MealCard(record: _mockLunch),
        ],
      ),
    );

@Preview(name: 'MealCard - 直接記録（押せる・ダーク・文字 2.0）')
Widget previewMealCardEditableDarkLargeText() => _previewApp(
      Brightness.dark,
      2.0,
      MealCard(record: _mockManual, onEdit: () {}),
    );

/// 送信キューのラベルの 4 つ（送信待ち・変更を送信待ち・削除を送信待ち〈押せない〉・送れませんでした）。
/// 送信待ちの作成は、まだ端末にしかない写真つき（プレビューにはそのファイルが無いので、
/// 「写真を表示できません」の面で出る。大きさ・角丸はストレージの写真と同じ）
Widget _previewOutboxCards() => Column(
      children: [
        for (final label in OutboxRowLabel.values) ...[
          if (label != OutboxRowLabel.values.first)
            const SizedBox(height: AppSpacing.cardGap),
          MealCard(
            record:
                label == OutboxRowLabel.pending ? _mockPending : _mockManual,
            statusLabel: label,
            localPhotos: label == OutboxRowLabel.pending
                ? {_mockPendingPhotoPath: File('preview/pending-photo.jpg')}
                : const {},
            onEdit: label == OutboxRowLabel.pendingDelete ? null : () {},
          ),
        ],
      ],
    );

@Preview(name: 'MealCard - 送信キューのラベル（4つ。送信待ちは端末の写真つき）')
Widget previewMealCardOutbox() =>
    _previewApp(Brightness.light, 1, _previewOutboxCards());

@Preview(name: 'MealCard - 送信キューのラベル（ダーク・文字 2.0）')
Widget previewMealCardOutboxDarkLargeText() =>
    _previewApp(Brightness.dark, 2.0, _previewOutboxCards());

// Mock data for previews
final _mockBreakfast = MealRecord(
  id: '1',
  clientId: 'client-1',
  mealType: 'breakfast',
  notes: 'ごはん・卵・ヨーグルト',
  images: null,
  calories: null,
  recordedAt: DateTime.now(),
  source: 'message',
  messageId: 'msg-0',
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);

final _mockLunch = MealRecord(
  id: '2',
  clientId: 'client-1',
  mealType: 'lunch',
  notes: '鶏むね肉のグリル定食',
  images: null,
  calories: 640,
  proteinG: 38,
  fatG: 18,
  carbsG: 82,
  estimatedByAi: true,
  recordedAt: DateTime.now(),
  source: 'message',
  messageId: 'msg-1',
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);

final _mockManual = MealRecord(
  id: '3',
  clientId: 'client-1',
  mealType: 'dinner',
  notes: '鮭の塩焼き・ごはん・味噌汁',
  images: null,
  calories: 520,
  proteinG: 29,
  fatG: 12,
  carbsG: 70,
  estimatedByAi: true,
  aiSource: 'text',
  recordedAt: DateTime.now(),
  source: 'manual',
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);

/// 送信待ちの作成の写真の上げる先（まだ端末にしかない写真）
const _mockPendingPhotoPath = 'preview-user/pending-photo.jpg';

/// 送信待ちの作成の行（まだ端末にしかない写真つき）
final _mockPending = MealRecord(
  id: '4',
  clientId: 'client-1',
  mealType: 'lunch',
  notes: '鶏むね肉のグリル定食',
  images: const [_mockPendingPhotoPath],
  recordedAt: DateTime.now(),
  source: 'manual',
  createdAt: DateTime.now(),
  updatedAt: DateTime.now(),
);
