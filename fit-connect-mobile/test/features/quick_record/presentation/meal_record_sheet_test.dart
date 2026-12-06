import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/data/meal_estimation_api.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/utils/meal_estimation_payload.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/chat_input.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/meal_estimation_confirm_view.dart';
import 'package:fit_connect_mobile/features/quick_record/data/meal_estimator.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/meal_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_date_time_field.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_sheet_frame.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/trainer_share_toggle.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/subscription/providers/ai_features_enabled_provider.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

import '../fakes.dart';

/// 食事の記録のシート（showMealRecordSheet）のテスト。
///
/// 書き込みは FakeRecordWriteService、写真は FakeRecordPhotoStorage（通常は `user-1/photo-<n>.jpg`、
/// 推定用は `user-1/ai/photo-<n>.jpg`。n は上がった順の通し番号）、推定は FakeMealEstimator に差し替える。
/// 写真を選ぶのは偽の picker（押すたびに meal-photo-1.png, 2, … の本物の小さな PNG を返す）

const _emptyErrorText = '内容か写真のどちらかを入れてください';
const _longCreateFailure = '記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';
const _longUpdateFailure = '保存できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';
const _photoFailure = '写真を保存できませんでした。入力と写真はそのまま残しています。通信の状態を確認して、もう一度お試しください。';

/// UUID v4 の形
final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// 1×1 の PNG（写真のタイルが読む本物のファイルにする）
const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0B, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0x00, 0x02, 0x00,
  0x00, 0x05, 0x00, 0x01, 0x7A, 0x5E, 0xAB, 0x3F, 0x00, 0x00, 0x00, 0x00,
  0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

late Directory _photoDir;

/// 選ぶ写真 [n]（meal-photo-n.png）
File _photo(int n) => File('${_photoDir.path}/meal-photo-$n.png');

/// 写真を選ぶ偽物。押すたびに次の写真（1, 2, …）を返す。[cancel] なら選ばない（null）
class _FakePicker {
  var calls = 0;
  var _next = 0;
  bool cancel = false;

  Future<File?> call(BuildContext context) async {
    calls++;
    if (cancel) return null;
    return _photo(++_next);
  }
}

typedef _Fakes = ({
  FakeRecordWriteService service,
  FakeRecordPhotoStorage storage,
  FakeMealEstimator estimator,
  _FakePicker picker,
});

/// 今日の [hour]:[minute]（端末の時間帯）
DateTime _todayAt(int hour, int minute) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, hour, minute);
}

/// 直接記録した食事の行（推定の値あり・写真 2 枚）。日時の既定は今日の 0:00
/// （いつテストを流しても今より前で、日時を変えられる範囲の中）
MealRecord _manualMeal({
  String id = 'meal-manual-1',
  String mealType = 'dinner',
  String? notes = '鮭の塩焼き',
  List<String>? images = const ['user-1/old-1.jpg', 'user-1/old-2.jpg'],
  bool estimated = true,
}) {
  final at = _todayAt(0, 0);
  final totals = fakeMealEstimation.totals;
  return MealRecord(
    id: id,
    clientId: 'client-1',
    mealType: mealType,
    notes: notes,
    images: images,
    calories: estimated ? totals.calories : null,
    proteinG: estimated ? totals.proteinG : null,
    fatG: estimated ? totals.fatG : null,
    carbsG: estimated ? totals.carbsG : null,
    estimatedByAi: estimated,
    aiFoods: estimated ? fakeMealEstimation.foods : null,
    aiSource: estimated ? 'photo' : null,
    recordedAt: at,
    source: 'manual',
    createdAt: at,
    updatedAt: at,
  );
}

/// シートを開くページを置き、「開く」でシートを開く
Future<_Fakes> _openSheet(
  WidgetTester tester, {
  FakeRecordWriteService? service,
  FakeRecordPhotoStorage? storage,
  FakeMealEstimator? estimator,
  MealRecord? editing,
  String? initialMealType = 'lunch',
  String? trainerId = 'trainer-1',
  bool aiEnabled = true,
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
}) async {
  final _Fakes fakes = (
    service: service ?? FakeRecordWriteService(),
    storage: storage ?? FakeRecordPhotoStorage(),
    estimator: estimator ?? FakeMealEstimator(),
    picker: _FakePicker(),
  );
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        recordWriteServiceProvider.overrideWithValue(fakes.service),
        recordPhotoStorageProvider.overrideWithValue(fakes.storage),
        mealEstimatorProvider.overrideWithValue(fakes.estimator),
        aiFeaturesEnabledProvider.overrideWith((ref) async => aiEnabled),
        currentTrainerIdProvider.overrideWithValue(trainerId),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode:
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: app!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => showMealRecordSheet(
                  context,
                  editing: editing,
                  initialMealType: initialMealType,
                  pickImage: fakes.picker.call,
                ),
                child: const Text('開く'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('開く'));
  await tester.pumpAndSettle();
  return fakes;
}

Finder get _sheet => find.byType(MealRecordSheet);

/// シートの入力欄（見出しで探す）
Finder _field(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is FcTextField && w.label == label),
      matching: find.byType(TextField),
    );

Finder get _contentField => _field('内容');

String _textOf(WidgetTester tester, Finder field) =>
    tester.widget<TextField>(field).controller!.text;

Finder _button(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(FcButton));

Future<void> _tapPrimary(WidgetTester tester, String label) async {
  await tester.tap(_button(label));
  await tester.pumpAndSettle();
}

String _selectedMealType(WidgetTester tester) => tester
    .widget<FcSegmentedControl<String>>(
      find.byType(FcSegmentedControl<String>),
    )
    .selected;

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// 「追加」で写真を 1 枚足す
Future<void> _addPhoto(WidgetTester tester) =>
    _tapVisible(tester, find.text('追加'));

/// 写真 [n] の「×」
Future<void> _removePhoto(WidgetTester tester, int n) =>
    _tapVisible(tester, find.bySemanticsLabel('写真 $n を削除'));

/// 「AI で推定」
Future<void> _estimate(WidgetTester tester) =>
    _tapVisible(tester, find.text('AI で推定'));

/// 「トレーナーにも送る」を切り替える
Future<void> _tapShare(WidgetTester tester) =>
    _tapVisible(tester, find.text('トレーナーにも送る'));

Future<void> _close(WidgetTester tester) async {
  await tester.tap(find.byType(FcCloseButton));
  await tester.pumpAndSettle();
}

/// 閉じて「入力を破棄しますか？」で「破棄する」
Future<void> _discard(WidgetTester tester) async {
  await _close(tester);
  expect(find.text('入力を破棄しますか？'), findsOneWidget);
  await tester.tap(find.text('破棄する'));
  await tester.pumpAndSettle();
}

