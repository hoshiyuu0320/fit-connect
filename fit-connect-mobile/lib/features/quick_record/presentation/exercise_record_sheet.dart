import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/exercise_records/models/exercise_record_model.dart';
import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_kind.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_date_time_field.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_sheet_frame.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/trainer_share_toggle.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

// ============================================
// 運動の記録のシート（フェーズ10.2 設計 §4.5〜§4.9）
//
// 作成 `showExerciseRecordSheet(context)`:
// - 欄: 種類（筋トレ・有酸素。既定は筋トレ）・内容（任意）・時間（分。任意）・消費カロリー（kcal。任意）・
//   日時・「トレーナーにも送る」（担当トレーナーが分かるときだけ）。種類だけでも記録できる
// - 主ボタン: 「記録する」（記録の表へ直接書く）。スイッチがオンなら「送る」（タグ付きのメッセージ。
//   記録はサーバーが作る）
// - 日時とスイッチ: スイッチがオンなら日時は「今」で押せない。日時を選んでいるならスイッチは押せない
// - id: 記録の id とメッセージの id は別々（どちらも UUID v4）。同じ入力（下書き・日時）の送り直しは
//   同じ id を使う（前の試行が実は届いていたら、その行が成功として返る。二重にしない）。
//   入力を変えたら新しい id
//
// 編集 `showExerciseRecordSheet(context, editing: record)`（手入力の記録のカードからだけ開く）:
// - 題名「運動の記録を編集」・主ボタン「保存」・下に「この記録を削除」。スイッチは出さない
// - 元の種類が筋トレ・有酸素以外（ウォーキングなど）なら、その種類も選択肢に足して選んだ状態で出す
//   （ほかの種類に変えても、その選択肢は残す）
// - 保存は service が元の行と比べて、変えた列だけを送る。日時は選び直したときだけ渡す。
//   時間・消費カロリーの欄を触っていなければ元の値のまま（小数の消費カロリーも変えない）
// - 送信待ちの記録（送信待ちの値を重ねた記録。フェーズ10.4）から開いたときも同じ（分かれ道は無い。
//   重ねた値を元の行として渡し、service が送信待ちの項目にまとめる）
//
// 共通:
// - 時間・消費カロリーは、空なら無し、入れたら 1 以上の整数（小数点の無い数字のキーボード）。
//   検証は、欄を離れたときと主ボタンを押したとき（欄のすぐ下）。主ボタンは押せない状態にしない
// - 書き込みの失敗（拒否・端末に保存できない）は主ボタンのすぐ上（入力は残す。入力を変えたら消す）
// - 書き込み中は入力と操作を固め、シートは閉じない（枠の RecordSheetFrame。service は最長 5 秒で返る）
// - 届いた・送信待ちにしたらシートを閉じ、シートを開いたページの messenger で短いトースト
//   （届いた「記録しました」など、送信待ち「送信待ちにしました。つながったら送ります」など）
// ============================================

