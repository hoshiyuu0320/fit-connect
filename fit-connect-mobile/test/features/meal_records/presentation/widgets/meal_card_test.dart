import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons/lucide_icons.dart';

import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_card.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/record_date_format.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/widgets/outbox_row_status_label.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/full_screen_image_viewer.dart';
import 'package:fit_connect_mobile/shared/widgets/storage_image.dart';

import '../meal_test_support.dart';
import 'meal_summary_card_test.dart' show pumpCard;

/// 1×1 の PNG（端末の写真のコピーにする本物のファイル）
const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0B, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0x00, 0x02, 0x00,
  0x00, 0x05, 0x00, 0x01, 0x7A, 0x5E, 0xAB, 0x3F, 0x00, 0x00, 0x00, 0x00,
  0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

/// 端末の写真のコピーを置くテストの一時フォルダ
late Directory _photoDir;

/// まだ端末にしかない写真の上げる先と、その端末のコピー
const _localPath = 'user-1/pending-photo-1.jpg';
File get _localFile => File('${_photoDir.path}/pending-photo-1.jpg');

/// 端末のファイル [file] を出す Image
Finder _fileImageOf(File file) => find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is FileImage &&
          (w.image as FileImage).file.path == file.path,
    );

/// 幅 [width] の画面に置く（pumpCard と同じ形で、幅を選べる）
Future<void> _pumpCardAt(
  WidgetTester tester,
  Widget child, {
  required double width,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = Size(width, 1600) * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: c!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.pageHorizontalCompact),
          child: child,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    _photoDir = Directory.systemTemp.createTempSync('meal_card_test');
    _localFile.writeAsBytesSync(_png);
  });
  tearDownAll(() => _photoDir.deleteSync(recursive: true));

  group('mealEstimateLabel', () {
    test('AI の推定は「推定」と明記し、値のある項目を「 · 」でつなぐ', () {
      final record = testMeal(
        '1',
        'lunch',
        todayAt(12, 30),
        calories: 640,
        protein: 38,
        fat: 18,
        carbs: 82,
        estimatedByAi: true,
      );
      expect(
        mealEstimateLabel(record),
        '推定 640 kcal · たんぱく質 38 g · 脂質 18 g · 炭水化物 82 g',
      );
    });

    test('手で入力した値には「推定」と書かない', () {
      final record = testMeal('1', 'lunch', todayAt(12, 30), calories: 520);
      expect(mealEstimateLabel(record), '520 kcal');
    });

    test('1 つも値が無ければ null（行ごと出さない）', () {
      expect(
          mealEstimateLabel(testMeal('1', 'lunch', todayAt(12, 30))), isNull);
    });

    test('一部だけでもある分を出す。千の位は区切る', () {
      final record = testMeal(
        '1',
        'dinner',
        todayAt(19, 0),
        calories: 1250,
        protein: 60.4,
        estimatedByAi: true,
      );
      expect(mealEstimateLabel(record), '推定 1,250 kcal · たんぱく質 60 g');
    });
  });

  group('MealCard', () {
    testWidgets('区分・日時・メモ・推定が正本どおりに並ぶ', (tester) async {
      final recordedAt = todayAt(12, 30);
      await pumpCard(
        tester,
        MealCard(
          record: testMeal(
            '1',
            'lunch',
            recordedAt,
            notes: '鶏むね肉のグリル定食',
            calories: 640,
            protein: 38,
            fat: 18,
            carbs: 82,
            estimatedByAi: true,
          ),
        ),
      );

      expect(find.text('昼食'), findsOneWidget);
      const weekdays = ['月', '火', '水', '木', '金', '土', '日'];
      expect(
        find.text(
          '${recordedAt.month}月${recordedAt.day}日'
          '（${weekdays[recordedAt.weekday - 1]}）12:30',
        ),
        findsOneWidget,
      );
      expect(find.text('鶏むね肉のグリル定食'), findsOneWidget);
      expect(
        find.text('推定 640 kcal · たんぱく質 38 g · 脂質 18 g · 炭水化物 82 g'),
        findsOneWidget,
      );
    });

    testWidgets('絵文字を使わない（区分・時刻・カロリー・写真の件数）', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal(
            '1',
            'breakfast',
            todayAt(8, 10),
            notes: 'ごはん',
            calories: 380,
            images: const ['a.jpg', 'b.jpg'],
          ),
        ),
      );

      final emoji =
          RegExp(r'[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}]', unicode: true);
      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '');
      expect(texts.where(emoji.hasMatch), isEmpty);
    });

    testWidgets('推定が無い食事は推定の行を出さない', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'breakfast', todayAt(8, 10), notes: 'ごはん・卵'),
        ),
      );

      expect(find.text('ごはん・卵'), findsOneWidget);
      expect(find.textContaining('推定'), findsNothing);
      expect(find.textContaining('kcal'), findsNothing);
    });

    testWidgets('写真が 1 枚も無い記録は写真欄を出さず、見出しがカードの上端から始まる', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'breakfast', todayAt(8, 10), notes: 'ごはん'),
        ),
      );

      expect(find.byType(FcPhotoPlaceholder), findsNothing);
      expect(find.text('写真なし'), findsNothing);
      // 余白は上 14・左右 20・下 18（写真ありの文字の部分と同じ）
      final card = tester.getRect(find.byType(FcCard));
      final head = tester.getRect(find.byType(FcCardHead));
      expect(head.left - card.left, 20);
      expect(card.right - head.right, 20);
      expect(head.top - card.top, 14);
      final memo = tester.getRect(find.text('ごはん'));
      expect(card.bottom - memo.bottom, greaterThanOrEqualTo(18));
    });

    testWidgets('空の images（[]）も写真なしとして扱う', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'lunch', todayAt(12, 0),
              notes: '定食', images: const []),
        ),
      );
      expect(find.byType(FcPhotoPlaceholder), findsNothing);
    });

    testWidgets('写真があるときは高さ 176 の写真欄が上端にあり、取得できないあいだ・失敗時は代替面', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'lunch', todayAt(12, 0),
              notes: '定食', images: const ['a.jpg']),
        ),
      );

      final placeholder =
          tester.widget<FcPhotoPlaceholder>(find.byType(FcPhotoPlaceholder));
      expect(placeholder.height, 176);
      expect(placeholder.radius, 0);
      final card = tester.getRect(find.byType(FcCard));
      final photo = tester.getRect(find.byType(FcPhotoPlaceholder));
      expect(photo.top, card.top);
      expect(photo.height, 176);
      // 写真の下から文字の部分が始まる（上余白 14）
      final head = tester.getRect(find.byType(FcCardHead));
      expect(head.top - photo.bottom, 14);
    });

    testWidgets('メモも推定も無ければ、区分と日時の 2 つの文字だけになる（直接記録の行）', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'snack', todayAt(15, 0), source: 'manual'),
        ),
      );

      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .toList();
      expect(texts, hasLength(2));
      expect(texts, contains('間食'));
    });

    testWidgets('メッセージから入った行は、区分・日時に「メッセージから」を小さく足す', (tester) async {
      await pumpCard(
        tester,
        MealCard(record: testMeal('1', 'snack', todayAt(15, 0))),
      );

      final texts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .toList();
      expect(texts, hasLength(3));
      expect(texts, containsAll(['間食', 'メッセージから']));
      // 小さく（キャプション 12）、最後に出す
      final label = tester.widget<Text>(find.text('メッセージから'));
      expect(label.style?.fontSize, 12);
      expect(
        tester.getTopLeft(find.text('メッセージから')).dy,
        greaterThan(tester.getBottomLeft(find.byType(FcCardHead)).dy),
      );
    });

    testWidgets('直接記録の行には出どころを出さない（「手入力」も出さない）', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'lunch', todayAt(12, 0),
              notes: '定食', source: 'manual'),
        ),
      );
      expect(find.text('メッセージから'), findsNothing);
      expect(find.textContaining('手入力'), findsNothing);
    });

    testWidgets('文字 1.35 倍でも長いメモが折り返し、はみ出さない', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal(
            '1',
            'dinner',
            todayAt(19, 45),
            notes: '鮭のムニエル、温野菜のサラダ、もち麦ごはん、わかめと豆腐の味噌汁、ヨーグルト',
            calories: 1250,
            protein: 60,
            fat: 30,
            carbs: 150,
            estimatedByAi: true,
          ),
        ),
        textScale: 1.35,
      );

      expect(tester.takeException(), isNull);
      expect(find.textContaining('鮭のムニエル'), findsOneWidget);
    });
  });

  group('MealCard（押せるかは呼ぶ側が決める: onEdit があるときだけ）', () {
    Finder chevron() => find.byIcon(LucideIcons.chevronRight);

    testWidgets('直接記録の行: 右に矢印、押すと onEdit。押せる範囲は 44 以上', (tester) async {
      var edited = 0;
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'lunch', todayAt(12, 30),
              notes: '鶏むね肉のグリル定食', source: 'manual'),
          onEdit: () => edited++,
        ),
      );

      expect(chevron(), findsOneWidget);
      expect(find.byType(FcPressable), findsOneWidget);
      expect(
        tester.getSize(find.byType(FcPressable)).height,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(find.text('鶏むね肉のグリル定食'));
      await tester.pump();
      expect(edited, 1);
      // 矢印は文字の右（カードの右端の余白の内側）
      final card = tester.getRect(find.byType(FcCard));
      final arrow = tester.getRect(chevron());
      expect(card.right - arrow.right, 20);
    });

    testWidgets('直接記録の行の読み上げは「区分、日時、メモ、推定。編集する」のボタン', (tester) async {
      final handle = tester.ensureSemantics();
      final recordedAt = todayAt(12, 30);
      await pumpCard(
        tester,
        MealCard(
          record: testMeal(
            '1',
            'lunch',
            recordedAt,
            notes: '鶏むね肉のグリル定食',
            calories: 640,
            protein: 38,
            fat: 18,
            carbs: 82,
            estimatedByAi: true,
            source: 'manual',
          ),
          onEdit: () {},
        ),
      );

      const weekdays = ['月', '火', '水', '木', '金', '土', '日'];
      final date = '${recordedAt.month}月${recordedAt.day}日'
          '（${weekdays[recordedAt.weekday - 1]}）12:30';
      final label = '昼食、$date、鶏むね肉のグリル定食、'
          '推定 640 kcal · たんぱく質 38 g · 脂質 18 g · 炭水化物 82 g。編集する';
      expect(
        tester.getSemantics(find.bySemanticsLabel(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      handle.dispose();
    });

    testWidgets('メッセージから入った行（タブは onEdit を渡さない）: 押せず、矢印も「編集する」も無い',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpCard(
        tester,
        MealCard(record: testMeal('1', 'lunch', todayAt(12, 30), notes: '定食')),
      );

      expect(chevron(), findsNothing);
      expect(find.byType(FcPressable), findsNothing);
      expect(find.text('メッセージから'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('編集する')), findsNothing);
      handle.dispose();
    });

    testWidgets('onEdit が無ければ、直接記録の行も押せない', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'lunch', todayAt(12, 30),
              notes: '定食', source: 'manual'),
        ),
      );
      expect(chevron(), findsNothing);
      expect(find.byType(FcPressable), findsNothing);
    });

    testWidgets('押せる行でも、写真を押したときは今のまま写真を開く（編集は開かない）', (tester) async {
      final handle = tester.ensureSemantics();
      var edited = 0;
      await pumpCard(
        tester,
        MealCard(
          record: testMeal('1', 'lunch', todayAt(12, 30),
              notes: '定食', images: const ['a.jpg'], source: 'manual'),
          onEdit: () => edited++,
        ),
      );

      // 写真の読み上げ（拡大して見る）は、押せる文字の部分にまとめられずに残る
      expect(find.bySemanticsLabel('食事の写真、拡大して見る'), findsOneWidget);
      await tester.tap(find.byType(FcPhotoPlaceholder));
      await tester.pumpAndSettle();
      expect(find.byType(FullScreenImageViewer), findsOneWidget);
      expect(edited, 0);
      handle.dispose();
    });

    for (final brightness in Brightness.values) {
      testWidgets('押せる行: 文字 2.0（${brightness.name}）でもはみ出さない', (tester) async {
        await pumpCard(
          tester,
          MealCard(
            record: testMeal(
              '1',
              'dinner',
              todayAt(19, 45),
              notes: '鮭のムニエル、温野菜のサラダ、もち麦ごはん、わかめと豆腐の味噌汁',
              calories: 1250,
              protein: 60,
              estimatedByAi: true,
              source: 'manual',
            ),
            onEdit: () {},
          ),
          brightness: brightness,
          textScale: 2.0,
        );
        expect(tester.takeException(), isNull);
        expect(chevron(), findsOneWidget);
      });
    }
  });

  group('MealCard（送信キュー）', () {
    Finder chevron() => find.byIcon(LucideIcons.chevronRight);
    final recordedAt = todayAt(12, 30);
    final date = recordDateTimeLabel(recordedAt);

    /// 直接記録の昼食（推定あり）
    MealRecord manualLunch({List<String>? images}) => testMeal(
          '1',
          'lunch',
          recordedAt,
          notes: '鶏むね肉のグリル定食',
          calories: 640,
          estimatedByAi: true,
          images: images,
          source: 'manual',
        );
    const spokenParts = '昼食、';

    testWidgets('ラベルは出どころと同じ所（文字の部分の最後）に、文字とアイコンで出す', (tester) async {
      await pumpCard(
        tester,
        MealCard(
          record: manualLunch(),
          statusLabel: OutboxRowLabel.pending,
          onEdit: () {},
        ),
      );

      final label = find.byType(OutboxRowStatusLabel);
      expect(label, findsOneWidget);
      expect(
        tester.widget<OutboxRowStatusLabel>(label).label,
        OutboxRowLabel.pending,
      );
      expect(find.byIcon(LucideIcons.clock), findsOneWidget);
      // 推定の行の下（間 4）
      final estimate = tester.getRect(find.textContaining('推定 640 kcal'));
      expect(tester.getRect(label).top - estimate.bottom, AppSpacing.xs);
      // 直接記録の行なので出どころは出さない
      expect(find.text('メッセージから'), findsNothing);
    });

    testWidgets('ラベルが無ければ今のまま（ラベルを出さない）', (tester) async {
      await pumpCard(tester, MealCard(record: manualLunch(), onEdit: () {}));
      expect(find.byType(OutboxRowStatusLabel), findsNothing);
    });

    for (final (label, suffix) in [
      (OutboxRowLabel.pending, '送信待ち。編集する'),
      (OutboxRowLabel.pendingUpdate, '変更を送信待ち。編集する'),
      (OutboxRowLabel.failed, '送れませんでした'),
    ]) {
      testWidgets('押せる行（${label.text}）: 矢印があり、読み上げは「…。$suffix」のボタン',
          (tester) async {
        final handle = tester.ensureSemantics();
        var taps = 0;
        await pumpCard(
          tester,
          MealCard(
            record: manualLunch(),
            statusLabel: label,
            onEdit: () => taps++,
          ),
        );

        expect(chevron(), findsOneWidget);
        final spoken = '$spokenParts$date、鶏むね肉のグリル定食、推定 640 kcal。$suffix';
        expect(
          tester.getSemantics(find.bySemanticsLabel(spoken)),
          isSemantics(label: spoken, isButton: true, hasTapAction: true),
        );
        await tester.tap(find.text('鶏むね肉のグリル定食'));
        await tester.pump();
        expect(taps, 1);
        handle.dispose();
      });
    }

    testWidgets('押せない行（削除を送信待ち。onEdit なし）: 矢印が無く、ラベルまでを 1 つに読む（ボタンとは読まない）',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpCard(
        tester,
        MealCard(
            record: manualLunch(), statusLabel: OutboxRowLabel.pendingDelete),
      );

      expect(chevron(), findsNothing);
      expect(find.byType(FcPressable), findsNothing);
      final spoken = '$spokenParts$date、鶏むね肉のグリル定食、推定 640 kcal。削除を送信待ち';
      expect(
        tester.getSemantics(find.bySemanticsLabel(spoken)),
        isSemantics(label: spoken, isButton: false, hasTapAction: false),
      );
      expect(find.bySemanticsLabel(RegExp('編集する')), findsNothing);
      handle.dispose();
    });

    testWidgets('まだ端末にしかない写真は端末のファイルで出す（署名 URL を読まない）。大きさ・読み上げはストレージの写真と同じ',
        (tester) async {
      final handle = tester.ensureSemantics();
      await pumpCard(
        tester,
        MealCard(
          record: manualLunch(images: const [_localPath]),
          statusLabel: OutboxRowLabel.pending,
          localPhotos: {_localPath: _localFile},
          onEdit: () {},
        ),
      );

      expect(_fileImageOf(_localFile), findsOneWidget);
      expect(find.byType(StorageImage), findsNothing);
      // 写真の欄はカードの上端から高さ 176・カードの幅いっぱい（角丸はカードのクリップ）
      final card = tester.getRect(find.byType(FcCard));
      final photo = tester.getRect(_fileImageOf(_localFile));
      expect(photo.top, card.top);
      expect(photo.height, MealCard.photoHeight);
      expect(photo.width, card.width);
      expect(find.bySemanticsLabel('食事の写真、拡大して見る'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('端末の写真とストレージの写真が混ざっていても、写真ごとに選ぶ（読み上げは何枚目か）', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpCard(
        tester,
        MealCard(
          record: manualLunch(images: const [_localPath, 'user-1/stored.jpg']),
          localPhotos: {_localPath: _localFile},
          onEdit: () {},
        ),
      );

      // 1 枚目（端末）
      expect(_fileImageOf(_localFile), findsOneWidget);
      expect(find.bySemanticsLabel('食事の写真 1 / 2、拡大して見る'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
            (w) => w is StorageImage && w.value == _localPath),
        findsNothing,
      );
      // 2 枚目（ストレージ）へめくる
      await tester.drag(find.byType(PageView), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is StorageImage && w.value == 'user-1/stored.jpg',
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('食事の写真 2 / 2、拡大して見る'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('端末の写真を押すと、拡大の画面もそのファイルで出す（編集は開かない）', (tester) async {
      var edited = 0;
      await pumpCard(
        tester,
        MealCard(
          record: manualLunch(images: const [_localPath]),
          localPhotos: {_localPath: _localFile},
          onEdit: () => edited++,
        ),
      );

      await tester.tap(_fileImageOf(_localFile));
      // 拡大の画面は、ファイルを読み終えるまで進み具合の輪が回り続けるので、開く動きの分だけ進める
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      final viewer = find.byType(FullScreenImageViewer);
      expect(viewer, findsOneWidget);
      expect(
        tester
            .widget<FullScreenImageViewer>(viewer)
            .localFiles
            .map((path, file) => MapEntry(path, file.path)),
        {_localPath: _localFile.path},
      );
      expect(
        find.descendant(of: viewer, matching: _fileImageOf(_localFile)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: viewer, matching: find.byType(StorageImage)),
        findsNothing,
      );
      expect(edited, 0);
    });

    testWidgets('ストレージの写真の拡大の画面には、端末のファイルを渡さない（今のまま）', (tester) async {
      await pumpCard(
        tester,
        MealCard(record: manualLunch(images: const ['user-1/stored.jpg'])),
      );

      await tester.tap(find.byType(FcPhotoPlaceholder));
      await tester.pumpAndSettle();
      final viewer = find.byType(FullScreenImageViewer);
      expect(tester.widget<FullScreenImageViewer>(viewer).localFiles, isEmpty);
      expect(
        find.descendant(of: viewer, matching: find.byType(StorageImage)),
        findsOneWidget,
      );
    });

    for (final brightness in Brightness.values) {
      testWidgets('幅 320・文字 2.0（${brightness.name}）でも、ラベル・端末の写真の行がはみ出さない',
          (tester) async {
        await _pumpCardAt(
          tester,
          Column(
            children: [
              for (final label in OutboxRowLabel.values) ...[
                MealCard(
                  key: ValueKey(label),
                  record: testMeal(
                    label.name,
                    'dinner',
                    todayAt(19, 45),
                    notes: '鮭のムニエル、温野菜のサラダ、もち麦ごはん、わかめと豆腐の味噌汁',
                    calories: 1250,
                    protein: 60,
                    estimatedByAi: true,
                    images: label == OutboxRowLabel.pending
                        ? const [_localPath]
                        : null,
                    source: 'manual',
                  ),
                  statusLabel: label,
                  localPhotos: label == OutboxRowLabel.pending
                      ? {_localPath: _localFile}
                      : const {},
                  onEdit: label == OutboxRowLabel.pendingDelete ? null : () {},
                ),
                const SizedBox(height: AppSpacing.cardGap),
              ],
            ],
          ),
          width: 320,
          brightness: brightness,
          textScale: 2.0,
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(OutboxRowStatusLabel), findsNWidgets(4));
        expect(chevron(), findsNWidgets(3));
      });
    }
  });
}