/// 「この記録を削除」→「削除する」
Future<void> _delete(WidgetTester tester) async {
  await tester.tap(find.text('この記録を削除'));
  await tester.pumpAndSettle();
  expect(find.text('この記録を削除しますか？'), findsOneWidget);
  await tester.tap(find.text('削除する'));
  await tester.pumpAndSettle();
}

RecordDateTimeField _dateField(WidgetTester tester) =>
    tester.widget<RecordDateTimeField>(find.byType(RecordDateTimeField));

TrainerShareToggle _toggle(WidgetTester tester) =>
    tester.widget<TrainerShareToggle>(find.byType(TrainerShareToggle));

/// 「日時を選ぶ」で、日付の列を今日から 1 日前へ回して「決定」（読み上げを有効にしてから呼ぶ）
Future<void> _pickYesterday(WidgetTester tester) async {
  await _tapVisible(tester, find.byType(RecordDateTimeField));
  tester.semantics.decrease(find.semantics.byValue('今日'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('決定'));
  await tester.pumpAndSettle();
}

/// 日時の行の値（端末の時間帯）。`12月5日（金）7:30`
String _dateLabel(DateTime d) {
  const weekdays = ['月', '火', '水', '木', '金', '土', '日'];
  final local = d.toLocal();
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.month}月${local.day}日（${weekdays[local.weekday - 1]}）'
      '${local.hour}:$minute';
}

/// 推定の失敗（回数の上限）
final _rateLimited =
    MealEstimationException(MealEstimationErrorCode.rateLimit, 'rate limit');