/// 運動の記録のシートを開く。[editing] を渡すと、その記録（手入力の記録・送信待ちの記録）の編集になる。
///
/// 記録・送信・保存・削除が届いたらシートを閉じ、「記録しました」「送りました」「保存しました」
/// 「削除しました」を短く出す。送信待ちにした（[RecordSubmitOutcome.queued]）ときは
/// [RecordWriteAction.queuedText]（「送信待ちにしました。つながったら送ります」など）を出す
/// （messenger はシートを開く前に、このページのものを取っておく）。
/// 閉じる・破棄では何も出さない。記録のシートがもう開いているときは開かない（[showRecordSheet]）
Future<void> showExerciseRecordSheet(
  BuildContext context, {
  ExerciseRecord? editing,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = await showRecordSheet<
      ({RecordWriteAction action, RecordSubmitOutcome outcome})>(
    context,
    builder: (_) => ExerciseRecordSheet(editing: editing),
  );
  if (done == null) return;
  final (:action, :outcome) = done;
  showRecordToast(
    messenger,
    switch (outcome) {
      RecordSubmitOutcome.delivered => action.successText,
      RecordSubmitOutcome.queued => action.queuedText,
    },
  );
}

/// 運動の記録のシートの中身（[showExerciseRecordSheet] が開く）。
///
/// 入力（下書き）はこの State が持つ。書き込みは [recordWriteServiceProvider]。
/// 書き込みが通ったら（届いた・送信待ちにした）、した操作（[RecordWriteAction]）と結果
/// （[RecordSubmitOutcome]。「トレーナーにも送る」は送れたら届いた）の組を `Navigator.pop` で返す
class ExerciseRecordSheet extends ConsumerStatefulWidget {
  const ExerciseRecordSheet({super.key, this.editing});

  /// 編集する記録（手入力の記録。送信待ちの値を重ねた記録も同じ）。null なら作成
  final ExerciseRecord? editing;

  /// 時間・消費カロリーが読めないときの知らせ（欄のすぐ下）
  static const String numberErrorText = '1以上の整数で入れてください';

  @override
  ConsumerState<ExerciseRecordSheet> createState() =>
      _ExerciseRecordSheetState();
}

/// 1 回の書き込みの入力（下書きと日時）。前の試行と同じなら、同じ id で送り直す
typedef _ExerciseAttempt = ({ExerciseDraft draft, DateTime? recordedAt});

/// 時間・消費カロリーの欄の読み取り。[valid] が false なら読めない（欄の下に知らせる）。
/// [value] は欄の値（空なら null。編集で欄を触っていなければ元の値で、消費カロリーは小数のこともある）
typedef _NumberInput = ({bool valid, num? value});

class _ExerciseRecordSheetState extends ConsumerState<ExerciseRecordSheet> {
  static const _uuid = Uuid();

  late final TextEditingController _contentController;
  late final TextEditingController _minutesController;
  late final TextEditingController _kcalController;
  final FocusNode _minutesFocus = FocusNode();
  final FocusNode _kcalFocus = FocusNode();

  /// 選べる種類（exercise_type）。筋トレ・有酸素と、編集で元の種類がそれ以外ならその種類（この並び）
  late final List<String> _types;

  /// 時間・消費カロリーの欄の初期値（編集は元の値。作成は空）
  late final String _initialMinutesText;
  late final String _initialKcalText;

  /// 選んでいる種類（exercise_type。作成の既定は筋トレ）
  late String _type;

  /// 選んだ日時。作成では null が「今」（日時を送らない）、編集では null が「変えない」
  DateTime? _recordedAt;

  /// 「トレーナーにも送る」（作成のときだけ。初期値は毎回オフ。設計 D6）
  bool _share = false;

  /// 時間・消費カロリーの検証の知らせ（欄のすぐ下）。null なら出さない
  String? _minutesError;
  String? _kcalError;

  /// 書き込みの失敗の知らせ（主ボタンのすぐ上）。null なら出さない
  String? _failure;

  /// 主ボタンの書き込み中（記録・送信・保存）
  bool _saving = false;

  /// 削除の書き込み中
  bool _deleting = false;

  /// 前に記録しようとした入力と、それに付けた記録の id（[_recordIdFor]）
  _ExerciseAttempt? _recordAttempt;
  String? _recordId;

  /// 前にトレーナーへ送ろうとした入力と、それに付けたメッセージの id（[_messageIdFor]。記録の id とは別）
  _ExerciseAttempt? _messageAttempt;
  String? _messageId;

  ExerciseRecord? get _editing => widget.editing;

  bool get _locked => _saving || _deleting;

  @override
  void initState() {
    super.initState();
    final editing = _editing;
    final type = editing?.exerciseType ?? exerciseFormTypes.first;
    _types = [
      ...exerciseFormTypes,
      if (!exerciseFormTypes.contains(type)) type,
    ];
    _type = type;

    final duration = editing?.duration;
    final calories = editing?.calories;
    _initialMinutesText = duration == null ? '' : '$duration';
    _initialKcalText = calories == null ? '' : _kcalInputText(calories);
    _contentController = TextEditingController(text: editing?.memo ?? '');
    _minutesController = TextEditingController(text: _initialMinutesText);
    _kcalController = TextEditingController(text: _initialKcalText);
    _minutesFocus.addListener(_onMinutesFocusChanged);
    _kcalFocus.addListener(_onKcalFocusChanged);
  }

  @override
  void dispose() {
    _minutesFocus
      ..removeListener(_onMinutesFocusChanged)
      ..dispose();
    _kcalFocus
      ..removeListener(_onKcalFocusChanged)
      ..dispose();
    _contentController.dispose();
    _minutesController.dispose();
    _kcalController.dispose();
    super.dispose();
  }

  // ============================================
  // 入力の読み取り
  // ============================================

  /// 時間・消費カロリーの欄の読み取り。
  /// - 編集で欄を初期値の文字のまま（触っていない）にしているときは、元の値 [original] をそのまま使う
  ///   （小数の消費カロリーも丸めない。体重の「欄に触れていなければ元の値」と同じ考え）
  /// - 空なら値なし（任意の欄）
  /// - ほかは [parsePositiveInt]（1 以上の整数）。読めなければ valid が false
  _NumberInput _readNumber(
    TextEditingController controller, {
    required String initialText,
    required num? original,
  }) {
    final text = controller.text.trim();
    if (_editing != null && text == initialText) {
      return (valid: true, value: original);
    }
    if (text.isEmpty) return (valid: true, value: null);
    final value = parsePositiveInt(text);
    return (valid: value != null, value: value);
  }

  /// 時間（分）の欄
  _NumberInput get _minutes => _readNumber(
        _minutesController,
        initialText: _initialMinutesText,
        original: _editing?.duration,
      );

  /// 消費カロリー（kcal）の欄
  _NumberInput get _kcal => _readNumber(
        _kcalController,
        initialText: _initialKcalText,
        original: _editing?.calories,
      );

  /// 内容の値（前後の空白を除き、空なら null。[ExerciseDraft.content] と同じ形）
  String? get _content => _textOrNull(_contentController.text);

  /// 編集で選び直した日時。元の日時と同じ分（カードに出ている日時と同じ）なら「変えない」（null）とみなす
  DateTime? get _changedRecordedAt {
    final picked = _recordedAt;
    final editing = _editing;
    if (picked == null || editing == null) return picked;
    return _sameMinute(picked, editing.recordedAt) ? null : picked;
  }

  /// 入力があるか（閉じるときに破棄の確認を出す）。
  /// 作成: 内容・時間・消費カロリーのどれかが空でない、または日時を選んだ
  /// （種類・「トレーナーにも送る」だけの変更は数えない）。
  /// 編集: 元の値から 1 つでも変えた（種類も含む）
  bool get _dirty {
    final editing = _editing;
    if (editing == null) {
      return _content != null ||
          _minutesController.text.trim().isNotEmpty ||
          _kcalController.text.trim().isNotEmpty ||
          _recordedAt != null;
    }
    final minutes = _minutes;
    final kcal = _kcal;
    return _type != editing.exerciseType ||
        _content != _textOrNull(editing.memo) ||
        (!minutes.valid || minutes.value != editing.duration) ||
        (!kcal.valid || kcal.value != editing.calories) ||
        _changedRecordedAt != null;
  }

  /// 「トレーナーにも送る」を出すか（作成で、担当のトレーナーが分かるときだけ）
  bool _canShare(String? trainerId) => _editing == null && trainerId != null;

  // ============================================
  // 入力の変更
  // ============================================

  /// 時間の欄を検証し、欄の下の知らせを出し直す。読めれば true（空も読める）
  bool _validateMinutes() {
    final valid = _minutes.valid;
    final error = valid ? null : ExerciseRecordSheet.numberErrorText;
    if (error != _minutesError) setState(() => _minutesError = error);
    return valid;
  }

  /// 消費カロリーの欄を検証し、欄の下の知らせを出し直す。読めれば true（空も読める）
  bool _validateKcal() {
    final valid = _kcal.valid;
    final error = valid ? null : ExerciseRecordSheet.numberErrorText;
    if (error != _kcalError) setState(() => _kcalError = error);
    return valid;
  }

  /// 時間の欄を離れたら検証する
  void _onMinutesFocusChanged() {
    if (_minutesFocus.hasFocus || !mounted) return;
    _validateMinutes();
  }

  /// 消費カロリーの欄を離れたら検証する
  void _onKcalFocusChanged() {
    if (_kcalFocus.hasFocus || !mounted) return;
    _validateKcal();
  }

  void _onTypeChanged(String type) {
    setState(() {
      _type = type;
      _failure = null;
    });
  }

  void _onContentChanged(String _) => setState(() => _failure = null);

  void _onMinutesChanged(String _) {
    setState(() {
      _failure = null;
      // 知らせを出しているときは、読める値に直した時点で消す（出すのは欄を離れたときと主ボタンのとき）
      if (_minutesError != null && _minutes.valid) _minutesError = null;
    });
  }

  void _onKcalChanged(String _) {
    setState(() {
      _failure = null;
      if (_kcalError != null && _kcal.valid) _kcalError = null;
    });
  }

  void _onRecordedAtChanged(DateTime? value) {
    setState(() {
      _recordedAt = value;
      // 過去の日時を選んだら送れない（スイッチも押せなくなる）
      if (value != null) _share = false;
      _failure = null;
    });
  }

  void _onShareChanged(bool value) {
    setState(() {
      _share = value;
      _failure = null;
    });
  }

  // ============================================
  // 書き込み
  // ============================================

  /// 記録の id（UUID v4）。前に記録しようとした入力と同じなら同じ id を返す
  /// （前の試行が実は届いていたら、送り直しはその行を返す）。入力が変わっていたら新しい id
  String _recordIdFor(_ExerciseAttempt attempt) {
    final id = _recordId;
    if (id != null && attempt == _recordAttempt) return id;
    _recordAttempt = attempt;
    return _recordId = _uuid.v4();
  }

  /// メッセージの id（UUID v4。記録の id とは別）。考え方は [_recordIdFor] と同じ
  String _messageIdFor(_ExerciseAttempt attempt) {
    final id = _messageId;
    if (id != null && attempt == _messageAttempt) return id;
    _messageAttempt = attempt;
    return _messageId = _uuid.v4();
  }

  /// 編集の保存で service に渡す元の行。
  ///
  /// 下書きの消費カロリー（[ExerciseDraft.kcal]）は整数なので、小数の元の値（150.5 など）は下書きで
  /// 表せない。消費カロリーの欄を触っていない（元の値のまま）なら、渡す元の行の消費カロリーを下書きの値に
  /// そろえ、service が消費カロリーの列を送らないようにする（DB の値は元の小数のまま残る）。
  /// それ以外は元の行をそのまま渡す
  ExerciseRecord _originalForUpdate(
    ExerciseRecord editing,
    ExerciseDraft draft,
  ) {
    final calories = editing.calories;
    final kcal = draft.kcal;
    final untouched = _kcalController.text.trim() == _initialKcalText;
    if (!untouched || calories == null || kcal == null || calories == kcal) {
      return editing;
    }
    return editing.copyWith(calories: kcal.toDouble());
  }

  /// 書き込みが通ったら（届いた・送信待ちにした）、した操作 [action] と結果 [outcome] を返してシートを閉じる
  /// （トーストは [showExerciseRecordSheet] が結果で選ぶ）
  void _closeWith(RecordWriteAction action, RecordSubmitOutcome outcome) {
    if (mounted) Navigator.of(context).pop((action: action, outcome: outcome));
  }

  /// 主ボタン: 検証して、記録する・送る・保存する。通ったら（届いた・送信待ちにした）シートを閉じる
  Future<void> _submit() async {
    if (_locked) return;
    final minutesValid = _validateMinutes();
    final kcalValid = _validateKcal();
    if (!minutesValid || !kcalValid) {
      // 読めない欄のうち、上（先）の欄へ
      (minutesValid ? _kcalFocus : _minutesFocus).requestFocus();
      return;
    }

    final editing = _editing;
    final draft = ExerciseDraft(
      exerciseType: _type,
      content: _contentController.text,
      minutes: _minutes.value?.toInt(),
      // 小数の元の値（触っていない消費カロリー）だけが丸められる。保存では列を送らない（[_originalForUpdate]）
      kcal: _kcal.value?.round(),
    );
    final share = _canShare(ref.read(currentTrainerIdProvider)) && _share;
    final action = editing != null
        ? RecordWriteAction.update
        : (share ? RecordWriteAction.send : RecordWriteAction.create);
    final service = ref.read(recordWriteServiceProvider);

    setState(() {
      _saving = true;
      _failure = null;
    });
    final RecordSubmitOutcome outcome;
    try {
      if (editing != null) {
        outcome = await service.updateExercise(
          original: _originalForUpdate(editing, draft),
          draft: draft,
          recordedAt: _changedRecordedAt,
        );
      } else if (share) {
        // 送るときの日時はいつも「今」（送った時刻。日時の行は押せない）。
        // 送信キューに通さないので、送れたら届いた
        await service.sendToTrainer(
          messageId: _messageIdFor((draft: draft, recordedAt: null)),
          kind: RecordKind.exercise,
          text: exerciseTagText(draft),
          tags: exerciseMessageTags(draft),
        );
        outcome = RecordSubmitOutcome.delivered;
      } else {
        final recordedAt = _recordedAt;
        outcome = await service.createExercise(
          id: _recordIdFor((draft: draft, recordedAt: recordedAt)),
          draft: draft,
          recordedAt: recordedAt,
        );
      }
    } catch (e) {
      debugPrint('[ExerciseRecordSheet] ${action.name} に失敗しました: $e');
      if (!mounted) return;
      setState(() {
        _saving = false;
        _failure = recordWriteFailureText(e, action: action);
      });
      return;
    }
    _closeWith(action, outcome);
  }

  /// 「この記録を削除」: 確かめてから消す。通ったら（届いた・送信待ちにした）シートを閉じる
  Future<void> _delete() async {
    final editing = _editing;
    if (editing == null || _locked) return;
    final confirmed = await showRecordConfirmDialog(
      context,
      title: 'この記録を削除しますか？',
      confirmLabel: '削除する',
    );
    if (!confirmed || !mounted || _locked) return;

    final service = ref.read(recordWriteServiceProvider);
    setState(() {
      _deleting = true;
      _failure = null;
    });
    final RecordSubmitOutcome outcome;
    try {
      outcome = await service.deleteRecord(
        kind: RecordKind.exercise,
        id: editing.id,
      );
    } catch (e) {
      debugPrint('[ExerciseRecordSheet] delete に失敗しました: $e');
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _failure = recordWriteFailureText(e, action: RecordWriteAction.delete);
      });
      return;
    }
    _closeWith(RecordWriteAction.delete, outcome);
  }

  @override
  Widget build(BuildContext context) {
    final editing = _editing;
    final canShare = _canShare(ref.watch(currentTrainerIdProvider));
    final labels =
        _primaryLabels(editing: editing != null, share: canShare && _share);

    return RecordSheetFrame(
      title: editing == null ? '運動を記録' : '運動の記録を編集',
      primaryLabel: labels.label,
      primaryLoadingLabel: labels.loading,
      onPrimary: _submit,
      saving: _saving,
      busy: _deleting,
      dirty: _dirty,
      errorMessage: _failure,
      footer: editing == null
          ? null
          : RecordDeleteButton(
              onPressed: _saving ? null : _delete,
              loading: _deleting,
            ),
      child: _ExerciseRecordFields(
        types: _types,
        type: _type,
        onTypeChanged: _onTypeChanged,
        contentController: _contentController,
        minutesController: _minutesController,
        minutesFocusNode: _minutesFocus,
        minutesError: _minutesError,
        kcalController: _kcalController,
        kcalFocusNode: _kcalFocus,
        kcalError: _kcalError,
        locked: _locked,
        recordedAt: _recordedAt,
        originalRecordedAt: editing?.recordedAt,
        onRecordedAtChanged: _onRecordedAtChanged,
        share: canShare ? _share : null,
        onShareChanged: _onShareChanged,
        onContentChanged: _onContentChanged,
        onMinutesChanged: _onMinutesChanged,
        onKcalChanged: _onKcalChanged,
      ),
    );
  }
}

