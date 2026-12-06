import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/chat_input.dart';
import 'package:fit_connect_mobile/features/outbox/data/outbox_store.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_snapshot.dart';
import 'package:fit_connect_mobile/features/outbox/presentation/outbox_display.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/exercise_record_sheet.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_date_time_field.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_sheet_frame.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/trainer_share_toggle.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';

import '../fakes.dart';

/// 運動の記録のシート（showExerciseRecordSheet）のテスト。
///
/// 書き込みは FakeRecordWriteService に差し替える（呼ばれた引数を残す・nextError で失敗・hold で保存中・
/// outcome で届いた／送信待ち）。
/// 日時を選ぶテストは、ホイールの日付の列を読み上げの操作で 1 日前へ回す（「今日」→ 昨日）

const _numberErrorText = '1以上の整数で入れてください';
const _longCreateFailure = '記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';
const _longUpdateFailure = '保存できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';
const _longDeleteFailure = '削除できませんでした。通信の状態を確認して、もう一度お試しください。';
const _outOfRangeFailure = '日時を確かめてください。端末の時計がずれていると記録できません。';

/// 送信待ちにしたときのトースト（作成・編集・削除。文言の表のとおり）
const _queuedCreateText = '送信待ちにしました。つながったら送ります';
const _queuedUpdateText = '変更を送信待ちにしました。つながったら送ります';
const _queuedDeleteText = '削除を送信待ちにしました。つながったら送ります';

/// 送信キューを端末に保存できなかったとき（シートの中）
const _storageFailure = '端末に保存できませんでした。もう一度お試しください。';

/// UUID v4 の形
final _uuidV4 = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
);

/// 5.14 のガードの拒否（42501 + 固定のコード）
PostgrestException _rejected(String code) =>
    PostgrestException(message: code, code: '42501', details: 'Forbidden');

/// 今日の [hour]:[minute]（端末の時間帯）
DateTime _todayAt(int hour, int minute, [int second = 0]) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, hour, minute, second);
}

/// 直接記録した運動の記録。日時の既定は今日の 0:00（いつテストを流しても今より前で、
/// 日時を変えられる範囲の中。「日時を選ぶ」の最初の位置が今に丸められない）
ExerciseRecord _manualRecord({
  String id = 'exercise-manual-1',
  String type = 'strength_training',
  String? memo = 'スクワット',
  int? duration = 30,
  double? calories = 200,
  DateTime? recordedAt,
}) {
  final at = recordedAt ?? _todayAt(0, 0);
  return ExerciseRecord(
    id: id,
    clientId: 'client-1',
    exerciseType: type,
    memo: memo,
    duration: duration,
    calories: calories,
    recordedAt: at,
    source: 'manual',
    createdAt: at,
    updatedAt: at,
  );
}

/// シートを開くページを置き、「開く」でシートを開く
Future<FakeRecordWriteService> _openSheet(
  WidgetTester tester, {
  FakeRecordWriteService? service,
  ExerciseRecord? editing,
  String? trainerId = 'trainer-1',
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
  Size size = const Size(390, 844),
}) async {
  final fake = service ?? FakeRecordWriteService();
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        recordWriteServiceProvider.overrideWithValue(fake),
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
                onPressed: () =>
                    showExerciseRecordSheet(context, editing: editing),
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
  return fake;
}

Finder get _sheet => find.byType(ExerciseRecordSheet);

/// シートの入力欄の部品（見出しで探す）
Finder _fcField(String label) =>
    find.byWidgetPredicate((w) => w is FcTextField && w.label == label);

/// シートの入力欄（見出しで探す）
Finder _field(String label) =>
    find.descendant(of: _fcField(label), matching: find.byType(TextField));

Finder get _contentField => _field('内容');
Finder get _minutesField => _field('時間');
Finder get _kcalField => _field('消費カロリー');

/// 欄 [label] のすぐ下の検証の知らせ
Finder _errorOf(String label) =>
    find.descendant(of: _fcField(label), matching: find.text(_numberErrorText));

String _textOf(WidgetTester tester, Finder field) =>
    tester.widget<TextField>(field).controller!.text;

bool _hasFocus(WidgetTester tester, Finder field) =>
    tester.widget<TextField>(field).focusNode!.hasFocus;

/// 種類のセグメント
Finder get _typeControl =>
    find.byWidgetPredicate((w) => w is FcSegmentedControl<String>);

FcSegmentedControl<String> _types(WidgetTester tester) =>
    tester.widget<FcSegmentedControl<String>>(_typeControl);

/// 種類の選択肢の名前（並び順）
List<String> _typeLabels(WidgetTester tester) =>
    [for (final item in _types(tester).items) item.label];

/// 種類の選択肢の値（exercise_type。並び順）
List<String> _typeValues(WidgetTester tester) =>
    [for (final item in _types(tester).items) item.value];

/// 選んでいる種類（exercise_type）
String _selectedType(WidgetTester tester) => _types(tester).selected;

Future<void> _selectType(WidgetTester tester, String label) async {
  await tester
      .tap(find.descendant(of: _typeControl, matching: find.text(label)));
  await tester.pumpAndSettle();
}

Finder _primary(String label) =>
    find.ancestor(of: find.text(label), matching: find.byType(FcButton));

RecordDateTimeField _dateField(WidgetTester tester) =>
    tester.widget<RecordDateTimeField>(find.byType(RecordDateTimeField));

TrainerShareToggle _toggle(WidgetTester tester) =>
    tester.widget<TrainerShareToggle>(find.byType(TrainerShareToggle));

Future<void> _tapPrimary(WidgetTester tester, String label) async {
  await tester.tap(_primary(label));
  await tester.pumpAndSettle();
}