void main() {
  setUpAll(() {
    _photoDir = Directory.systemTemp.createTempSync('meal_record_sheet_test');
    for (var n = 1; n <= 6; n++) {
      _photo(n).writeAsBytesSync(_png);
    }
  });
  tearDownAll(() => _photoDir.deleteSync(recursive: true));

  group('作成の見た目', () {
    testWidgets(
        '題名「食事を記録」・区分・内容（複数行）・写真「追加」・「AI で推定」・日時「今」・スイッチ・主ボタン「記録する」。削除は無い',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _openSheet(tester);

      expect(_sheet, findsOneWidget);
      expect(
        tester.getSemantics(find.text('食事を記録')),
        isSemantics(label: '食事を記録', isHeader: true),
      );
      for (final label in ['朝食', '昼食', '夕食', '間食']) {
        expect(find.text(label), findsOneWidget);
      }
      expect(_selectedMealType(tester), 'lunch');
      expect(_textOf(tester, _contentField), isEmpty);
      expect(tester.widget<TextField>(_contentField).maxLines, greaterThan(1));
      expect(find.text('写真'), findsOneWidget);
      expect(find.bySemanticsLabel('写真を追加'), findsOneWidget);
      expect(find.text('AI で推定'), findsOneWidget);
      // 内容も写真も無いうちは推定できない
      expect(tester.widget<FcButton>(_button('AI で推定')).onPressed, isNull);
      expect(find.text('日時'), findsOneWidget);
      expect(find.text('今'), findsOneWidget);
      expect(_dateField(tester).value, isNull);
      expect(find.text('トレーナーにも送る'), findsOneWidget);
      expect(_toggle(tester).value, isFalse);
      expect(_button('記録する'), findsOneWidget);
      expect(find.byType(RecordDeleteButton), findsNothing);
      handle.dispose();
    });

    testWidgets('区分の既定は今の時刻で決まる（initialMealType が無いとき・読めないとき）', (tester) async {
      final expected = defaultMealTypeAt(DateTime.now());
      await _openSheet(tester, initialMealType: null);
      expect(_selectedMealType(tester), expected);

      await _close(tester);
      await _openSheet(tester, initialMealType: 'brunch');
      expect(_selectedMealType(tester), expected);
    });

    testWidgets('initialMealType を渡すと、その区分で開く', (tester) async {
      await _openSheet(tester, initialMealType: 'dinner');
      expect(_selectedMealType(tester), 'dinner');
    });

    testWidgets('AI の機能が使えないときは「AI で推定」を出さない', (tester) async {
      await _openSheet(tester, aiEnabled: false);
      expect(find.text('AI で推定'), findsNothing);
      expect(find.text('写真'), findsOneWidget);
    });

    testWidgets('担当トレーナーが分からないときは「トレーナーにも送る」を出さない', (tester) async {
      await _openSheet(tester, trainerId: null);
      expect(find.byType(TrainerShareToggle), findsNothing);
      expect(_button('記録する'), findsOneWidget);
    });
  });

  group('検証（内容か写真）', () {
    testWidgets('内容も写真も無いまま「記録する」: 写真の欄のすぐ下に知らせ、書き込まない', (tester) async {
      final fakes = await _openSheet(tester);

      await _tapPrimary(tester, '記録する');

      expect(find.text(_emptyErrorText), findsOneWidget);
      expect(fakes.service.log, isEmpty);
      expect(fakes.storage.uploadAttempts, isEmpty);
      expect(_sheet, findsOneWidget);
      // 写真の欄（「追加」）のすぐ下で、「AI で推定」より上
      final add = tester.getRect(find.bySemanticsLabel('写真を追加'));
      final error = tester.getRect(find.text(_emptyErrorText));
      expect(error.top, greaterThan(add.bottom));
      expect(error.bottom, lessThan(tester.getRect(_button('AI で推定')).top));
      // シート全体の失敗の知らせ（主ボタンの上）には出さない
      expect(find.byType(FcInlineNotice), findsNothing);
    });

    testWidgets('空白だけの内容は無いのと同じ', (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '   ');
      await _tapPrimary(tester, '記録する');

      expect(find.text(_emptyErrorText), findsOneWidget);
      expect(fakes.service.log, isEmpty);
    });

    testWidgets('内容を入れる・写真を足すと知らせは消える', (tester) async {
      await _openSheet(tester);

      await _tapPrimary(tester, '記録する');
      expect(find.text(_emptyErrorText), findsOneWidget);
      await tester.enterText(_contentField, '鮭');
      await tester.pump();
      expect(find.text(_emptyErrorText), findsNothing);

      await tester.enterText(_contentField, '');
      await _tapPrimary(tester, '記録する');
      expect(find.text(_emptyErrorText), findsOneWidget);
      await _addPhoto(tester);
      expect(find.text(_emptyErrorText), findsNothing);
    });
  });

  group('作成（記録する）', () {
    testWidgets(
        '内容だけ: 区分・内容で記録し、写真・推定は無く、日時は「今」（null）。id は UUID v4。閉じて「記録しました」',
        (tester) async {
      final fakes = await _openSheet(tester);

      await tester.tap(find.text('夕食'));
      await tester.pump();
      await tester.enterText(_contentField, '  鮭とごはん  ');
      await _tapPrimary(tester, '記録する');

      final call = fakes.service.createMealCalls.single;
      expect(call.id, matches(_uuidV4));
      expect(call.draft, MealDraft(mealType: 'dinner', content: '鮭とごはん'));
      expect(call.imagePaths, isEmpty);
      expect(call.estimateColumns, isNull);
      expect(call.recordedAt, isNull);
      expect(fakes.service.sendCalls, isEmpty);
      expect(fakes.estimator.calls, isEmpty);
      expect(_sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });

    testWidgets('写真だけでも記録できる。写真は記録するときに上げ、パスを画面の順で渡す（推定用には上げない）',
        (tester) async {
      final fakes = await _openSheet(tester);

      await _addPhoto(tester);
      await _addPhoto(tester);
      expect(fakes.storage.uploadAttempts, isEmpty, reason: '選んだだけでは上げない');
      await _tapPrimary(tester, '記録する');

      expect(
        fakes.storage.uploadAttempts.map((file) => file.path),
        [_photo(1).path, _photo(2).path],
      );
      expect(fakes.storage.estimateUploadAttempts, isEmpty);
      final call = fakes.service.createMealCalls.single;
      expect(call.draft, MealDraft(mealType: 'lunch'));
      expect(call.imagePaths, ['user-1/photo-1.jpg', 'user-1/photo-2.jpg']);
      expect(call.estimateColumns, isNull);
      // 記録に使った写真は消さない
      expect(fakes.storage.deleted, isEmpty);
      expect(find.text('記録しました'), findsOneWidget);
    });

    testWidgets('日時を選ぶと、その日時で記録する（スイッチは押せない・オフ）', (tester) async {
      final handle = tester.ensureSemantics();
      final fakes = await _openSheet(tester);

      await tester.enterText(_contentField, '鮭');
      await _pickYesterday(tester);
      final picked = _dateField(tester).value;
      expect(picked, isNotNull);
      expect(_toggle(tester).enabled, isFalse);
      expect(_toggle(tester).value, isFalse);
      await _tapPrimary(tester, '記録する');

      expect(fakes.service.createMealCalls.single.recordedAt, picked);
      handle.dispose();
    });
  });

  group('写真', () {
    testWidgets('3 枚まで足せ、3 枚で「追加」が消える。「×」（44×44）で外せる', (tester) async {
      final handle = tester.ensureSemantics();
      final fakes = await _openSheet(tester);

      for (var i = 0; i < 3; i++) {
        await _addPhoto(tester);
      }
      expect(fakes.picker.calls, 3);
      for (var n = 1; n <= 3; n++) {
        expect(find.bySemanticsLabel('写真 $n'), findsOneWidget);
      }
      expect(find.bySemanticsLabel('写真を追加'), findsNothing);
      expect(find.text('追加'), findsNothing);
      expect(
        tester.getSize(find.bySemanticsLabel('写真 1 を削除')),
        const Size(44, 44),
      );

      await _removePhoto(tester, 1);
      expect(find.bySemanticsLabel('写真 3'), findsNothing);
      expect(find.bySemanticsLabel('写真 2'), findsOneWidget);
      expect(find.bySemanticsLabel('写真を追加'), findsOneWidget);
      // 上げる前に外した写真は、消すものも無い
      expect(fakes.storage.deleted, isEmpty);
      handle.dispose();
    });

    testWidgets('写真を選ばなかったときは何も足さない', (tester) async {
      final fakes = await _openSheet(tester);
      fakes.picker.cancel = true;

      await _addPhoto(tester);

      expect(fakes.picker.calls, 1);
      expect(find.bySemanticsLabel('写真 1'), findsNothing);
      expect(find.bySemanticsLabel('写真を追加'), findsOneWidget);
    });

    testWidgets('1 枚でも上がらなければ記録しない（写真の失敗の文言を主ボタンの上に）。送り直しは上がらなかった写真だけを上げる',
        (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '定食');
      await _addPhoto(tester);
      await _addPhoto(tester);
      fakes.storage.failingFiles.add(_photo(2).path);

      await _tapPrimary(tester, '記録する');

      expect(fakes.service.log, isEmpty);
      expect(find.text(_photoFailure), findsOneWidget);
      final notice = tester.getRect(find.byType(FcInlineNotice));
      final button = tester.getRect(_button('記録する'));
      expect(button.top - notice.bottom, AppSpacing.md);
      // 入力と写真は残る。上がった写真は消さない（送り直しで使う）
      expect(_textOf(tester, _contentField), '定食');
      expect(find.bySemanticsLabel('写真 2'), findsOneWidget);
      expect(fakes.storage.deleted, isEmpty);

      fakes.storage.failingFiles.clear();
      await _tapPrimary(tester, '記録する');

      expect(
        fakes.storage.uploadAttempts.map((file) => file.path),
        [_photo(1).path, _photo(2).path, _photo(2).path],
      );
      expect(
        fakes.service.createMealCalls.single.imagePaths,
        ['user-1/photo-1.jpg', 'user-1/photo-2.jpg'],
      );
      expect(_sheet, findsNothing);
      expect(fakes.storage.deleted, isEmpty);
    });

    testWidgets('送る（スイッチ オン）ときの写真の失敗は、チャットと同じ文言', (tester) async {
      final fakes = await _openSheet(tester);
      await _addPhoto(tester);
      fakes.storage.failingFiles.add(_photo(1).path);
      await _tapShare(tester);

      await _tapPrimary(tester, '送る');

      expect(find.text(ChatInput.photoFailedMessage), findsOneWidget);
      expect(fakes.service.log, isEmpty);
    });

    testWidgets('書き込みが失敗したら、送り直しで写真を上げ直さず、同じ記録の id で送る', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('Failed host lookup');
      final fakes = await _openSheet(tester, service: service);
      await _addPhoto(tester);

      await _tapPrimary(tester, '記録する');
      expect(find.text(_longCreateFailure), findsOneWidget);
      expect(find.bySemanticsLabel('写真 1'), findsOneWidget);
      await _tapPrimary(tester, '記録する');

      expect(fakes.storage.uploadAttempts, hasLength(1));
      final calls = service.createMealCalls;
      expect(calls, hasLength(2));
      expect(calls[1].id, calls[0].id);
      expect(calls[1].imagePaths, ['user-1/photo-1.jpg']);
      expect(_sheet, findsNothing);
    });

    testWidgets('写真を上げている間は「記録しています…」で入力を固め、閉じるボタン・背景・戻るで閉じない', (tester) async {
      final storage = FakeRecordPhotoStorage()..hold = Completer<void>();
      final fakes = await _openSheet(tester, storage: storage);
      await _addPhoto(tester);

      await tester.tap(_button('記録する'));
      await tester.pump();

      expect(find.text('記録しています…'), findsOneWidget);
      expect(tester.widget<TextField>(_contentField).enabled, isFalse);
      await tester.tap(find.byType(FcCloseButton), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(fakes.service.log, isEmpty);

      storage.hold!.complete();
      await tester.pumpAndSettle();
      expect(fakes.service.createMealCalls, hasLength(1));
      expect(_sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });
  });

  group('トレーナーにも送る', () {
    testWidgets('オンにすると日時は「今」で押せず、主ボタンは「送る」。タグの文字列・タグ・写真で送り、記録はしない',
        (tester) async {
      final fakes = await _openSheet(tester);
      await tester.tap(find.text('夕食'));
      await tester.pump();
      await tester.enterText(_contentField, '鮭とごはん');
      await _addPhoto(tester);

      await _tapShare(tester);
      expect(_toggle(tester).value, isTrue);
      expect(_dateField(tester).enabled, isFalse);
      expect(find.text('送った時刻になります'), findsOneWidget);
      await _tapPrimary(tester, '送る');

      final call = fakes.service.sendCalls.single;
      expect(call.messageId, matches(_uuidV4));
      expect(call.kind, RecordKind.meal);
      expect(call.text, '#食事:夕食 鮭とごはん');
      expect(call.tags, ['#食事:夕食']);
      expect(call.imagePaths, ['user-1/photo-1.jpg']);
      expect(call.metadata, isNull);
      expect(fakes.service.createMealCalls, isEmpty);
      expect(_sheet, findsNothing);
      expect(find.text('送りました'), findsOneWidget);
    });

    testWidgets('内容が無ければ「#食事:昼食」だけ', (tester) async {
      final fakes = await _openSheet(tester);
      await _addPhoto(tester);
      await _tapShare(tester);
      await _tapPrimary(tester, '送る');

      final call = fakes.service.sendCalls.single;
      expect(call.text, '#食事:昼食');
      expect(call.tags, ['#食事:昼食']);
    });

    testWidgets('送れなければ ChatInput.sendFailedMessage。同じ入力の送り直しは同じメッセージの id',
        (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, '鮭');
      await _tapShare(tester);

      await _tapPrimary(tester, '送る');
      expect(find.text(ChatInput.sendFailedMessage), findsOneWidget);
      expect(_toggle(tester).value, isTrue);
      await _tapPrimary(tester, '送る');

      expect(service.sendCalls, hasLength(2));
      expect(service.sendCalls[1].messageId, service.sendCalls[0].messageId);
      expect(find.text('送りました'), findsOneWidget);
    });
  });

  group('送り直しで二重にしない（id の使い回し）', () {
    testWidgets('同じ入力の送り直しは同じ記録の id。内容・区分・写真を変えたら別の id', (tester) async {
      final service = FakeRecordWriteService();
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, '鮭');

      Future<void> fail() async {
        service.nextError = const SocketException('x');
        await _tapPrimary(tester, '記録する');
        expect(find.text(_longCreateFailure), findsOneWidget);
      }

      await fail();
      await fail();
      final first = service.createMealCalls.map((call) => call.id).toList();
      expect(first[1], first[0]);

      await tester.enterText(_contentField, '鮭とごはん');
      await fail();
      await tester.tap(find.text('夕食'));
      await tester.pump();
      await fail();
      await _addPhoto(tester);
      await fail();

      final ids = service.createMealCalls.map((call) => call.id).toList();
      expect(ids, hasLength(5));
      expect(ids.toSet(), hasLength(4));
    });

    testWidgets('入力を変えたら失敗の知らせを消す（内容・区分・写真・スイッチ）', (tester) async {
      final service = FakeRecordWriteService();
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, '鮭');

      Future<void> fail() async {
        service.nextError = const SocketException('x');
        await _tapPrimary(tester, '記録する');
        expect(find.text(_longCreateFailure), findsOneWidget);
      }

      await fail();
      await tester.enterText(_contentField, '鮭とごはん');
      await tester.pump();
      expect(find.text(_longCreateFailure), findsNothing);

      await fail();
      await tester.tap(find.text('朝食'));
      await tester.pump();
      expect(find.text(_longCreateFailure), findsNothing);

      await fail();
      await _addPhoto(tester);
      expect(find.text(_longCreateFailure), findsNothing);

      await fail();
      await _tapShare(tester);
      expect(find.text(_longCreateFailure), findsNothing);
    });
  });

  group('AI 推定', () {
    testWidgets('内容か写真があれば押せる', (tester) async {
      await _openSheet(tester);
      expect(tester.widget<FcButton>(_button('AI で推定')).onPressed, isNull);

      await tester.enterText(_contentField, '鮭');
      await tester.pump();
      expect(tester.widget<FcButton>(_button('AI で推定')).onPressed, isNotNull);

      await tester.enterText(_contentField, '');
      await tester.pump();
      expect(tester.widget<FcButton>(_button('AI で推定')).onPressed, isNull);
      await _addPhoto(tester);
      expect(tester.widget<FcButton>(_button('AI で推定')).onPressed, isNotNull);
    });

    testWidgets('成功: 推定用に写真を上げて推定し、確認へ。区分・内容・写真の欄は出さず、主ボタンは「この内容で記録する」',
        (tester) async {
      final fakes = await _openSheet(tester, initialMealType: 'dinner');
      await tester.enterText(_contentField, '鮭の塩焼き定食');
      await _addPhoto(tester);

      await _estimate(tester);

      expect(
        fakes.storage.estimateUploadAttempts.map((file) => file.path),
        [_photo(1).path],
      );
      expect(fakes.storage.uploadAttempts, isEmpty);
      final call = fakes.estimator.calls.single;
      expect(call.mealType, 'dinner');
      expect(call.content, '鮭の塩焼き定食');
      expect(call.imagePaths, ['user-1/ai/photo-1.jpg']);

      final confirm = tester.widget<MealEstimationConfirmView>(
        find.byType(MealEstimationConfirmView),
      );
      expect(confirm.imageValues, ['user-1/ai/photo-1.jpg']);
      expect(confirm.composedText, isNull);
      expect(confirm.showSendButton, isFalse);
      expect(find.text('推定結果を確認'), findsOneWidget);
      expect(find.text('写真からの推定（目安）'), findsOneWidget);
      expect(find.text('・鮭の塩焼き（200 kcal）'), findsOneWidget);
      expect(find.bySemanticsLabel('520kcal'), findsOneWidget);
      // 主ボタンはシートの下の 1 つだけ（確認の中に送信のボタンは出さない）
      expect(find.text('この内容で記録する'), findsOneWidget);
      expect(find.text('この内容で送信'), findsNothing);
      expect(find.text('送信される内容'), findsNothing);
      // 推定に使った入力（区分・内容・写真）は変えさせない
      expect(_contentField, findsNothing);
      expect(find.byType(FcSegmentedControl<String>), findsNothing);
      expect(find.text('AI で推定'), findsNothing);
      expect(find.bySemanticsLabel('写真を追加'), findsNothing);
      // 日時とスイッチは残る
      expect(find.byType(RecordDateTimeField), findsOneWidget);
      expect(find.byType(TrainerShareToggle), findsOneWidget);
      expect(fakes.service.log, isEmpty);
    });

    testWidgets('推定ありの記録: 写真は推定用のパスのまま（上げ直さない）で、推定の列（ai_source は photo）を書く',
        (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '鮭の塩焼き定食');
      await _addPhoto(tester);
      await _estimate(tester);

      await _tapPrimary(tester, 'この内容で記録する');

      final call = fakes.service.createMealCalls.single;
      expect(call.id, matches(_uuidV4));
      expect(call.draft, MealDraft(mealType: 'lunch', content: '鮭の塩焼き定食'));
      expect(call.imagePaths, ['user-1/ai/photo-1.jpg']);
      expect(
        call.estimateColumns,
        mealEstimationColumns(fakeMealEstimation, source: 'photo'),
      );
      expect(call.estimateColumns!['ai_source'], 'photo');
      expect(call.estimateColumns!['estimated_by_ai'], isTrue);
      expect(call.recordedAt, isNull);
      expect(fakes.storage.uploadAttempts, isEmpty);
      expect(fakes.storage.deleted, isEmpty);
      expect(_sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });

    testWidgets('写真なしの推定: 推定用に何も上げず、ai_source は text・写真は空', (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '鮭の塩焼き定食');

      await _estimate(tester);
      expect(fakes.storage.estimateUploadAttempts, isEmpty);
      expect(fakes.estimator.calls.single.imagePaths, isEmpty);
      expect(find.text('内容からの推定（目安）'), findsOneWidget);
      await _tapPrimary(tester, 'この内容で記録する');

      final call = fakes.service.createMealCalls.single;
      expect(call.imagePaths, isEmpty);
      expect(
        call.estimateColumns,
        mealEstimationColumns(fakeMealEstimation, source: 'text'),
      );
    });

    testWidgets('確認で合計を直すと、直した値で記録する', (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '鮭');
      await _estimate(tester);

      await _tapVisible(tester, find.text('修正'));
      await tester.enterText(_field('カロリー'), '600');
      await tester.pump();
      await _tapVisible(tester, find.text('完了'));
      await _tapPrimary(tester, 'この内容で記録する');

      final columns = fakes.service.createMealCalls.single.estimateColumns!;
      expect(columns['calories'], 600);
      // 修正の欄は整数で出し、その値で記録する（チャットの確認と同じ。28.5 → 29）
      expect(columns['protein_g'], 29);
      expect(columns['fat_g'], 12);
      expect(columns['carbs_g'], 70);
    });

    testWidgets('送る（スイッチ オン）: 主ボタン「この内容で送る」。推定を metadata に、写真は推定用のパスで送る',
        (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '鮭の塩焼き定食');
      await _addPhoto(tester);
      await _estimate(tester);

      await _tapShare(tester);
      expect(find.text('この内容で送る'), findsOneWidget);
      await _tapPrimary(tester, 'この内容で送る');

      final call = fakes.service.sendCalls.single;
      expect(call.text, '#食事:昼食 鮭の塩焼き定食');
      expect(call.tags, ['#食事:昼食']);
      expect(call.imagePaths, ['user-1/ai/photo-1.jpg']);
      expect(
        call.metadata,
        mealEstimationMetadata(fakeMealEstimation, source: 'photo'),
      );
      expect(fakes.service.createMealCalls, isEmpty);
      expect(fakes.storage.uploadAttempts, isEmpty);
      expect(find.text('送りました'), findsOneWidget);
    });

    testWidgets('推定しています…: 入力を固め、主ボタンは押せず、閉じない', (tester) async {
      final estimator = FakeMealEstimator()..hold = Completer<void>();
      final fakes = await _openSheet(tester, estimator: estimator);
      await tester.enterText(_contentField, '鮭');
      await tester.ensureVisible(find.text('AI で推定'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('AI で推定'));
      await tester.pump();

      expect(find.text('推定しています…'), findsOneWidget);
      expect(tester.widget<TextField>(_contentField).enabled, isFalse);
      expect(tester.widget<FcButton>(_button('記録する')).onPressed, isNull);
      await tester.tap(_button('記録する'), warnIfMissed: false);
      await tester.tap(find.byType(FcCloseButton), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(fakes.service.log, isEmpty);

      estimator.hold!.complete();
      await tester.pumpAndSettle();
      expect(find.text('推定結果を確認'), findsOneWidget);
      expect(fakes.estimator.calls, hasLength(1));
    });

    testWidgets('推定の失敗: 「AI で推定」のすぐ下に知らせ、入力は残る。そのまま「記録する」もできる', (tester) async {
      final estimator = FakeMealEstimator()..nextError = _rateLimited;
      final fakes = await _openSheet(tester, estimator: estimator);
      await tester.enterText(_contentField, '鮭');
      await _addPhoto(tester);

      await _estimate(tester);

      final text = mealEstimationErrorText(_rateLimited);
      expect(find.text(text), findsOneWidget);
      final notice = tester.getRect(find.byType(FcInlineNotice));
      final button = tester.getRect(_button('AI で推定'));
      expect(notice.top - button.bottom, AppSpacing.sm);
      expect(notice.bottom, lessThan(tester.getRect(find.text('日時')).top));
      expect(find.byType(MealEstimationConfirmView), findsNothing);
      expect(_textOf(tester, _contentField), '鮭');
      expect(find.bySemanticsLabel('写真 1'), findsOneWidget);

      await _tapPrimary(tester, '記録する');

      final call = fakes.service.createMealCalls.single;
      expect(call.estimateColumns, isNull);
      // 推定なしの記録は、通常の写真として上げる
      expect(call.imagePaths, ['user-1/photo-2.jpg']);
      // 推定用に上げた写真は記録に使わなかったので、閉じたあとに消す
      expect(fakes.storage.deleted, ['user-1/ai/photo-1.jpg']);
      expect(find.text('記録しました'), findsOneWidget);
    });

    testWidgets('入力を変えたら推定の失敗の知らせを消す', (tester) async {
      final estimator = FakeMealEstimator()..nextError = _rateLimited;
      await _openSheet(tester, estimator: estimator);
      await tester.enterText(_contentField, '鮭');
      await _estimate(tester);
      expect(find.text(mealEstimationErrorText(_rateLimited)), findsOneWidget);

      await tester.enterText(_contentField, '鮭とごはん');
      await tester.pump();
      expect(find.text(mealEstimationErrorText(_rateLimited)), findsNothing);
    });

    testWidgets('推定用の写真が 1 枚でも上がらなければ推定しない（通信エラー）。もう一度押すと上がらなかった写真だけを上げる',
        (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '鮭');
      await _addPhoto(tester);
      await _addPhoto(tester);
      fakes.storage.failingFiles.add(_photo(2).path);

      await _estimate(tester);

      expect(fakes.estimator.calls, isEmpty);
      expect(find.text('通信エラーが発生しました'), findsOneWidget);
      expect(find.byType(MealEstimationConfirmView), findsNothing);

      fakes.storage.failingFiles.clear();
      await _estimate(tester);

      expect(
        fakes.storage.estimateUploadAttempts.map((file) => file.path),
        [_photo(1).path, _photo(2).path, _photo(2).path],
      );
      expect(
        fakes.estimator.calls.single.imagePaths,
        ['user-1/ai/photo-1.jpg', 'user-1/ai/photo-2.jpg'],
      );
      expect(find.text('推定結果を確認'), findsOneWidget);
    });

    testWidgets('確認の「戻る」: 推定をやめて入力に戻り、推定用の写真を消す。推定し直すと上げ直す', (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '鮭');
      await _addPhoto(tester);
      await _estimate(tester);

      await _tapVisible(tester, find.text('戻る'));

      expect(find.byType(MealEstimationConfirmView), findsNothing);
      expect(_textOf(tester, _contentField), '鮭');
      expect(find.bySemanticsLabel('写真 1'), findsOneWidget);
      expect(find.text('AI で推定'), findsOneWidget);
      expect(_button('記録する'), findsOneWidget);
      expect(fakes.storage.deleted, ['user-1/ai/photo-1.jpg']);

      await _estimate(tester);
      expect(fakes.storage.estimateUploadAttempts, hasLength(2));
      expect(fakes.estimator.calls[1].imagePaths, ['user-1/ai/photo-2.jpg']);
    });

    testWidgets('推定ありの記録が失敗しても、渡した推定用の写真は「戻る」・破棄で消さない', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      final fakes = await _openSheet(tester, service: service);
      await tester.enterText(_contentField, '鮭');
      await _addPhoto(tester);
      await _estimate(tester);

      await _tapPrimary(tester, 'この内容で記録する');
      expect(find.text(_longCreateFailure), findsOneWidget);
      expect(find.byType(MealEstimationConfirmView), findsOneWidget);

      await _tapVisible(tester, find.text('戻る'));
      expect(fakes.storage.deleted, isEmpty);
      await _discard(tester);
      expect(_sheet, findsNothing);
      expect(fakes.storage.deleted, isEmpty);
    });

    testWidgets('推定ありの送り直しは同じ記録の id。合計を直したら別の id', (tester) async {
      final service = FakeRecordWriteService();
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, '鮭');
      await _estimate(tester);

      Future<void> fail() async {
        service.nextError = const SocketException('x');
        await _tapPrimary(tester, 'この内容で記録する');
        expect(find.text(_longCreateFailure), findsOneWidget);
      }

      await fail();
      await fail();
      await _tapVisible(tester, find.text('修正'));
      await tester.enterText(_field('カロリー'), '600');
      await tester.pump();
      await fail();

      final ids = service.createMealCalls.map((call) => call.id).toList();
      expect(ids[1], ids[0]);
      expect(ids[2], isNot(ids[0]));
    });

    testWidgets('編集では「AI で推定」を出さない（推定し直さない）', (tester) async {
      await _openSheet(tester, editing: _manualMeal());
      expect(find.text('AI で推定'), findsNothing);
    });
  });

  group('写真の後片付け', () {
    /// 写真 2 枚・内容あり。推定は失敗（推定用の写真は 2 枚とも上がる: ai/photo-1・ai/photo-2）、
    /// 記録は写真 2 が上がらずに止まる（通常の写真は photo-3 だけ上がる）
    Future<_Fakes> uploadButNotWrite(WidgetTester tester) async {
      final estimator = FakeMealEstimator()..nextError = _rateLimited;
      final fakes = await _openSheet(tester, estimator: estimator);
      await tester.enterText(_contentField, '鮭');
      await _addPhoto(tester);
      await _addPhoto(tester);
      await _estimate(tester);
      fakes.storage.failingFiles.add(_photo(2).path);
      await _tapPrimary(tester, '記録する');
      expect(find.text(_photoFailure), findsOneWidget);
      expect(fakes.storage.uploadedForEstimate,
          ['user-1/ai/photo-1.jpg', 'user-1/ai/photo-2.jpg']);
      expect(fakes.storage.uploaded, ['user-1/photo-3.jpg']);
      expect(fakes.storage.deleted, isEmpty);
      return fakes;
    }

    testWidgets('写真を外すと、その写真の上げた分（通常・推定用）を消す', (tester) async {
      final fakes = await uploadButNotWrite(tester);

      await _removePhoto(tester, 1);

      expect(
        fakes.storage.deleted,
        unorderedEquals(['user-1/ai/photo-1.jpg', 'user-1/photo-3.jpg']),
      );
    });

    testWidgets('破棄して閉じると、上げたが書き込みに渡していない写真（通常・推定用）を消す', (tester) async {
      final fakes = await uploadButNotWrite(tester);

      await _discard(tester);

      expect(_sheet, findsNothing);
      expect(fakes.service.log, isEmpty);
      expect(
        fakes.storage.deleted,
        unorderedEquals([
          'user-1/ai/photo-1.jpg',
          'user-1/ai/photo-2.jpg',
          'user-1/photo-3.jpg',
        ]),
      );
    });

    testWidgets('記録できたら、使わなかった写真（推定の前に上がった通常の写真）を消す', (tester) async {
      final fakes = await _openSheet(tester);
      await tester.enterText(_contentField, '鮭');
      await _addPhoto(tester);
      await _addPhoto(tester);
      fakes.storage.failingFiles.add(_photo(2).path);
      await _tapPrimary(tester, '記録する');
      expect(fakes.storage.uploaded, ['user-1/photo-1.jpg']);

      fakes.storage.failingFiles.clear();
      await _estimate(tester);
      await _tapPrimary(tester, 'この内容で記録する');

      expect(
        fakes.service.createMealCalls.single.imagePaths,
        ['user-1/ai/photo-2.jpg', 'user-1/ai/photo-3.jpg'],
      );
      expect(fakes.storage.deleted, ['user-1/photo-1.jpg']);
    });

    testWidgets('書き込みに渡した写真は、その書き込みが失敗しても、外す・破棄で消さない', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      final fakes = await _openSheet(tester, service: service);
      await _addPhoto(tester);
      await _addPhoto(tester);

      await _tapPrimary(tester, '記録する');
      expect(find.text(_longCreateFailure), findsOneWidget);
      await _removePhoto(tester, 2);
      expect(fakes.storage.deleted, isEmpty);

      await _discard(tester);
      expect(_sheet, findsNothing);
      expect(fakes.storage.deleted, isEmpty);
    });
  });

  group('閉じるときの確認（入力あり）', () {
    testWidgets('入力なし・区分だけを変えたときは、すぐ閉じる（トーストも書き込みもない）', (tester) async {
      final fakes = await _openSheet(tester);

      await tester.tap(find.text('夕食'));
      await tester.pump();
      await _close(tester);

      expect(_sheet, findsNothing);
      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(fakes.service.log, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    for (final (name, input) in <(String, Future<void> Function(WidgetTester))>[
      ('内容を入れて', (t) => t.enterText(_contentField, '鮭')),
      ('写真を足して', _addPhoto),
    ]) {
      testWidgets('$name閉じると「入力を破棄しますか？」。破棄すると閉じ、何も書かない', (tester) async {
        final fakes = await _openSheet(tester);

        await input(tester);
        await tester.pump();
        await _discard(tester);

        expect(_sheet, findsNothing);
        expect(fakes.service.log, isEmpty);
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    testWidgets('推定の確認の段で閉じると確認を出し、破棄すると推定用の写真を消す', (tester) async {
      final fakes = await _openSheet(tester);
      await _addPhoto(tester);
      await _estimate(tester);

      await _discard(tester);

      expect(_sheet, findsNothing);
      expect(fakes.service.log, isEmpty);
      expect(fakes.storage.deleted, ['user-1/ai/photo-1.jpg']);
    });
  });

  group('保存中', () {
    testWidgets('「記録しています…」・入力欄は無効の見た目。閉じるボタン・背景・戻るで閉じず、2 回目は書かない',
        (tester) async {
      final service = FakeRecordWriteService()..hold = Completer<void>();
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, '鮭');

      await tester.tap(_button('記録する'));
      await tester.pump();

      expect(find.text('記録しています…'), findsOneWidget);
      expect(tester.widget<TextField>(_contentField).enabled, isFalse);
      await tester.tap(find.byType(FcCloseButton), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      expect(find.text('入力を破棄しますか？'), findsNothing);

      await tester.tap(find.text('記録しています…'));
      await tester.pump();
      expect(service.createMealCalls, hasLength(1));

      service.hold!.complete();
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });
  });

  group('編集', () {
    testWidgets(
        '題名「食事の記録を編集」・元の区分・内容・写真・推定の値（読むだけ）。スイッチ・「AI で推定」なし・「保存」・「この記録を削除」',
        (tester) async {
      final handle = tester.ensureSemantics();
      final record = _manualMeal();
      await _openSheet(tester, editing: record);

      expect(find.text('食事の記録を編集'), findsOneWidget);
      expect(_selectedMealType(tester), 'dinner');
      expect(_textOf(tester, _contentField), '鮭の塩焼き');
      expect(find.bySemanticsLabel('写真 1'), findsOneWidget);
      expect(find.bySemanticsLabel('写真 2'), findsOneWidget);
      expect(find.bySemanticsLabel('写真 1 を削除'), findsOneWidget);
      expect(find.bySemanticsLabel('写真を追加'), findsOneWidget);
      // 推定の値はカードと同じ書き方で、読むだけ（入力欄は内容だけ）
      expect(
        find.text('推定 520 kcal · たんぱく質 29 g · 脂質 12 g · 炭水化物 70 g'),
        findsOneWidget,
      );
      expect(find.text('・鮭の塩焼き（200 kcal）'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('AI で推定'), findsNothing);
      expect(find.byType(TrainerShareToggle), findsNothing);
      expect(find.text(_dateLabel(record.recordedAt)), findsOneWidget);
      expect(_dateField(tester).original, record.recordedAt);
      expect(_button('保存'), findsOneWidget);
      expect(find.text('この記録を削除'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('推定していない記録は、推定の値を出さない', (tester) async {
      await _openSheet(tester, editing: _manualMeal(estimated: false));
      expect(find.textContaining('推定'), findsNothing);
      expect(find.textContaining('kcal'), findsNothing);
    });

    testWidgets('区分・内容を直して保存（日時を選ばなければ null）。閉じて「保存しました」', (tester) async {
      final record = _manualMeal();
      final fakes = await _openSheet(tester, editing: record);

      await tester.tap(find.text('昼食'));
      await tester.pump();
      await tester.enterText(_contentField, '鮭の塩焼き定食');
      await _tapPrimary(tester, '保存');

      final call = fakes.service.updateMealCalls.single;
      expect(call.original, same(record));
      expect(call.draft, MealDraft(mealType: 'lunch', content: '鮭の塩焼き定食'));
      expect(call.imagePaths, ['user-1/old-1.jpg', 'user-1/old-2.jpg']);
      expect(call.recordedAt, isNull);
      expect(fakes.storage.uploadAttempts, isEmpty);
      expect(_sheet, findsNothing);
      expect(find.text('保存しました'), findsOneWidget);
    });

    testWidgets('写真を外して足して保存: 残した写真と足した写真（上げたパス）を画面の順に渡す。外した写真はシートでは消さない',
        (tester) async {
      final record = _manualMeal();
      final fakes = await _openSheet(tester, editing: record);

      await _removePhoto(tester, 1);
      await _addPhoto(tester);
      await _tapPrimary(tester, '保存');

      final call = fakes.service.updateMealCalls.single;
      expect(call.draft, MealDraft(mealType: 'dinner', content: '鮭の塩焼き'));
      expect(call.imagePaths, ['user-1/old-2.jpg', 'user-1/photo-1.jpg']);
      expect(fakes.storage.uploadAttempts, hasLength(1));
      // 外した元の写真は、保存できたあとに service が消す
      expect(fakes.storage.deleted, isEmpty);
      expect(find.text('保存しました'), findsOneWidget);
    });

    testWidgets('日時を選び直すと、その日時を渡す', (tester) async {
      final handle = tester.ensureSemantics();
      final record = _manualMeal();
      final fakes = await _openSheet(tester, editing: record);

      await _pickYesterday(tester);
      final picked = _dateField(tester).value;
      expect(picked, isNotNull);
      await _tapPrimary(tester, '保存');

      expect(fakes.service.updateMealCalls.single.recordedAt, picked);
      handle.dispose();
    });

    testWidgets('元の値から変えていなければ、閉じるときに確認を出さない', (tester) async {
      final fakes = await _openSheet(tester, editing: _manualMeal());

      await _close(tester);

      expect(_sheet, findsNothing);
      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(fakes.service.log, isEmpty);
    });

    for (final (name, change)
        in <(String, Future<void> Function(WidgetTester))>[
      (
        '区分を変えた',
        (t) async {
          await t.tap(find.text('朝食'));
          await t.pump();
        },
      ),
      ('内容を変えた', (t) => t.enterText(_contentField, '鮭')),
      ('写真を外した', (t) => _removePhoto(t, 2)),
      ('写真を足した', _addPhoto),
    ]) {
      testWidgets('元の値から$nameら、閉じるときに確認を出す', (tester) async {
        await _openSheet(tester, editing: _manualMeal());

        await change(tester);
        await tester.pump();
        await _close(tester);

        expect(find.text('入力を破棄しますか？'), findsOneWidget);
      });
    }

    testWidgets('内容も写真も無くしたら、保存のときに知らせて保存しない', (tester) async {
      final fakes = await _openSheet(tester, editing: _manualMeal());

      await tester.enterText(_contentField, '');
      await _removePhoto(tester, 2);
      await _removePhoto(tester, 1);
      await _tapPrimary(tester, '保存');

      expect(find.text(_emptyErrorText), findsOneWidget);
      expect(fakes.service.log, isEmpty);
    });

    testWidgets('保存の失敗: 「保存できませんでした。…」。入力は残る', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      await _openSheet(tester, editing: _manualMeal(), service: service);

      await tester.enterText(_contentField, '鮭の塩焼き定食');
      await _tapPrimary(tester, '保存');

      expect(find.text(_longUpdateFailure), findsOneWidget);
      expect(_textOf(tester, _contentField), '鮭の塩焼き定食');
      expect(_sheet, findsOneWidget);
    });
  });

  group('削除', () {
    testWidgets('「削除する」で、記録の写真ごと消す（deleteRecord に元の写真）。閉じて「削除しました」',
        (tester) async {
      final record = _manualMeal();
      final fakes = await _openSheet(tester, editing: record);

      await _delete(tester);

      final call = fakes.service.deleteCalls.single;
      expect(call.kind, RecordKind.meal);
      expect(call.id, record.id);
      expect(call.imagePaths, ['user-1/old-1.jpg', 'user-1/old-2.jpg']);
      // シートでは消さない（service が、消せたあとに消す）
      expect(fakes.storage.deleted, isEmpty);
      expect(_sheet, findsNothing);
      expect(find.text('削除しました'), findsOneWidget);
    });

    testWidgets('写真の無い記録は、消す写真も無い', (tester) async {
      final fakes =
          await _openSheet(tester, editing: _manualMeal(images: null));

      await _delete(tester);

      expect(fakes.service.deleteCalls.single.imagePaths, isEmpty);
    });

    testWidgets('写真を足して保存に失敗したあとの削除は、その写真も消すように渡す', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      final record = _manualMeal();
      final fakes = await _openSheet(tester, editing: record, service: service);

      await _addPhoto(tester);
      await _tapPrimary(tester, '保存');
      expect(find.text(_longUpdateFailure), findsOneWidget);
      await _delete(tester);

      expect(
        fakes.service.deleteCalls.single.imagePaths,
        ['user-1/old-1.jpg', 'user-1/old-2.jpg', 'user-1/photo-1.jpg'],
      );
      expect(fakes.storage.deleted, isEmpty);
      expect(find.text('削除しました'), findsOneWidget);
    });

    testWidgets('「キャンセル」なら消さない', (tester) async {
      final fakes = await _openSheet(tester, editing: _manualMeal());

      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();

      expect(fakes.service.deleteCalls, isEmpty);
      expect(_sheet, findsOneWidget);
    });
  });

  group('文字 2.0・幅 320・ダーク', () {
    testWidgets('作成（検証・写真・推定の失敗・写真の失敗）: 文字 2.0・幅 320 であふれない', (tester) async {
      final estimator = FakeMealEstimator()..nextError = _rateLimited;
      final fakes = await _openSheet(
        tester,
        estimator: estimator,
        textScale: 2.0,
        size: const Size(320, 640),
      );

      await _tapPrimary(tester, '記録する');
      expect(tester.takeException(), isNull);
      expect(find.text(_emptyErrorText), findsOneWidget);

      await _addPhoto(tester);
      await _addPhoto(tester);
      await tester.enterText(_contentField, '鮭の塩焼き、ごはん、味噌汁');
      await _estimate(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(mealEstimationErrorText(_rateLimited)), findsOneWidget);

      fakes.storage.failingFiles.add(_photo(1).path);
      await _tapPrimary(tester, '記録する');
      expect(tester.takeException(), isNull);
      expect(find.text(_photoFailure), findsOneWidget);
      // 主ボタンは画面の中・高さ 48 以上・左右 16
      final button = tester.getRect(_button('記録する'));
      expect(button.left, AppSpacing.pageHorizontalCompact);
      expect(button.height, greaterThanOrEqualTo(48));
      expect(button.bottom, lessThanOrEqualTo(640));
      // スイッチまでスクロールして出せる
      await tester.ensureVisible(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('推定の確認（修正の入力欄を開く）: 文字 2.0・幅 320・ダークであふれない', (tester) async {
      await _openSheet(
        tester,
        brightness: Brightness.dark,
        textScale: 2.0,
        size: const Size(320, 640),
      );
      await tester.enterText(_contentField, '鮭の塩焼き');
      await _addPhoto(tester);
      await _estimate(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('この内容で記録する'), findsOneWidget);

      await _tapVisible(tester, find.text('修正'));
      expect(tester.takeException(), isNull);
      expect(find.byType(TextField), findsNWidgets(4));
    });

    testWidgets('編集（推定の値・削除あり）: 文字 2.0・幅 320・ダークであふれない', (tester) async {
      await _openSheet(
        tester,
        editing: _manualMeal(),
        brightness: Brightness.dark,
        textScale: 2.0,
        size: const Size(320, 640),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('食事の記録を編集'), findsOneWidget);
      expect(find.text('この記録を削除'), findsOneWidget);
      await tester.ensureVisible(find.text('・ごはん（320 kcal）'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.color, AppColorsExtension.dark.surface);
    });
  });
}