/// 運動のシートの欄（種類・内容・時間・消費カロリー・日時・「トレーナーにも送る」）。状態は持たない
/// （[ExerciseRecordSheet] が持つ。プレビューでもそのまま使う）。
///
/// - 種類は単独の行のセグメント（読み上げは「種類」のまとまり）
/// - 時間・消費カロリーは横に並べ、文字を大きくしているときは縦に積む（縮めない）
/// - [locked]（書き込み中）は入力欄を `enabled: false` にする（押せなくするのは枠）
/// - [share] が null なら「トレーナーにも送る」を出さない（編集・担当トレーナーが分からないとき）。
///   オンなら日時は「今」で押せない（送った時刻になる）。日時を選んでいる（[recordedAt] が null でない）
///   ならスイッチはオフで押せない
class _ExerciseRecordFields extends StatelessWidget {
  const _ExerciseRecordFields({
    required this.types,
    required this.type,
    required this.onTypeChanged,
    required this.contentController,
    required this.minutesController,
    required this.kcalController,
    required this.recordedAt,
    required this.onRecordedAtChanged,
    this.minutesFocusNode,
    this.kcalFocusNode,
    this.minutesError,
    this.kcalError,
    this.locked = false,
    this.originalRecordedAt,
    this.share,
    this.onShareChanged,
    this.onContentChanged,
    this.onMinutesChanged,
    this.onKcalChanged,
  });

