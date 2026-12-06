import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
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
/// - 直接記録した行（`source == 'manual'`）は、[onEdit] があれば文字の部分を押せる（右に矢印。
///   押すと編集のシート）。読み上げは「昼食、12月5日（金）12:30、メモ、推定…。編集する」。
///   写真を押したときは、押せる行でも今のまま写真を開く
/// - メッセージから入った行は押せず、「メッセージから」と小さく出す（直接記録の行には出どころを出さない）
class MealCard extends StatefulWidget {
  final MealRecord record;

  /// 直接記録した行を押したとき（編集のシートを開く）。メッセージから入った行では使わない。
  /// null ならどの行も押せない
  final VoidCallback? onEdit;

  const MealCard({super.key, required this.record, this.onEdit});

  /// 写真の高さ（正本 `Photo height={176}`）
  static const double photoHeight = 176;

  /// 押して編集できるか（直接記録した行で、[onEdit] があるとき）
  bool get editable => onEdit != null && record.source == 'manual';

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
    final photo = _buildPhoto(context);
    final onEdit = widget.onEdit;
    final editable = widget.editable;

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
      child: editable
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
    if (editable && onEdit != null) {
      // 写真は自分の押せる範囲（拡大して見る）を持つので、文字の部分だけを押せるようにする
      text = FcPressable(
        onTap: onEdit,
        semanticLabel: _editLabel(record),
        minSize: const Size(0, AppSizes.minTouch),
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

  /// 押せるカードの読み上げ（区分・日時・メモ・推定・押すと編集できること）
  static String _editLabel(MealRecord record) {
    final memo = record.notes?.trim();
    final estimate = mealEstimateLabel(record);
    final parts = [
      mealTypeLabel(record.mealType),
      recordDateTimeLabel(record.recordedAt),
      if (memo != null && memo.isNotEmpty) memo,
      if (estimate != null) estimate,
    ].join('、');
    return '$parts。編集する';
  }

  /// 写真の欄。写真が 1 枚も無いときは null（欄ごと出さない）
  Widget? _buildPhoto(BuildContext context) {
    final images = widget.record.images;
    if (images == null || images.isEmpty) return null;

    Widget photoAt(int index) {
      return FcPressable(
        onTap: () => FullScreenImageViewer.show(
          context: context,
          values: images,
          bucket: StorageBuckets.messagePhotos,
          initialIndex: index,
        ),
        semanticLabel: images.length > 1
            ? '食事の写真 ${index + 1} / ${images.length}、拡大して見る'
            : '食事の写真、拡大して見る',
        child: StorageImage(
          value: images[index],
          bucket: StorageBuckets.messagePhotos,
          width: double.infinity,
          height: MealCard.photoHeight,
          fit: BoxFit.cover,
          placeholder: const FcPhotoPlaceholder(
            height: MealCard.photoHeight,
            radius: 0,
            label: '写真を読み込み中',
          ),
          errorWidget: const FcPhotoPlaceholder(
            height: MealCard.photoHeight,
            radius: 0,
            label: '写真を表示できません',
          ),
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
          MealCard(record: _mockLunch, onEdit: () {}),
        ],
      ),
    );

@Preview(name: 'MealCard - 直接記録（押せる・ダーク・文字 2.0）')
Widget previewMealCardEditableDarkLargeText() => _previewApp(
      Brightness.dark,
      2.0,
      MealCard(record: _mockManual, onEdit: () {}),
    );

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