/// 「日時を選ぶ」で、日付の列を今日から 1 日前へ回して「決定」（読み上げを有効にしてから呼ぶ）
Future<void> _pickYesterday(WidgetTester tester) async {
  await tester.tap(find.byType(RecordDateTimeField));
  await tester.pumpAndSettle();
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

/// 書き込みの 1 つの操作（記録する・保存・削除）。結果の知らせのテストで、3 つの操作に同じことを確かめる。
///
/// - editing: 開く記録（作成は null）
/// - call: service の呼び出しの名前（[FakeRecordWriteService.log]）
/// - primary: 主ボタンの文言（失敗の知らせはこのすぐ上）
/// - submit: 入力して押す（削除は確認の「削除する」まで）
/// - kept: 失敗したあとに残っている入力（内容・時間・消費カロリー）
/// - delivered・queued: 届いた・送信待ちにしたときのトースト
/// - rejection・rejected: 拒否（5.14 のガード）と、そのときシートの中に出す文言
typedef _Operation = ({
  String name,
  ExerciseRecord? editing,
  String call,
  String primary,
  Future<void> Function(WidgetTester tester) submit,
  ({String content, String minutes, String kcal}) kept,
  String delivered,
  String queued,
  Object rejection,
  String rejected,
});

List<_Operation> _operations() {
  final record = _manualRecord();
  return [
    (
      name: '記録する',
      editing: null,
      call: 'createExercise',
      primary: '記録する',
      submit: (tester) async {
        await tester.enterText(_contentField, 'ジョギング');
        await tester.enterText(_minutesField, '30');
        await tester.enterText(_kcalField, '200');
        await _tapPrimary(tester, '記録する');
      },
      kept: (content: 'ジョギング', minutes: '30', kcal: '200'),
      delivered: '記録しました',
      queued: _queuedCreateText,
      rejection: _rejected('RECORDS_COLUMN_LOCKED'),
      rejected: '記録できませんでした。',
    ),
    (
      name: '保存（編集）',
      editing: record,
      call: 'updateExercise',
      primary: '保存',
      submit: (tester) async {
        await tester.enterText(_minutesField, '45');
        await _tapPrimary(tester, '保存');
      },
      kept: (content: 'スクワット', minutes: '45', kcal: '200'),
      delivered: '保存しました',
      queued: _queuedUpdateText,
      rejection: _rejected('RECORDS_UPDATE_FORBIDDEN'),
      rejected: '保存できませんでした。',
    ),
    (
      name: '削除',
      editing: record,
      call: 'deleteRecord',
      primary: '保存',
      submit: (tester) async {
        await tester.tap(find.text('この記録を削除'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('削除する'));
        await tester.pumpAndSettle();
      },
      kept: (content: 'スクワット', minutes: '30', kcal: '200'),
      delivered: '削除しました',
      queued: _queuedDeleteText,
      rejection: _rejected('RECORDS_DELETE_FORBIDDEN'),
      rejected: '削除できませんでした。',
    ),
  ];
}

/// ページのトースト（SnackBar）の [text]
Finder _toast(String text) =>
    find.descendant(of: find.byType(SnackBar), matching: find.text(text));

/// [op] の失敗: シートは閉じず、[text] が主ボタンのすぐ上に出て、入力は残り、トーストは出ない。
/// 主ボタンはもう一度押せる（書き込み中の文言ではない）
void _expectFailureInSheet(WidgetTester tester, _Operation op, String text) {
  expect(_sheet, findsOneWidget);
  expect(find.text(text), findsOneWidget);
  final notice = tester.getRect(find.byType(FcInlineNotice));
  final button = tester.getRect(_primary(op.primary));
  expect(button.top - notice.bottom, AppSpacing.md);
  expect(_textOf(tester, _contentField), op.kept.content);
  expect(_textOf(tester, _minutesField), op.kept.minutes);
  expect(_textOf(tester, _kcalField), op.kept.kcal);
  expect(find.byType(SnackBar), findsNothing);
  expect(find.text('記録しています…'), findsNothing);
  expect(find.text('保存しています…'), findsNothing);
  expect(find.text('処理しています…'), findsNothing);
}

/// 送信キューの項目（運動。アカウント user-1・顧客 client-1）。押した時刻・キューに入れた時刻は今日の 0:00
OutboxItem _outboxItem({
  required String id,
  required OutboxOperation operation,
  required String recordId,
  Map<String, Object?> values = const {},
}) =>
    OutboxItem(
      id: id,
      uid: 'user-1',
      clientId: 'client-1',
      kind: RecordKind.exercise,
      operation: operation,
      recordId: recordId,
      values: values,
      pressedAt: _todayAt(0, 0),
      queuedAt: _todayAt(0, 0),
    );

/// 運動のタブが [items] を重ねたもの（[records] は届いている記録）
OutboxOverlay<ExerciseRecord> _overlay(
  List<OutboxItem> items, {
  List<ExerciseRecord> records = const [],
}) =>
    exerciseOutboxOverlay(
      OutboxSnapshot(uid: 'user-1', items: items, loaded: true),
      records: records,
    );

void main() {
  test('検証の知らせの文言は「1以上の整数で入れてください」', () {
    expect(ExerciseRecordSheet.numberErrorText, _numberErrorText);
  });

  group('作成の見た目', () {
    testWidgets(
        '題名「運動を記録」・種類（筋トレ・有酸素。既定は筋トレ）・内容・時間（分）・消費カロリー（kcal）・'
        '日時「今」・スイッチ・主ボタン「記録する」。削除は無い', (tester) async {
      final handle = tester.ensureSemantics();
      await _openSheet(tester);

      expect(_sheet, findsOneWidget);
      expect(
        tester.getSemantics(find.text('運動を記録')),
        isSemantics(label: '運動を記録', isHeader: true),
      );
      // 種類は筋トレ・有酸素の 2 つ（この並び）。既定は筋トレ。読み上げは「種類」のまとまり
      expect(_typeLabels(tester), ['筋トレ', '有酸素']);
      expect(_typeValues(tester), ['strength_training', 'cardio']);
      expect(_selectedType(tester), 'strength_training');
      expect(find.bySemanticsLabel('種類'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsLabel('筋トレ')),
        isSemantics(isSelected: true, isButton: true),
      );
      // 内容・時間・消費カロリーはどれも空
      expect(find.text('内容'), findsOneWidget);
      expect(_textOf(tester, _contentField), isEmpty);
      expect(_textOf(tester, _minutesField), isEmpty);
      expect(_textOf(tester, _kcalField), isEmpty);
      expect(find.text('分'), findsOneWidget);
      expect(find.text('kcal'), findsOneWidget);
      expect(find.text(_numberErrorText), findsNothing);
      expect(find.text('日時'), findsOneWidget);
      expect(find.text('今'), findsOneWidget);
      expect(_dateField(tester).value, isNull);
      expect(_dateField(tester).enabled, isTrue);
      expect(find.text('トレーナーにも送る'), findsOneWidget);
      expect(find.text('トレーナーの記録の画面には出ます。通知はしません'), findsOneWidget);
      // 初期値は毎回オフ
      expect(_toggle(tester).value, isFalse);
      expect(_primary('記録する'), findsOneWidget);
      expect(find.byType(RecordDeleteButton), findsNothing);
      handle.dispose();
    });

    testWidgets(
        '時間・消費カロリーは小数点の無い数字のキーボード（数字だけが入る）。'
        '欄の読み上げは「時間（分）」「消費カロリー（kcal）」', (tester) async {
      final handle = tester.ensureSemantics();
      await _openSheet(tester);

      for (final field in [_minutesField, _kcalField]) {
        expect(
          tester.widget<TextField>(field).keyboardType,
          const TextInputType.numberWithOptions(decimal: false),
        );
      }
      expect(find.bySemanticsLabel('時間（分）'), findsOneWidget);
      expect(find.bySemanticsLabel('消費カロリー（kcal）'), findsOneWidget);

      // 小数点・符号は入らない（貼り付けても数字だけが残る）
      await tester.enterText(_minutesField, '1.5');
      await tester.enterText(_kcalField, '-200');
      await tester.pump();
      expect(_textOf(tester, _minutesField), '15');
      expect(_textOf(tester, _kcalField), '200');
      handle.dispose();
    });

    testWidgets('時間と消費カロリーは横に並ぶ（通常の文字）', (tester) async {
      await _openSheet(tester);

      final minutes = tester.getRect(_minutesField);
      final kcal = tester.getRect(_kcalField);
      expect(minutes.top, kcal.top);
      expect(minutes.right, lessThan(kcal.left));
      // 内容の下、日時の上
      expect(minutes.top, greaterThan(tester.getRect(_contentField).bottom));
      expect(
        minutes.bottom,
        lessThan(tester.getRect(find.byType(RecordDateTimeField)).top),
      );
    });

    testWidgets('担当トレーナーが分からないときは「トレーナーにも送る」を出さない', (tester) async {
      await _openSheet(tester, trainerId: null);

      expect(find.byType(TrainerShareToggle), findsNothing);
      expect(find.text('トレーナーにも送る'), findsNothing);
      expect(_primary('記録する'), findsOneWidget);
    });
  });

  group('検証（時間・消費カロリー）', () {
    testWidgets('種類だけでも記録できる（内容・時間・消費カロリーは空でよい）', (tester) async {
      final service = await _openSheet(tester);

      await _tapPrimary(tester, '記録する');

      expect(find.text(_numberErrorText), findsNothing);
      expect(
        service.createExerciseCalls.single.draft,
        ExerciseDraft(exerciseType: 'strength_training'),
      );
      expect(_sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });

    for (final (label, input) in <(String, String)>[
      ('時間', '0'),
      ('時間', '2147483648'),
      ('消費カロリー', '0'),
      ('消費カロリー', '00'),
      ('消費カロリー', '2147483648'),
    ]) {
      testWidgets('$labelが「$input」で「記録する」: その欄のすぐ下に知らせ、書き込まない', (tester) async {
        final service = await _openSheet(tester);

        await tester.enterText(_field(label), input);
        await _tapPrimary(tester, '記録する');

        expect(_errorOf(label), findsOneWidget);
        expect(find.text(_numberErrorText), findsOneWidget);
        expect(service.log, isEmpty);
        expect(_sheet, findsOneWidget);
        // 知らせはその欄のすぐ下（日時の行より上。時間・消費カロリーは横に並ぶので、その欄の幅の中）
        final error = tester.getRect(_errorOf(label));
        expect(error.top, greaterThan(tester.getRect(_field(label)).bottom));
        expect(
          error.bottom,
          lessThan(tester.getRect(find.byType(RecordDateTimeField)).top),
        );
        if (label == '時間') {
          expect(
              error.right, lessThanOrEqualTo(tester.getRect(_kcalField).left));
        } else {
          expect(
            error.left,
            greaterThanOrEqualTo(tester.getRect(_kcalField).left),
          );
        }
      });
    }

    testWidgets('読めない欄にフォーカスが移る（両方読めないときは上の時間の欄）', (tester) async {
      final service = await _openSheet(tester);

      // 消費カロリーだけ読めない → 消費カロリーの欄へ
      await tester.enterText(_kcalField, '0');
      await tester.enterText(_contentField, 'スクワット');
      await _tapPrimary(tester, '記録する');
      expect(_errorOf('消費カロリー'), findsOneWidget);
      expect(_errorOf('時間'), findsNothing);
      expect(_hasFocus(tester, _kcalField), isTrue);

      // 時間も読めない → 両方に知らせ、時間の欄へ
      await tester.enterText(_minutesField, '0');
      await tester.enterText(_contentField, 'スクワット 3セット');
      await _tapPrimary(tester, '記録する');
      expect(_errorOf('時間'), findsOneWidget);
      expect(_errorOf('消費カロリー'), findsOneWidget);
      expect(_hasFocus(tester, _minutesField), isTrue);
      expect(service.log, isEmpty);
    });

    for (final label in ['時間', '消費カロリー']) {
      testWidgets('$labelに読めない値のまま欄を離れると知らせ、直して読める値になればすぐ消える', (tester) async {
        await _openSheet(tester);

        await tester.enterText(_field(label), '0');
        await tester.pump();
        // 入れている間は出さない
        expect(find.text(_numberErrorText), findsNothing);

        // 内容の欄へ移る（この欄を離れる）
        await tester.tap(_contentField);
        await tester.pumpAndSettle();
        expect(_errorOf(label), findsOneWidget);

        await tester.enterText(_field(label), '30');
        await tester.pump();
        expect(find.text(_numberErrorText), findsNothing);
      });

      testWidgets('$labelを空に戻しても知らせは消える（空は「無し」で読める）', (tester) async {
        await _openSheet(tester);

        await tester.enterText(_field(label), '0');
        await tester.tap(_contentField);
        await tester.pumpAndSettle();
        expect(_errorOf(label), findsOneWidget);

        await tester.enterText(_field(label), '');
        await tester.pump();
        expect(find.text(_numberErrorText), findsNothing);
      });
    }

    testWidgets('何も入れずに欄を離れただけなら、知らせない', (tester) async {
      await _openSheet(tester);

      await tester.tap(_minutesField);
      await tester.pump();
      await tester.tap(_kcalField);
      await tester.pump();
      await tester.tap(_contentField);
      await tester.pumpAndSettle();

      expect(find.text(_numberErrorText), findsNothing);
    });

    testWidgets('1 と 2147483647 は記録できる（境目）。先頭の 0 は読む（030 → 30）',
        (tester) async {
      final service = await _openSheet(tester);
      await tester.enterText(_minutesField, '1');
      await tester.enterText(_kcalField, '2147483647');
      await _tapPrimary(tester, '記録する');
      expect(
        service.createExerciseCalls.single.draft,
        ExerciseDraft(
          exerciseType: 'strength_training',
          minutes: 1,
          kcal: 2147483647,
        ),
      );

      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      await tester.enterText(_minutesField, '030');
      await _tapPrimary(tester, '記録する');
      expect(service.createExerciseCalls.last.draft.minutes, 30);
    });
  });

  group('作成（記録する）', () {
    testWidgets(
        '入れた値で記録する（日時が「今」なら recordedAt は null）。id は UUID v4。閉じて「記録しました」',
        (tester) async {
      final service = await _openSheet(tester);

      await _selectType(tester, '有酸素');
      expect(_selectedType(tester), 'cardio');
      await tester.enterText(_contentField, '  ジョギング ');
      await tester.enterText(_minutesField, '30');
      await tester.enterText(_kcalField, '200');
      await _tapPrimary(tester, '記録する');

      final call = service.createExerciseCalls.single;
      expect(
        call.draft,
        ExerciseDraft(
          exerciseType: 'cardio',
          content: 'ジョギング',
          minutes: 30,
          kcal: 200,
        ),
      );
      expect(call.recordedAt, isNull);
      expect(call.id, matches(_uuidV4));
      expect(service.log, ['createExercise']);
      expect(_sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });

    testWidgets('内容・時間・消費カロリーは入れたものだけ（空は null）', (tester) async {
      final service = await _openSheet(tester);

      await tester.enterText(_contentField, '   ');
      await tester.enterText(_kcalField, '120');
      await _tapPrimary(tester, '記録する');

      expect(
        service.createExerciseCalls.single.draft,
        ExerciseDraft(exerciseType: 'strength_training', kcal: 120),
      );
    });

    testWidgets('日時を選ぶと、その日時で記録する（スイッチは押せない・オフ）', (tester) async {
      final handle = tester.ensureSemantics();
      final service = await _openSheet(tester);

      await tester.enterText(_contentField, 'スクワット');
      await _pickYesterday(tester);

      final picked = _dateField(tester).value;
      expect(picked, isNotNull);
      final now = DateTime.now();
      expect(
        DateUtils.isSameDay(
          picked,
          DateTime(now.year, now.month, now.day - 1),
        ),
        isTrue,
      );
      expect(find.text(_dateLabel(picked!)), findsOneWidget);
      expect(_toggle(tester).enabled, isFalse);
      expect(_toggle(tester).value, isFalse);
      expect(find.text('過去の日時の記録は送れません'), findsOneWidget);

      await _tapPrimary(tester, '記録する');

      expect(service.createExerciseCalls.single.recordedAt, picked);
      handle.dispose();
    });

    testWidgets('「今にする」で日時が「今」に戻り、スイッチをまた押せる', (tester) async {
      final handle = tester.ensureSemantics();
      final service = await _openSheet(tester);
      await tester.enterText(_contentField, 'スクワット');
      await _pickYesterday(tester);

      await tester.tap(find.byType(RecordDateTimeField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('今にする'));
      await tester.pumpAndSettle();

      expect(_dateField(tester).value, isNull);
      expect(find.text('今'), findsOneWidget);
      expect(_toggle(tester).enabled, isTrue);

      await _tapPrimary(tester, '記録する');
      expect(service.createExerciseCalls.single.recordedAt, isNull);
      handle.dispose();
    });
  });

  group('トレーナーにも送る', () {
    testWidgets('オンにすると日時は「今」で押せず、主ボタンは「送る」。タグの文字列で送り、記録はしない', (tester) async {
      final service = await _openSheet(tester);

      await tester.enterText(_contentField, 'スクワット');
      await tester.enterText(_minutesField, '30');
      await tester.enterText(_kcalField, '200');
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();

      expect(_toggle(tester).value, isTrue);
      expect(find.text('メッセージとして送ります。トレーナーに通知が届きます'), findsOneWidget);
      expect(_dateField(tester).enabled, isFalse);
      expect(find.text('送った時刻になります'), findsOneWidget);
      expect(_primary('送る'), findsOneWidget);
      expect(_primary('記録する'), findsNothing);

      await _tapPrimary(tester, '送る');

      final sent = service.sendCalls.single;
      expect(sent.kind, RecordKind.exercise);
      expect(sent.text, '#運動:筋トレ スクワット 30分 200kcal');
      expect(sent.tags, ['#運動:筋トレ']);
      expect(sent.imagePaths, isNull);
      expect(sent.metadata, isNull);
      expect(sent.messageId, matches(_uuidV4));
      expect(service.createExerciseCalls, isEmpty);
      expect(_sheet, findsNothing);
      expect(find.text('送りました'), findsOneWidget);
    });

    testWidgets('有酸素で種類だけなら「#運動:有酸素」（タグも有酸素）', (tester) async {
      final service = await _openSheet(tester);

      await _selectType(tester, '有酸素');
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      await _tapPrimary(tester, '送る');

      final sent = service.sendCalls.single;
      expect(sent.text, '#運動:有酸素');
      expect(sent.tags, ['#運動:有酸素']);
    });

    testWidgets('送るときも時間・消費カロリーを検証する（読めなければ送らない）', (tester) async {
      final service = await _openSheet(tester);

      await tester.enterText(_minutesField, '0');
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      await _tapPrimary(tester, '送る');

      expect(_errorOf('時間'), findsOneWidget);
      expect(service.log, isEmpty);
      expect(_sheet, findsOneWidget);
    });

    testWidgets('送っている間は「送っています…」', (tester) async {
      final service = FakeRecordWriteService()..hold = Completer<void>();
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, 'スクワット');
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();

      await tester.tap(_primary('送る'));
      await tester.pump();
      expect(find.text('送っています…'), findsOneWidget);

      service.hold!.complete();
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
    });

    testWidgets('オフに戻すと「記録する」に戻る', (tester) async {
      await _openSheet(tester);

      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();

      expect(_primary('記録する'), findsOneWidget);
      expect(_dateField(tester).enabled, isTrue);
    });
  });

  group('失敗（入力は残し、主ボタンのすぐ上に知らせる）', () {
    for (final (name, error, text) in <(String, Object, String)>[
      (
        '日時の範囲の外の拒否',
        _rejected('RECORDS_RECORDED_AT_OUT_OF_RANGE'),
        _outOfRangeFailure,
      ),
      ('ほかの拒否', _rejected('RECORDS_COLUMN_LOCKED'), '記録できませんでした。'),
      (
        '通信の失敗',
        const SocketException('Failed host lookup'),
        _longCreateFailure
      ),
      (
        '時間切れ',
        TimeoutException('記録の書き込み', const Duration(seconds: 20)),
        _longCreateFailure,
      ),
    ]) {
      testWidgets('記録する・$name: 「$text」', (tester) async {
        final service = FakeRecordWriteService()..nextError = error;
        await _openSheet(tester, service: service);

        await _selectType(tester, '有酸素');
        await tester.enterText(_contentField, 'ジョギング');
        await tester.enterText(_minutesField, '30');
        await tester.enterText(_kcalField, '200');
        await _tapPrimary(tester, '記録する');

        expect(_sheet, findsOneWidget);
        expect(find.text(text), findsOneWidget);
        final notice = tester.getRect(find.byType(FcInlineNotice));
        final button = tester.getRect(_primary('記録する'));
        expect(button.top - notice.bottom, AppSpacing.md);
        // 入力は残る・閉じない・トーストは出ない
        expect(_selectedType(tester), 'cardio');
        expect(_textOf(tester, _contentField), 'ジョギング');
        expect(_textOf(tester, _minutesField), '30');
        expect(_textOf(tester, _kcalField), '200');
        expect(find.text('記録しました'), findsNothing);
        // 主ボタンは押せる（送り直せる）
        expect(find.text('記録しています…'), findsNothing);
      });
    }

    testWidgets('送る: 理由によらず ChatInput.sendFailedMessage。入力とスイッチは残る',
        (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('Failed host lookup');
      await _openSheet(tester, service: service);

      await tester.enterText(_contentField, 'スクワット');
      await tester.enterText(_minutesField, '30');
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      await _tapPrimary(tester, '送る');

      expect(find.text(ChatInput.sendFailedMessage), findsOneWidget);
      expect(_textOf(tester, _contentField), 'スクワット');
      expect(_textOf(tester, _minutesField), '30');
      expect(_toggle(tester).value, isTrue);
      expect(_primary('送る'), findsOneWidget);
    });

    testWidgets('入力を変えたら知らせを消す（種類・内容・時間・消費カロリー・スイッチ）', (tester) async {
      final service = FakeRecordWriteService();
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, 'スクワット');

      Future<void> fail() async {
        service.nextError = const SocketException('x');
        await _tapPrimary(tester, '記録する');
        expect(find.text(_longCreateFailure), findsOneWidget);
        expect(find.byType(FcInlineNotice), findsOneWidget);
      }

      await fail();
      await _selectType(tester, '有酸素');
      expect(find.byType(FcInlineNotice), findsNothing);

      await fail();
      await tester.enterText(_contentField, 'ジョギング');
      await tester.pump();
      expect(find.byType(FcInlineNotice), findsNothing);

      await fail();
      await tester.enterText(_minutesField, '30');
      await tester.pump();
      expect(find.byType(FcInlineNotice), findsNothing);

      await fail();
      await tester.enterText(_kcalField, '200');
      await tester.pump();
      expect(find.byType(FcInlineNotice), findsNothing);

      await fail();
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      expect(find.byType(FcInlineNotice), findsNothing);
    });
  });

  group('送り直しで二重にしない（id の使い回し）', () {
    testWidgets('同じ入力の送り直しは同じ記録の id、入力（種類・内容・時間・消費カロリー）を変えたら別の id',
        (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      await _openSheet(tester, service: service);

      await tester.enterText(_contentField, 'スクワット');
      await _tapPrimary(tester, '記録する');
      service.nextError = TimeoutException('x', const Duration(seconds: 20));
      await _tapPrimary(tester, '記録する');

      final calls = service.createExerciseCalls;
      expect(calls, hasLength(2));
      expect(calls[1].id, calls[0].id);

      // 時間を足す → 別の id
      service.nextError = const SocketException('x');
      await tester.enterText(_minutesField, '30');
      await _tapPrimary(tester, '記録する');
      expect(calls[2].id, isNot(calls[1].id));

      // 種類を変える → また別の id
      service.nextError = const SocketException('x');
      await _selectType(tester, '有酸素');
      await _tapPrimary(tester, '記録する');
      expect(calls[3].id, isNot(calls[2].id));

      // 内容を変える → また別の id
      service.nextError = const SocketException('x');
      await tester.enterText(_contentField, 'ジョギング');
      await _tapPrimary(tester, '記録する');
      expect(calls[4].id, isNot(calls[3].id));

      // 消費カロリーを足す → また別の id。通れば閉じる
      await tester.enterText(_kcalField, '200');
      await _tapPrimary(tester, '記録する');
      expect(calls, hasLength(6));
      expect(calls[5].id, isNot(calls[4].id));
      expect({for (final call in calls) call.id}, hasLength(5));
      expect(
        calls[5].draft,
        ExerciseDraft(
          exerciseType: 'cardio',
          content: 'ジョギング',
          minutes: 30,
          kcal: 200,
        ),
      );
      expect(_sheet, findsNothing);
    });

    testWidgets('日時を選び直したら別の id', (tester) async {
      final handle = tester.ensureSemantics();
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      await _openSheet(tester, service: service);

      await tester.enterText(_contentField, 'スクワット');
      await _tapPrimary(tester, '記録する');
      await _pickYesterday(tester);
      await _tapPrimary(tester, '記録する');

      final calls = service.createExerciseCalls;
      expect(calls, hasLength(2));
      expect(calls[0].recordedAt, isNull);
      expect(calls[1].recordedAt, isNotNull);
      expect(calls[1].id, isNot(calls[0].id));
      handle.dispose();
    });

    testWidgets('送る: 同じ入力の送り直しは同じメッセージの id、内容を変えたら別の id', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      await _openSheet(tester, service: service);

      await tester.enterText(_contentField, 'スクワット');
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      await _tapPrimary(tester, '送る');
      service.nextError = const SocketException('x');
      await _tapPrimary(tester, '送る');

      final calls = service.sendCalls;
      expect(calls, hasLength(2));
      expect(calls[1].messageId, calls[0].messageId);

      await tester.enterText(_contentField, 'スクワット 3セット');
      await _tapPrimary(tester, '送る');
      expect(calls, hasLength(3));
      expect(calls[2].messageId, isNot(calls[0].messageId));
      expect(calls[2].text, '#運動:筋トレ スクワット 3セット');
    });

    testWidgets('記録の id とメッセージの id は別。切り替えて戻しても、記録の id は前の記録の試行と同じ',
        (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, 'スクワット');

      // 記録する（失敗）
      await _tapPrimary(tester, '記録する');
      // 送る（失敗）
      service.nextError = const SocketException('x');
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      await _tapPrimary(tester, '送る');
      // オフに戻して記録する（通る）
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      await _tapPrimary(tester, '記録する');

      final records = service.createExerciseCalls;
      final messages = service.sendCalls;
      expect(
        service.log,
        ['createExercise', 'sendToTrainer', 'createExercise'],
      );
      expect(messages.single.messageId, isNot(records[0].id));
      expect(records[1].id, records[0].id);
      expect(_sheet, findsNothing);
    });
  });

  group('保存中', () {
    testWidgets(
        '「記録しています…」・入力欄は無効の見た目・種類も変えられない。'
        '閉じるボタン・背景・戻るで閉じず、2 回目は書かない', (tester) async {
      final service = FakeRecordWriteService()..hold = Completer<void>();
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, 'スクワット');
      await tester.enterText(_minutesField, '30');
      await tester.enterText(_kcalField, '200');

      await tester.tap(_primary('記録する'));
      await tester.pump();

      expect(find.text('記録しています…'), findsOneWidget);
      expect(tester.widget<TextField>(_contentField).enabled, isFalse);
      expect(tester.widget<TextField>(_minutesField).enabled, isFalse);
      expect(tester.widget<TextField>(_kcalField).enabled, isFalse);
      await tester.tap(
        find.descendant(of: _typeControl, matching: find.text('有酸素')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(_selectedType(tester), 'strength_training');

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
      expect(service.createExerciseCalls, hasLength(1));

      service.hold!.complete();
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(find.text('記録しました'), findsOneWidget);
    });

    testWidgets('失敗して終われば、入力欄は元に戻り、もう一度押せる', (tester) async {
      final service = FakeRecordWriteService()
        ..hold = Completer<void>()
        ..nextError = const SocketException('x');
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, 'スクワット');

      await tester.tap(_primary('記録する'));
      await tester.pump();
      service.hold!.complete();
      service.hold = null;
      await tester.pumpAndSettle();

      expect(find.text(_longCreateFailure), findsOneWidget);
      expect(tester.widget<TextField>(_contentField).enabled, isTrue);
      expect(tester.widget<TextField>(_minutesField).enabled, isTrue);
      await _tapPrimary(tester, '記録する');
      expect(service.createExerciseCalls, hasLength(2));
      expect(_sheet, findsNothing);
    });
  });

  group('閉じるときの確認（入力あり）', () {
    testWidgets('入力なしなら、すぐ閉じる（トーストも書き込みもない）', (tester) async {
      final service = await _openSheet(tester);

      await tester.tap(find.byType(FcCloseButton));
      await tester.pumpAndSettle();

      expect(_sheet, findsNothing);
      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(service.log, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    for (final (name, change)
        in <(String, Future<void> Function(WidgetTester))>[
      ('種類', (t) => _selectType(t, '有酸素')),
      (
        'スイッチ',
        (t) async {
          await t.tap(find.text('トレーナーにも送る'));
          await t.pumpAndSettle();
        }
      ),
    ]) {
      testWidgets('$nameだけを変えたときは、すぐ閉じる', (tester) async {
        await _openSheet(tester);

        await change(tester);
        await tester.tap(find.byType(FcCloseButton));
        await tester.pumpAndSettle();

        expect(_sheet, findsNothing);
        expect(find.text('入力を破棄しますか？'), findsNothing);
      });
    }

    for (final (name, input) in <(String, Future<void> Function(WidgetTester))>[
      ('内容', (t) => t.enterText(_contentField, 'スクワット')),
      ('時間', (t) => t.enterText(_minutesField, '3')),
      ('消費カロリー', (t) => t.enterText(_kcalField, '0')),
    ]) {
      testWidgets('$nameを入れて閉じると「入力を破棄しますか？」。破棄すると閉じ、何も書かない', (tester) async {
        final service = await _openSheet(tester);

        await input(tester);
        await tester.pump();
        await tester.tap(find.byType(FcCloseButton));
        await tester.pumpAndSettle();
        expect(find.text('入力を破棄しますか？'), findsOneWidget);

        await tester.tap(find.text('破棄する'));
        await tester.pumpAndSettle();
        expect(_sheet, findsNothing);
        expect(service.log, isEmpty);
        expect(find.byType(SnackBar), findsNothing);
      });
    }

    testWidgets('日時だけを選んでも確認を出す', (tester) async {
      final handle = tester.ensureSemantics();
      await _openSheet(tester);

      await _pickYesterday(tester);
      await tester.tap(find.byType(FcCloseButton));
      await tester.pumpAndSettle();

      expect(find.text('入力を破棄しますか？'), findsOneWidget);
      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      handle.dispose();
    });
  });

  group('編集', () {
    testWidgets(
        '題名「運動の記録を編集」・元の値（種類・内容・時間・消費カロリー・日時）・スイッチなし・'
        '主ボタン「保存」・「この記録を削除」', (tester) async {
      final record = _manualRecord();
      await _openSheet(tester, editing: record);

      expect(find.text('運動の記録を編集'), findsOneWidget);
      expect(_typeLabels(tester), ['筋トレ', '有酸素']);
      expect(_selectedType(tester), 'strength_training');
      expect(_textOf(tester, _contentField), 'スクワット');
      expect(_textOf(tester, _minutesField), '30');
      // 整数の消費カロリー（200.0）は末尾の 0 を出さない
      expect(_textOf(tester, _kcalField), '200');
      expect(find.text(_dateLabel(record.recordedAt)), findsOneWidget);
      expect(_dateField(tester).original, record.recordedAt);
      expect(_dateField(tester).value, isNull);
      expect(find.byType(TrainerShareToggle), findsNothing);
      expect(_primary('保存'), findsOneWidget);
      expect(find.text('この記録を削除'), findsOneWidget);
    });

    testWidgets('元の値が無い欄（メモ・時間・消費カロリーなし）は空', (tester) async {
      await _openSheet(
        tester,
        editing: _manualRecord(
          type: 'cardio',
          memo: null,
          duration: null,
          calories: null,
        ),
      );

      expect(_selectedType(tester), 'cardio');
      expect(_textOf(tester, _contentField), isEmpty);
      expect(_textOf(tester, _minutesField), isEmpty);
      expect(_textOf(tester, _kcalField), isEmpty);
    });

    testWidgets('変えた値で保存する（日時を選ばなければ recordedAt は null）。閉じて「保存しました」',
        (tester) async {
      final record = _manualRecord();
      final service = await _openSheet(tester, editing: record);

      await _selectType(tester, '有酸素');
      await tester.enterText(_contentField, 'ジョギング');
      await tester.enterText(_minutesField, '45');
      await tester.enterText(_kcalField, '320');
      await _tapPrimary(tester, '保存');

      final call = service.updateExerciseCalls.single;
      expect(call.original, same(record));
      expect(
        call.draft,
        ExerciseDraft(
          exerciseType: 'cardio',
          content: 'ジョギング',
          minutes: 45,
          kcal: 320,
        ),
      );
      expect(call.recordedAt, isNull);
      expect(service.log, ['updateExercise']);
      expect(_sheet, findsNothing);
      expect(find.text('保存しました'), findsOneWidget);
    });

    testWidgets('内容・時間・消費カロリーを空にすると、値なしで保存する', (tester) async {
      final record = _manualRecord();
      final service = await _openSheet(tester, editing: record);

      await tester.enterText(_contentField, '');
      await tester.enterText(_minutesField, '');
      await tester.enterText(_kcalField, '');
      await _tapPrimary(tester, '保存');

      final call = service.updateExerciseCalls.single;
      expect(call.original, same(record));
      expect(call.draft, ExerciseDraft(exerciseType: 'strength_training'));
    });

    testWidgets('日時を選び直すと、その日時を渡す', (tester) async {
      final handle = tester.ensureSemantics();
      final record = _manualRecord();
      final service = await _openSheet(tester, editing: record);

      // 元の日時（今日の 0:00）から 1 日前へ
      await _pickYesterday(tester);

      final picked = _dateField(tester).value!;
      final original = record.recordedAt;
      expect(
        picked,
        DateTime(original.year, original.month, original.day - 1, 0, 0),
      );
      expect(find.text(_dateLabel(picked)), findsOneWidget);
      await _tapPrimary(tester, '保存');

      final call = service.updateExerciseCalls.single;
      expect(call.recordedAt, picked);
      expect(
        call.draft,
        ExerciseDraft(
          exerciseType: 'strength_training',
          content: 'スクワット',
          minutes: 30,
          kcal: 200,
        ),
      );
      handle.dispose();
    });

    testWidgets('元の日時と同じ分を選び直しただけなら、日時は変えない（null）', (tester) async {
      // 秒まである元の日時（今日の 0:00:15）。ホイールは分まで
      final record = _manualRecord(recordedAt: _todayAt(0, 0, 15));
      final service = await _openSheet(tester, editing: record);

      // 回さずに「決定」（最初の位置は元の日時の分）
      await tester.tap(find.byType(RecordDateTimeField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();
      expect(_dateField(tester).value, isNotNull);

      // 何も変えていないので、閉じるときに確認は出ない
      await tester.tap(find.byType(FcCloseButton));
      await tester.pumpAndSettle();
      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(_sheet, findsNothing);

      // 保存しても日時は送らない
      await tester.tap(find.text('開く'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(RecordDateTimeField));
      await tester.pumpAndSettle();
      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();
      await _tapPrimary(tester, '保存');
      expect(service.updateExerciseCalls.single.recordedAt, isNull);
    });

    testWidgets(
        '小数の消費カロリー（150.5）は丸めずに出し、欄を触らなければ元の値のまま'
        '（下書きの整数と元の行をそろえ、消費カロリーを変えたことにしない）', (tester) async {
      final record = _manualRecord(calories: 150.5);
      final service = await _openSheet(tester, editing: record);

      expect(_textOf(tester, _kcalField), '150.5');
      // 欄に入って離れただけでは知らせない（元の値のまま）
      await tester.tap(_kcalField);
      await tester.pump();
      await tester.tap(_contentField);
      await tester.pumpAndSettle();
      expect(find.text(_numberErrorText), findsNothing);

      await tester.enterText(_contentField, 'スクワット 3セット');
      await _tapPrimary(tester, '保存');

      final call = service.updateExerciseCalls.single;
      expect(call.draft.content, 'スクワット 3セット');
      expect(call.draft.minutes, 30);
      // service は「下書きの kcal を小数にした値」と「元の行の calories」が違うときだけ消費カロリーを送る。
      // 欄を触っていないので、渡す元の行の calories は下書きの値にそろっている（DB の 150.5 は変わらない）
      expect(call.draft.kcal, isNotNull);
      expect(call.original.calories, call.draft.kcal!.toDouble());
      // ほかの列は元の行のまま（変えた列だけを送る比べ方が崩れない）
      expect(call.original.id, record.id);
      expect(call.original.exerciseType, record.exerciseType);
      expect(call.original.memo, record.memo);
      expect(call.original.duration, record.duration);
      expect(call.original.recordedAt, record.recordedAt);
      expect(call.recordedAt, isNull);
    });

    testWidgets('小数の消費カロリーの欄を書き換えたら、その整数で保存する（元の行はそのまま）', (tester) async {
      final record = _manualRecord(calories: 150.5);
      final service = await _openSheet(tester, editing: record);

      await tester.enterText(_kcalField, '150');
      await _tapPrimary(tester, '保存');

      final call = service.updateExerciseCalls.single;
      expect(call.original, same(record));
      expect(call.draft.kcal, 150);
    });

    testWidgets('小数の消費カロリーのまま何も変えなければ、閉じるときに確認を出さない', (tester) async {
      await _openSheet(tester, editing: _manualRecord(calories: 150.5));

      await tester.tap(find.byType(FcCloseButton));
      await tester.pumpAndSettle();

      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(_sheet, findsNothing);
    });

    testWidgets('筋トレ・有酸素以外の種類（ウォーキング）は、その種類を選択肢に足して選んだ状態で出す。ほかに変えても選択肢は残る',
        (tester) async {
      final record = _manualRecord(
        type: 'walking',
        memo: '駅まで',
        duration: 40,
        calories: null,
      );
      final service = await _openSheet(tester, editing: record);

      expect(_typeLabels(tester), ['筋トレ', '有酸素', 'ウォーキング']);
      expect(_typeValues(tester), ['strength_training', 'cardio', 'walking']);
      expect(_selectedType(tester), 'walking');

      await _selectType(tester, '有酸素');
      expect(_selectedType(tester), 'cardio');
      expect(_typeLabels(tester), ['筋トレ', '有酸素', 'ウォーキング']);

      // ウォーキングに戻せば変えていない（閉じるときに確認を出さない）
      await _selectType(tester, 'ウォーキング');
      expect(_selectedType(tester), 'walking');
      await tester.tap(find.byType(FcCloseButton));
      await tester.pumpAndSettle();
      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(_sheet, findsNothing);
      expect(service.log, isEmpty);
    });

    testWidgets('ウォーキングの記録を有酸素に変えて保存する', (tester) async {
      final record = _manualRecord(
        type: 'walking',
        memo: '駅まで',
        duration: 40,
        calories: null,
      );
      final service = await _openSheet(tester, editing: record);

      await _selectType(tester, '有酸素');
      await _tapPrimary(tester, '保存');

      final call = service.updateExerciseCalls.single;
      expect(call.original, same(record));
      expect(
        call.draft,
        ExerciseDraft(exerciseType: 'cardio', content: '駅まで', minutes: 40),
      );
    });

    testWidgets('ウォーキングのまま時間だけ直すと、種類は walking のまま', (tester) async {
      final record = _manualRecord(
        type: 'walking',
        memo: '駅まで',
        duration: 40,
        calories: null,
      );
      final service = await _openSheet(tester, editing: record);

      await tester.enterText(_minutesField, '45');
      await _tapPrimary(tester, '保存');

      expect(
        service.updateExerciseCalls.single.draft,
        ExerciseDraft(exerciseType: 'walking', content: '駅まで', minutes: 45),
      );
    });

    testWidgets('編集でも時間・消費カロリーを検証する', (tester) async {
      final service = await _openSheet(tester, editing: _manualRecord());

      await tester.enterText(_minutesField, '0');
      await tester.enterText(_kcalField, '2147483648');
      await _tapPrimary(tester, '保存');

      expect(_errorOf('時間'), findsOneWidget);
      expect(_errorOf('消費カロリー'), findsOneWidget);
      expect(service.log, isEmpty);
      expect(_sheet, findsOneWidget);
    });

    testWidgets('元の値から変えていなければ、閉じるときに確認を出さない', (tester) async {
      await _openSheet(tester, editing: _manualRecord());

      // 文字は違っても同じ値（30 → 030、前後の空白）なら変えていない
      await tester.enterText(_minutesField, '030');
      await tester.enterText(_contentField, ' スクワット ');
      await tester.pump();
      await tester.tap(find.byType(FcCloseButton));
      await tester.pumpAndSettle();

      expect(find.text('入力を破棄しますか？'), findsNothing);
      expect(_sheet, findsNothing);
    });

    for (final (name, change)
        in <(String, Future<void> Function(WidgetTester))>[
      ('種類', (t) => _selectType(t, '有酸素')),
      ('内容', (t) => t.enterText(_contentField, '')),
      ('時間', (t) => t.enterText(_minutesField, '31')),
      ('消費カロリー', (t) => t.enterText(_kcalField, '')),
    ]) {
      testWidgets('$nameを元の値から変えたら、閉じるときに確認を出す', (tester) async {
        await _openSheet(tester, editing: _manualRecord());

        await change(tester);
        await tester.pump();
        await tester.tap(find.byType(FcCloseButton));
        await tester.pumpAndSettle();

        expect(find.text('入力を破棄しますか？'), findsOneWidget);
      });
    }

    for (final (name, error, text) in <(String, Object, String)>[
      (
        '日時の範囲の外の拒否',
        _rejected('RECORDS_RECORDED_AT_OUT_OF_RANGE'),
        _outOfRangeFailure,
      ),
      ('ほかの拒否', _rejected('RECORDS_UPDATE_FORBIDDEN'), '保存できませんでした。'),
      (
        '通信の失敗',
        const SocketException('Failed host lookup'),
        _longUpdateFailure
      ),
    ]) {
      testWidgets('保存の$name: 「$text」。入力は残る', (tester) async {
        final service = FakeRecordWriteService()..nextError = error;
        await _openSheet(tester, service: service, editing: _manualRecord());

        await _selectType(tester, '有酸素');
        await tester.enterText(_minutesField, '45');
        await _tapPrimary(tester, '保存');

        expect(find.text(text), findsOneWidget);
        final notice = tester.getRect(find.byType(FcInlineNotice));
        final button = tester.getRect(_primary('保存'));
        expect(button.top - notice.bottom, AppSpacing.md);
        expect(_selectedType(tester), 'cardio');
        expect(_textOf(tester, _minutesField), '45');
        expect(_textOf(tester, _contentField), 'スクワット');
        expect(_sheet, findsOneWidget);
      });
    }

    testWidgets('元の日時が 7 日より前なら、日時は押せず「7日より前の記録は日時を変えられません」', (tester) async {
      final now = DateTime.now();
      await _openSheet(
        tester,
        editing: _manualRecord(
          recordedAt: DateTime(now.year, now.month, now.day - 10, 7, 30),
        ),
      );

      expect(find.text('7日より前の記録は日時を変えられません'), findsOneWidget);
      // 値は直せる
      expect(tester.widget<TextField>(_contentField).enabled, isTrue);
      expect(tester.widget<TextField>(_minutesField).enabled, isTrue);
      expect(tester.widget<TextField>(_kcalField).enabled, isTrue);
    });
  });

  group('削除', () {
    testWidgets('「この記録を削除」→ 確認 →「キャンセル」なら消さない', (tester) async {
      final service = await _openSheet(tester, editing: _manualRecord());

      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      expect(find.text('この記録を削除しますか？'), findsOneWidget);
      expect(find.text('削除する'), findsOneWidget);

      await tester.tap(find.text('キャンセル'));
      await tester.pumpAndSettle();
      expect(service.log, isEmpty);
      expect(_sheet, findsOneWidget);
    });

    testWidgets('「削除する」で消し、閉じて「削除しました」', (tester) async {
      final record = _manualRecord();
      final service = await _openSheet(tester, editing: record);

      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();

      final call = service.deleteCalls.single;
      expect(call.kind, RecordKind.exercise);
      expect(call.id, record.id);
      expect(call.imagePaths, isEmpty);
      expect(_sheet, findsNothing);
      expect(find.text('削除しました'), findsOneWidget);
    });

    testWidgets('削除中は「処理しています…」。主ボタンも閉じるも効かない', (tester) async {
      final service = FakeRecordWriteService()..hold = Completer<void>();
      await _openSheet(tester, service: service, editing: _manualRecord());

      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();

      expect(find.text('処理しています…'), findsOneWidget);
      expect(tester.widget<TextField>(_contentField).enabled, isFalse);
      expect(tester.widget<TextField>(_minutesField).enabled, isFalse);
      await tester.tap(_primary('保存'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(service.log, ['deleteRecord']);
      expect(_sheet, findsOneWidget);

      service.hold!.complete();
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(find.text('削除しました'), findsOneWidget);
    });

    testWidgets('削除の失敗は主ボタンの上に知らせ、シートは残る', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('Failed host lookup');
      await _openSheet(tester, service: service, editing: _manualRecord());

      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();

      expect(find.text(_longDeleteFailure), findsOneWidget);
      expect(find.text('この記録を削除'), findsOneWidget);
      expect(_sheet, findsOneWidget);
    });

    testWidgets('削除の拒否は短い文言', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = _rejected('RECORDS_DELETE_FORBIDDEN');
      await _openSheet(tester, service: service, editing: _manualRecord());

      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();

      expect(find.text('削除できませんでした。'), findsOneWidget);
    });
  });

  group('結果の知らせ（届いた・送信待ち・拒否・端末に保存できない）', () {
    for (final op in _operations()) {
      testWidgets('${op.name}: 送信待ち（queued）なら閉じて「${op.queued}」',
          (tester) async {
        final service = FakeRecordWriteService()
          ..outcome = RecordSubmitOutcome.queued;
        await _openSheet(tester, service: service, editing: op.editing);

        await op.submit(tester);

        expect(service.log, [op.call]);
        expect(_sheet, findsNothing);
        expect(_toast(op.queued), findsOneWidget);
        expect(find.text(op.delivered), findsNothing);
      });

      testWidgets('${op.name}: 届いた（delivered）なら今までどおり閉じて「${op.delivered}」',
          (tester) async {
        final service = FakeRecordWriteService()
          ..outcome = RecordSubmitOutcome.delivered;
        await _openSheet(tester, service: service, editing: op.editing);

        await op.submit(tester);

        expect(service.log, [op.call]);
        expect(_sheet, findsNothing);
        expect(_toast(op.delivered), findsOneWidget);
        expect(find.text(op.queued), findsNothing);
      });

      testWidgets('${op.name}: 拒否はシートの中に「${op.rejected}」（送信待ちにしない・入力は残る）',
          (tester) async {
        final service = FakeRecordWriteService()
          ..outcome = RecordSubmitOutcome.queued
          ..nextError = op.rejection;
        await _openSheet(tester, service: service, editing: op.editing);

        await op.submit(tester);

        expect(service.log, [op.call]);
        _expectFailureInSheet(tester, op, op.rejected);
        expect(find.text(op.queued), findsNothing);
      });

      testWidgets(
          '${op.name}: 端末に保存できないときは、シートの中に「$_storageFailure」（入力は残る）。'
          'もう一度押して送信待ちにできる', (tester) async {
        final service = FakeRecordWriteService()
          ..outcome = RecordSubmitOutcome.queued
          ..nextError = const OutboxStorageException('キューのファイルに書けません');
        await _openSheet(tester, service: service, editing: op.editing);

        await op.submit(tester);

        expect(service.log, [op.call]);
        _expectFailureInSheet(tester, op, _storageFailure);

        // 端末に書ければ、送信待ちにして閉じる
        await op.submit(tester);
        expect(service.log, [op.call, op.call]);
        expect(_sheet, findsNothing);
        expect(_toast(op.queued), findsOneWidget);
      });
    }

    testWidgets('送信待ちになるまで（最長 5 秒）は「記録しています…」のまま閉じない。返ったら閉じて送信待ちのトースト',
        (tester) async {
      final service = FakeRecordWriteService()
        ..outcome = RecordSubmitOutcome.queued
        ..hold = Completer<void>();
      await _openSheet(tester, service: service);
      await tester.enterText(_contentField, 'スクワット');

      await tester.tap(_primary('記録する'));
      await tester.pump();
      expect(find.text('記録しています…'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      service.hold!.complete();
      await tester.pumpAndSettle();
      expect(_sheet, findsNothing);
      expect(_toast(_queuedCreateText), findsOneWidget);
    });

    testWidgets('送る（トレーナーにも送る）は送信キューに通さない: 送れたら「送りました」', (tester) async {
      // service の作成・編集・削除が送信待ちを返す設定でも、送るは送れたら届いた
      final service = FakeRecordWriteService()
        ..outcome = RecordSubmitOutcome.queued;
      await _openSheet(tester, service: service);

      await tester.enterText(_contentField, 'スクワット');
      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      await _tapPrimary(tester, '送る');

      expect(service.log, ['sendToTrainer']);
      expect(_sheet, findsNothing);
      expect(_toast('送りました'), findsOneWidget);
      expect(find.text(_queuedCreateText), findsNothing);
    });
  });

  group('送信待ちの記録から開く（送信待ちの値を重ねた記録。今の編集と同じ）', () {
    testWidgets(
        '送信待ちの作成の記録: 題名「運動の記録を編集」・送信待ちの値・「保存」・「この記録を削除」。'
        '保存はその記録を元にし、送信待ちなら「$_queuedUpdateText」', (tester) async {
      final entry = _overlay([
        _outboxItem(
          id: 'item-1',
          operation: OutboxOperation.create,
          recordId: 'exercise-pending-1',
          values: const {
            'exercise_type': 'cardio',
            'memo': 'ジョギング',
            'duration': 30,
            'calories': 200,
          },
        ),
      ]).leading.single;
      expect(entry.label, OutboxRowLabel.pending);
      final row = entry.record;
      final service = FakeRecordWriteService()
        ..outcome = RecordSubmitOutcome.queued;
      await _openSheet(tester, service: service, editing: row);

      expect(find.text('運動の記録を編集'), findsOneWidget);
      expect(_selectedType(tester), 'cardio');
      expect(_textOf(tester, _contentField), 'ジョギング');
      expect(_textOf(tester, _minutesField), '30');
      expect(_textOf(tester, _kcalField), '200');
      expect(find.text(_dateLabel(row.recordedAt)), findsOneWidget);
      expect(find.byType(TrainerShareToggle), findsNothing);
      expect(_primary('保存'), findsOneWidget);
      expect(find.text('この記録を削除'), findsOneWidget);

      await tester.enterText(_minutesField, '45');
      await _tapPrimary(tester, '保存');

      final call = service.updateExerciseCalls.single;
      expect(call.original, same(row));
      expect(
        call.draft,
        ExerciseDraft(
          exerciseType: 'cardio',
          content: 'ジョギング',
          minutes: 45,
          kcal: 200,
        ),
      );
      expect(call.recordedAt, isNull);
      expect(service.log, ['updateExercise']);
      expect(_sheet, findsNothing);
      expect(_toast(_queuedUpdateText), findsOneWidget);
    });

    testWidgets('送信待ちの編集を重ねた記録: 重ねた値で開き、削除はその記録の id。送信待ちなら「$_queuedDeleteText」',
        (tester) async {
      final record = _manualRecord();
      final entry = _overlay(
        [
          _outboxItem(
            id: 'item-2',
            operation: OutboxOperation.update,
            recordId: record.id,
            values: const {'memo': 'スクワット 3セット', 'duration': 45},
          ),
        ],
        records: [record],
      ).decorate(record);
      expect(entry.label, OutboxRowLabel.pendingUpdate);
      final service = FakeRecordWriteService()
        ..outcome = RecordSubmitOutcome.queued;
      await _openSheet(tester, service: service, editing: entry.record);

      expect(find.text('運動の記録を編集'), findsOneWidget);
      expect(_selectedType(tester), 'strength_training');
      expect(_textOf(tester, _contentField), 'スクワット 3セット');
      expect(_textOf(tester, _minutesField), '45');
      expect(_textOf(tester, _kcalField), '200');
      expect(_primary('保存'), findsOneWidget);

      await tester.tap(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除する'));
      await tester.pumpAndSettle();

      final call = service.deleteCalls.single;
      expect(call.kind, RecordKind.exercise);
      expect(call.id, record.id);
      expect(_sheet, findsNothing);
      expect(_toast(_queuedDeleteText), findsOneWidget);
    });
  });

  group('文字 2.0・幅 320・ダーク', () {
    testWidgets('作成（スイッチ・失敗の知らせ）: 文字 2.0・幅 320 であふれない', (tester) async {
      final service = FakeRecordWriteService()
        ..nextError = const SocketException('x');
      await _openSheet(
        tester,
        service: service,
        textScale: 2.0,
        size: const Size(320, 640),
      );

      await tester.enterText(_contentField, 'スクワット 3セットと腕立て伏せ');
      await tester.enterText(_minutesField, '30');
      await tester.enterText(_kcalField, '200');
      await _tapPrimary(tester, '記録する');

      expect(tester.takeException(), isNull);
      expect(find.text(_longCreateFailure), findsOneWidget);
      // 主ボタンは画面の中・高さ 48 以上・左右 16
      final button = tester.getRect(_primary('記録する'));
      expect(button.left, AppSpacing.pageHorizontalCompact);
      expect(button.height, greaterThanOrEqualTo(48));
      expect(button.bottom, lessThanOrEqualTo(640));
      // スイッチまでスクロールして出せる
      await tester.ensureVisible(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('作成（検証の知らせ）: 文字 2.0・幅 320 では時間・消費カロリーを縦に積み、あふれない',
        (tester) async {
      final service =
          await _openSheet(tester, textScale: 2.0, size: const Size(320, 640));

      await tester.enterText(_minutesField, '0');
      await tester.enterText(_kcalField, '0');
      await _tapPrimary(tester, '記録する');

      expect(tester.takeException(), isNull);
      expect(service.log, isEmpty);
      expect(_errorOf('時間'), findsOneWidget);
      expect(_errorOf('消費カロリー'), findsOneWidget);
      // 縦に積む（時間の知らせの下に消費カロリーの欄）
      expect(
        tester.getRect(_errorOf('時間')).bottom,
        lessThan(tester.getRect(_kcalField).top),
      );
      expect(
        tester.getRect(_minutesField).left,
        tester.getRect(_kcalField).left,
      );
    });

    testWidgets('編集（筋トレ・有酸素以外の種類・削除あり）: 文字 2.0・幅 320・ダークであふれない',
        (tester) async {
      await _openSheet(
        tester,
        editing: _manualRecord(type: 'walking', memo: '駅まで歩いた'),
        brightness: Brightness.dark,
        textScale: 2.0,
        size: const Size(320, 640),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('運動の記録を編集'), findsOneWidget);
      expect(_typeLabels(tester), ['筋トレ', '有酸素', 'ウォーキング']);
      await tester.ensureVisible(find.text('この記録を削除'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('この記録を削除'), findsOneWidget);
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

    testWidgets('ダーク・送る: 例外なく描ける', (tester) async {
      await _openSheet(tester, brightness: Brightness.dark);

      await tester.tap(find.text('トレーナーにも送る'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(_primary('送る'), findsOneWidget);
    });
  });
}