  /// 選べる種類（exercise_type。この並び）
  final List<String> types;

  /// 選んでいる種類（exercise_type）
  final String type;
  final ValueChanged<String> onTypeChanged;

  final TextEditingController contentController;
  final TextEditingController minutesController;
  final TextEditingController kcalController;
  final FocusNode? minutesFocusNode;
  final FocusNode? kcalFocusNode;

  /// 時間・消費カロリーの検証の知らせ（欄のすぐ下）
  final String? minutesError;
  final String? kcalError;

  /// 書き込み中（入力欄を無効の見た目にする）
  final bool locked;

  /// 選んだ日時（作成の null は「今」、編集の null は元の日時）
  final DateTime? recordedAt;

  /// 編集のときの元の日時（作成では null）
  final DateTime? originalRecordedAt;
  final ValueChanged<DateTime?> onRecordedAtChanged;

  /// 「トレーナーにも送る」の値。null なら出さない
  final bool? share;
  final ValueChanged<bool>? onShareChanged;

  final ValueChanged<String>? onContentChanged;
  final ValueChanged<String>? onMinutesChanged;
  final ValueChanged<String>? onKcalChanged;

  /// 時間・消費カロリーを縦に積むか（本文 15 が 17 を超える文字の大きさ。チャットの運動のフォームと同じ）
  static bool _stackNumbers(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(15) > 17;

  @override
  Widget build(BuildContext context) {
    final share = this.share;
    final dateChosen = recordedAt != null;

    // 時間・消費カロリーは小数点の無い数字のキーボード（数字だけを受け付ける）
    final minutesField = FcTextField.number(
      label: '時間',
      unit: '分',
      decimal: false,
      controller: minutesController,
      focusNode: minutesFocusNode,
      errorText: minutesError,
      enabled: !locked,
      textInputAction: TextInputAction.next,
      onChanged: onMinutesChanged,
    );
    final kcalField = FcTextField.number(
      label: '消費カロリー',
      unit: 'kcal',
      decimal: false,
      controller: kcalController,
      focusNode: kcalFocusNode,
      errorText: kcalError,
      enabled: !locked,
      textInputAction: TextInputAction.done,
      onChanged: onKcalChanged,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          container: true,
          explicitChildNodes: true,
          label: '種類',
          child: FcSegmentedControl<String>(
            items: [
              for (final t in types)
                FcSegmentedItem<String>(value: t, label: exerciseFormLabel(t)),
            ],
            selected: type,
            onChanged: onTypeChanged,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        FcTextField(
          label: '内容',
          controller: contentController,
          enabled: !locked,
          textInputAction: TextInputAction.next,
          onChanged: onContentChanged,
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_stackNumbers(context)) ...[
          minutesField,
          const SizedBox(height: AppSpacing.lg),
          kcalField,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: minutesField),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: kcalField),
            ],
          ),
        const SizedBox(height: AppSpacing.sm),
        RecordDateTimeField(
          value: recordedAt,
          original: originalRecordedAt,
          enabled: share != true,
          onChanged: onRecordedAtChanged,
        ),
        if (share != null) ...[
          const FcSeparator(),
          TrainerShareToggle(
            value: share && !dateChosen,
            enabled: !dateChosen,
            onChanged: onShareChanged ?? (_) {},
          ),
        ],
      ],
    );
  }
}

/// 主ボタンの文言と、書き込み中の文言（編集「保存」／送る「送る」／作成「記録する」）
({String label, String loading}) _primaryLabels({
  required bool editing,
  required bool share,
}) {
  if (editing) return (label: '保存', loading: '保存しています…');
  if (share) return (label: '送る', loading: '送っています…');
  return (label: '記録する', loading: '記録しています…');
}

/// 編集のときの消費カロリーの欄の初期値。整数ならそのまま（200.0 → 「200」）、
/// 小数なら丸めずに小数のまま（150.5 → 「150.5」）
String _kcalInputText(double kcal) =>
    kcal == kcal.truncateToDouble() ? '${kcal.toInt()}' : kcal.toString();

/// 前後の空白を除き、空なら null
String? _textOrNull(String? text) {
  final trimmed = text?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// 端末の時間帯で同じ分か（日時の行は分まで出す）
bool _sameMinute(DateTime a, DateTime b) {
  final x = a.toLocal();
  final y = b.toLocal();
  return x.year == y.year &&
      x.month == y.month &&
      x.day == y.day &&
      x.hour == y.hour &&
      x.minute == y.minute;
}

// ============================================
// Previews（シートの State は Riverpod を使うので、枠と欄だけを静的に組む）
// ============================================

/// 本物のシートと同じ面・角丸（23）・暗幕で、運動のシートを画面の下に重ねて見せる
class _PreviewExerciseSheet extends StatefulWidget {
  const _PreviewExerciseSheet({
    this.type = 'strength_training',
    this.content = '',
    this.minutes = '',
    this.kcal = '',
    this.minutesError,
    this.kcalError,
    this.failure,
    this.recordedAt,
    this.share = false,
    this.editing = false,
    this.saving = false,
  });

  /// 選んでいる種類。筋トレ・有酸素以外なら、選択肢に足して出す（編集の形）
  final String type;
  final String content;
  final String minutes;
  final String kcal;
  final String? minutesError;
  final String? kcalError;
  final String? failure;
  final DateTime? recordedAt;

  /// 「トレーナーにも送る」（作成のときだけ出す）
  final bool share;
  final bool editing;
  final bool saving;

  @override
  State<_PreviewExerciseSheet> createState() => _PreviewExerciseSheetState();
}

class _PreviewExerciseSheetState extends State<_PreviewExerciseSheet> {
  late final TextEditingController _content =
      TextEditingController(text: widget.content);
  late final TextEditingController _minutes =
      TextEditingController(text: widget.minutes);
  late final TextEditingController _kcal =
      TextEditingController(text: widget.kcal);
  late String _type = widget.type;

  @override
  void dispose() {
    _content.dispose();
    _minutes.dispose();
    _kcal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final labels = _primaryLabels(editing: editing, share: widget.share);
    final now = DateTime.now();

    return Scaffold(
      body: Stack(
        children: [
          ColoredBox(
            color: Colors.black.withValues(alpha: 0.32),
            child: const SizedBox.expand(),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Material(
              color: AppColors.of(context).surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(AppRadius.card),
              ),
              child: RecordSheetFrame(
                title: editing ? '運動の記録を編集' : '運動を記録',
                primaryLabel: labels.label,
                primaryLoadingLabel: labels.loading,
                onPrimary: () {},
                saving: widget.saving,
                errorMessage: widget.failure,
                footer: editing ? RecordDeleteButton(onPressed: () {}) : null,
                child: _ExerciseRecordFields(
                  types: [
                    ...exerciseFormTypes,
                    if (!exerciseFormTypes.contains(widget.type)) widget.type,
                  ],
                  type: _type,
                  onTypeChanged: (type) => setState(() => _type = type),
                  contentController: _content,
                  minutesController: _minutes,
                  kcalController: _kcal,
                  minutesError: widget.minutesError,
                  kcalError: widget.kcalError,
                  locked: widget.saving,
                  recordedAt: widget.recordedAt,
                  // 編集の元の日時は今日の 7:30（日時を変えられる範囲の中）
                  originalRecordedAt: editing
                      ? DateTime(now.year, now.month, now.day, 7, 30)
                      : null,
                  onRecordedAtChanged: (_) {},
                  share: editing ? null : widget.share,
                  onShareChanged: (_) {},
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

@Preview(name: 'ExerciseRecordSheet - 作成')
Widget previewExerciseRecordSheet() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewExerciseSheet(),
    );

@Preview(name: 'ExerciseRecordSheet - 送る（スイッチ オン）')
Widget previewExerciseRecordSheetShare() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewExerciseSheet(
        content: 'スクワット',
        minutes: '30',
        kcal: '200',
        share: true,
      ),
    );

@Preview(name: 'ExerciseRecordSheet - 日時を選んだ（スイッチは押せない）・失敗の知らせ')
Widget previewExerciseRecordSheetPastDate() => FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewExerciseSheet(
        type: 'cardio',
        content: 'ジョギング',
        minutes: '30',
        recordedAt: DateTime.now().subtract(const Duration(days: 1)),
        failure: '記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。',
      ),
    );

@Preview(name: 'ExerciseRecordSheet - 検証の知らせ')
Widget previewExerciseRecordSheetInvalid() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewExerciseSheet(
        minutes: '0',
        kcal: '0',
        minutesError: ExerciseRecordSheet.numberErrorText,
        kcalError: ExerciseRecordSheet.numberErrorText,
      ),
    );

@Preview(name: 'ExerciseRecordSheet - 保存中')
Widget previewExerciseRecordSheetSaving() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewExerciseSheet(
        content: 'スクワット',
        minutes: '30',
        saving: true,
      ),
    );

@Preview(name: 'ExerciseRecordSheet - 編集（削除あり・ダーク）')
Widget previewExerciseRecordSheetEditDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewExerciseSheet(
        content: 'スクワット',
        minutes: '30',
        kcal: '200',
        editing: true,
      ),
    );

@Preview(name: 'ExerciseRecordSheet - 編集（筋トレ・有酸素以外の種類）')
Widget previewExerciseRecordSheetEditOtherType() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewExerciseSheet(
        type: 'walking',
        content: '駅まで歩いた',
        minutes: '40',
        kcal: '150.5',
        editing: true,
      ),
    );

@Preview(name: 'ExerciseRecordSheet - 文字 2.0（送る）')
Widget previewExerciseRecordSheetLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewExerciseSheet(
        content: 'スクワット',
        minutes: '30',
        share: true,
      ),
    );
