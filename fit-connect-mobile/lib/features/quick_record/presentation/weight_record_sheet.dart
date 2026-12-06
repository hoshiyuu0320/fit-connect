import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_date_time_field.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_sheet_frame.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/trainer_share_toggle.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/weight_records/models/weight_record_model.dart';
import 'package:fit_connect_mobile/features/weight_records/presentation/widgets/weight_format.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

// ============================================
// 体重の記録のシート（フェーズ10.2 設計 §4.3・§4.6〜§4.9）
//
// 作成 `showWeightRecordSheet(context)`:
// - 欄: 体重（kg。20〜300・小数1桁まで）・ひとこと（任意）・日時・「トレーナーにも送る」
//   （担当トレーナーが分かるときだけ）
// - 主ボタン: 「記録する」（記録の表へ直接書く）。スイッチがオンなら「送る」（タグ付きのメッセージ。
//   記録はサーバーが作る）
// - 日時とスイッチ: スイッチがオンなら日時は「今」で押せない。日時を選んでいるならスイッチは押せない
// - id: 記録の id とメッセージの id は別々（どちらも UUID v4）。同じ入力（下書き・日時）の送り直しは
//   同じ id を使う（前の試行が実は届いていたら、その行が成功として返る。二重にしない）。
//   入力を変えたら新しい id
//
// 編集 `showWeightRecordSheet(context, editing: record)`（手入力の行からだけ開く）:
// - 題名「体重の記録を編集」・主ボタン「保存」・下に「この記録を削除」。スイッチは出さない
// - 保存は service が元の行と比べて、変えた列だけを送る。日時は選び直したときだけ渡す
// - 送信待ちの行（送信待ちの値を重ねた行。フェーズ10.4）から開いたときも同じ（分かれ道は無い。
//   重ねた値を元の行として渡し、service が送信待ちの項目にまとめる）
//
// 共通:
// - 検証は、体重の欄を離れたときと主ボタンを押したとき（欄のすぐ下）。主ボタンは押せない状態にしない
// - 書き込みの失敗（拒否・端末に保存できない）は主ボタンのすぐ上（入力は残す。入力を変えたら消す）
// - 書き込み中は入力と操作を固め、シートは閉じない（枠の RecordSheetFrame。service は最長 5 秒で返る）
// - 届いた・送信待ちにしたらシートを閉じ、シートを開いたページの messenger で短いトースト
//   （届いた「記録しました」など、送信待ち「送信待ちにしました。つながったら送ります」など）
// ============================================

/// 体重の記録のシートを開く。[editing] を渡すと、その記録（手入力の行・送信待ちの行）の編集になる。
///
/// 記録・送信・保存・削除が届いたらシートを閉じ、「記録しました」「送りました」「保存しました」
/// 「削除しました」を短く出す。送信待ちにした（[RecordSubmitOutcome.queued]）ときは
/// [RecordWriteAction.queuedText]（「送信待ちにしました。つながったら送ります」など）を出す
/// （messenger はシートを開く前に、このページのものを取っておく）。
/// 閉じる・破棄では何も出さない。記録のシートがもう開いているときは開かない（[showRecordSheet]）
Future<void> showWeightRecordSheet(
  BuildContext context, {
  WeightRecord? editing,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = await showRecordSheet<
      ({RecordWriteAction action, RecordSubmitOutcome outcome})>(
    context,
    builder: (_) => WeightRecordSheet(editing: editing),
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

/// 体重の記録のシートの中身（[showWeightRecordSheet] が開く）。
///
/// 入力（下書き）はこの State が持つ。書き込みは [recordWriteServiceProvider]。
/// 書き込みが通ったら（届いた・送信待ちにした）、した操作（[RecordWriteAction]）と結果
/// （[RecordSubmitOutcome]。「トレーナーにも送る」は送れたら届いた）の組を `Navigator.pop` で返す
class WeightRecordSheet extends ConsumerStatefulWidget {
  const WeightRecordSheet({super.key, this.editing});

  /// 編集する記録（手入力の行。送信待ちの値を重ねた行も同じ）。null なら作成
  final WeightRecord? editing;

  /// 体重が読めないときの知らせ（欄のすぐ下）
  static const String weightErrorText = '20〜300 kg の数字を、小数1桁までで入れてください';

  @override
  ConsumerState<WeightRecordSheet> createState() => _WeightRecordSheetState();
}

/// 1 回の書き込みの入力（下書きと日時）。前の試行と同じなら、同じ id で送り直す
typedef _WeightAttempt = ({WeightDraft draft, DateTime? recordedAt});

class _WeightRecordSheetState extends ConsumerState<WeightRecordSheet> {
  static const _uuid = Uuid();

  late final TextEditingController _weightController;
  late final TextEditingController _noteController;
  final FocusNode _weightFocus = FocusNode();

  /// 体重の欄の初期値（編集は元の体重を小数1桁で、末尾の 0 は出さない。作成は空）
  late final String _initialWeightText;

  /// 選んだ日時。作成では null が「今」（日時を送らない）、編集では null が「変えない」
  DateTime? _recordedAt;

  /// 「トレーナーにも送る」（作成のときだけ。初期値は毎回オフ。設計 D6）
  bool _share = false;

  /// 体重の検証の知らせ（欄のすぐ下）。null なら出さない
  String? _weightError;

  /// 書き込みの失敗の知らせ（主ボタンのすぐ上）。null なら出さない
  String? _failure;

  /// 主ボタンの書き込み中（記録・送信・保存）
  bool _saving = false;

  /// 削除の書き込み中
  bool _deleting = false;

  /// 前に記録しようとした入力と、それに付けた記録の id（[_recordIdFor]）
  _WeightAttempt? _recordAttempt;
  String? _recordId;

  /// 前にトレーナーへ送ろうとした入力と、それに付けたメッセージの id（[_messageIdFor]。記録の id とは別）
  _WeightAttempt? _messageAttempt;
  String? _messageId;

  WeightRecord? get _editing => widget.editing;

  bool get _locked => _saving || _deleting;

  @override
  void initState() {
    super.initState();
    final editing = _editing;
    _initialWeightText =
        editing == null ? '' : _weightInputText(editing.weight);
    _weightController = TextEditingController(text: _initialWeightText);
    _noteController = TextEditingController(text: editing?.notes ?? '');
    _weightFocus.addListener(_onWeightFocusChanged);
  }

  @override
  void dispose() {
    _weightFocus
      ..removeListener(_onWeightFocusChanged)
      ..dispose();
    _weightController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  // ============================================
  // 入力の読み取り
  // ============================================

  /// 体重の欄の値（kg）。読めなければ null（[parseWeightKg]: 20〜300・小数1桁まで）。
  /// 編集で欄を元のまま（初期値の文字のまま）にしているときは、元の体重をそのまま使う
  /// （欄は小数1桁で出すので、触っていなければ、小数2桁の古い記録でも値を変えない）
  double? get _weightKg {
    final editing = _editing;
    final text = _weightController.text.trim();
    if (editing != null && text == _initialWeightText) return editing.weight;
    return parseWeightKg(text);
  }

  /// ひとことの値（前後の空白を除き、空なら null。[WeightDraft.note] と同じ形）
  String? get _note => _textOrNull(_noteController.text);

  /// 編集で選び直した日時。元の日時と同じ分（行に出ている日時と同じ）なら「変えない」（null）とみなす
  DateTime? get _changedRecordedAt {
    final picked = _recordedAt;
    final editing = _editing;
    if (picked == null || editing == null) return picked;
    return _sameMinute(picked, editing.recordedAt) ? null : picked;
  }

  /// 入力があるか（閉じるときに破棄の確認を出す）。「トレーナーにも送る」だけの変更は数えない。
  /// 作成: 体重かひとことが空でない、または日時を選んだ。編集: 元の値から 1 つでも変えた
  bool get _dirty {
    final editing = _editing;
    if (editing == null) {
      return _weightController.text.trim().isNotEmpty ||
          _note != null ||
          _recordedAt != null;
    }
    return _weightKg != editing.weight ||
        _note != _textOrNull(editing.notes) ||
        _changedRecordedAt != null;
  }

  /// 「トレーナーにも送る」を出すか（作成で、担当のトレーナーが分かるときだけ）
  bool _canShare(String? trainerId) => _editing == null && trainerId != null;

  // ============================================
  // 入力の変更
  // ============================================

  /// 体重の欄を検証し、欄の下の知らせを出し直す。読めれば true
  bool _validateWeight() {
    final valid = _weightKg != null;
    final error = valid ? null : WeightRecordSheet.weightErrorText;
    if (error != _weightError) setState(() => _weightError = error);
    return valid;
  }

  /// 体重の欄を離れたら検証する。何も入れずに離れただけなら、まだ知らせない（主ボタンで知らせる）
  void _onWeightFocusChanged() {
    if (_weightFocus.hasFocus || !mounted) return;
    if (_weightController.text.trim().isEmpty && _weightError == null) return;
    _validateWeight();
  }

  void _onWeightChanged(String _) {
    setState(() {
      _failure = null;
      // 知らせを出しているときは、読める値に直した時点で消す（出すのは欄を離れたときと主ボタンのとき）
      if (_weightError != null && _weightKg != null) _weightError = null;
    });
  }

  void _onNoteChanged(String _) => setState(() => _failure = null);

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
  String _recordIdFor(_WeightAttempt attempt) {
    final id = _recordId;
    if (id != null && attempt == _recordAttempt) return id;
    _recordAttempt = attempt;
    return _recordId = _uuid.v4();
  }

  /// メッセージの id（UUID v4。記録の id とは別）。考え方は [_recordIdFor] と同じ
  String _messageIdFor(_WeightAttempt attempt) {
    final id = _messageId;
    if (id != null && attempt == _messageAttempt) return id;
    _messageAttempt = attempt;
    return _messageId = _uuid.v4();
  }

  /// 書き込みが通ったら（届いた・送信待ちにした）、した操作 [action] と結果 [outcome] を返してシートを閉じる
  /// （トーストは [showWeightRecordSheet] が結果で選ぶ）
  void _closeWith(RecordWriteAction action, RecordSubmitOutcome outcome) {
    if (mounted) Navigator.of(context).pop((action: action, outcome: outcome));
  }

  /// 主ボタン: 検証して、記録する・送る・保存する。通ったら（届いた・送信待ちにした）シートを閉じる
  Future<void> _submit() async {
    if (_locked) return;
    if (!_validateWeight()) {
      _weightFocus.requestFocus();
      return;
    }

    final editing = _editing;
    final draft = WeightDraft(weightKg: _weightKg!, note: _noteController.text);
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
        outcome = await service.updateWeight(
          original: editing,
          draft: draft,
          recordedAt: _changedRecordedAt,
        );
      } else if (share) {
        // 送るときの日時はいつも「今」（送った時刻。日時の行は押せない）。
        // 送信キューに通さないので、送れたら届いた
        await service.sendToTrainer(
          messageId: _messageIdFor((draft: draft, recordedAt: null)),
          kind: RecordKind.weight,
          text: weightTagText(draft),
          tags: weightMessageTags(draft),
        );
        outcome = RecordSubmitOutcome.delivered;
      } else {
        final recordedAt = _recordedAt;
        outcome = await service.createWeight(
          id: _recordIdFor((draft: draft, recordedAt: recordedAt)),
          draft: draft,
          recordedAt: recordedAt,
        );
      }
    } catch (e) {
      debugPrint('[WeightRecordSheet] ${action.name} に失敗しました: $e');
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
      outcome =
          await service.deleteRecord(kind: RecordKind.weight, id: editing.id);
    } catch (e) {
      debugPrint('[WeightRecordSheet] delete に失敗しました: $e');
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
      title: editing == null ? '体重を記録' : '体重の記録を編集',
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
      child: _WeightRecordFields(
        weightController: _weightController,
        weightFocusNode: _weightFocus,
        noteController: _noteController,
        weightError: _weightError,
        locked: _locked,
        recordedAt: _recordedAt,
        originalRecordedAt: editing?.recordedAt,
        onRecordedAtChanged: _onRecordedAtChanged,
        share: canShare ? _share : null,
        onShareChanged: _onShareChanged,
        onWeightChanged: _onWeightChanged,
        onNoteChanged: _onNoteChanged,
      ),
    );
  }
}

/// 体重のシートの欄（体重・ひとこと・日時・「トレーナーにも送る」）。状態は持たない
/// （[WeightRecordSheet] が持つ。プレビューでもそのまま使う）。
///
/// - [locked]（書き込み中）は入力欄を `enabled: false` にする（押せなくするのは枠）
/// - [share] が null なら「トレーナーにも送る」を出さない（編集・担当トレーナーが分からないとき）。
///   オンなら日時は「今」で押せない（送った時刻になる）。日時を選んでいる（[recordedAt] が null でない）
///   ならスイッチはオフで押せない
class _WeightRecordFields extends StatelessWidget {
  const _WeightRecordFields({
    required this.weightController,
    required this.noteController,
    required this.recordedAt,
    required this.onRecordedAtChanged,
    this.weightFocusNode,
    this.weightError,
    this.locked = false,
    this.originalRecordedAt,
    this.share,
    this.onShareChanged,
    this.onWeightChanged,
    this.onNoteChanged,
  });

  final TextEditingController weightController;
  final TextEditingController noteController;
  final FocusNode? weightFocusNode;

  /// 体重の検証の知らせ（欄のすぐ下）
  final String? weightError;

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

  final ValueChanged<String>? onWeightChanged;
  final ValueChanged<String>? onNoteChanged;

  @override
  Widget build(BuildContext context) {
    final share = this.share;
    final dateChosen = recordedAt != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 小数点が打てる数字のキーボード（数字と小数点だけを受け付ける）
        FcTextField.number(
          label: '体重',
          unit: 'kg',
          controller: weightController,
          focusNode: weightFocusNode,
          errorText: weightError,
          enabled: !locked,
          textInputAction: TextInputAction.next,
          onChanged: onWeightChanged,
        ),
        const SizedBox(height: AppSpacing.lg),
        FcTextField(
          label: 'ひとこと',
          controller: noteController,
          enabled: !locked,
          textInputAction: TextInputAction.done,
          onChanged: onNoteChanged,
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

/// 編集のときの体重の欄の初期値。今の画面と同じ小数1桁（[formatKg]）で、末尾の 0 は出さない
/// （65.0 → 「65」、62.4 → 「62.4」）
String _weightInputText(double weightKg) {
  final text = formatKg(weightKg);
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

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

/// 本物のシートと同じ面・角丸（23）・暗幕で、体重のシートを画面の下に重ねて見せる
class _PreviewWeightSheet extends StatefulWidget {
  const _PreviewWeightSheet({
    this.weight = '',
    this.note = '',
    this.weightError,
    this.failure,
    this.recordedAt,
    this.share = false,
    this.editing = false,
    this.saving = false,
  });

  final String weight;
  final String note;
  final String? weightError;
  final String? failure;
  final DateTime? recordedAt;

  /// 「トレーナーにも送る」（作成のときだけ出す）
  final bool share;
  final bool editing;
  final bool saving;

  @override
  State<_PreviewWeightSheet> createState() => _PreviewWeightSheetState();
}

class _PreviewWeightSheetState extends State<_PreviewWeightSheet> {
  late final TextEditingController _weight =
      TextEditingController(text: widget.weight);
  late final TextEditingController _note =
      TextEditingController(text: widget.note);

  @override
  void dispose() {
    _weight.dispose();
    _note.dispose();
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
                title: editing ? '体重の記録を編集' : '体重を記録',
                primaryLabel: labels.label,
                primaryLoadingLabel: labels.loading,
                onPrimary: () {},
                saving: widget.saving,
                errorMessage: widget.failure,
                footer: editing ? RecordDeleteButton(onPressed: () {}) : null,
                child: _WeightRecordFields(
                  weightController: _weight,
                  noteController: _note,
                  weightError: widget.weightError,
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

@Preview(name: 'WeightRecordSheet - 作成')
Widget previewWeightRecordSheet() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewWeightSheet(),
    );

@Preview(name: 'WeightRecordSheet - 送る（スイッチ オン）')
Widget previewWeightRecordSheetShare() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewWeightSheet(weight: '62.4', note: '朝イチ', share: true),
    );

@Preview(name: 'WeightRecordSheet - 日時を選んだ（スイッチは押せない）・失敗の知らせ')
Widget previewWeightRecordSheetPastDate() => FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewWeightSheet(
        weight: '62.4',
        recordedAt: DateTime.now().subtract(const Duration(days: 1)),
        failure: '記録できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。',
      ),
    );

@Preview(name: 'WeightRecordSheet - 検証の知らせ')
Widget previewWeightRecordSheetInvalid() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewWeightSheet(
        weight: '62.45',
        weightError: WeightRecordSheet.weightErrorText,
      ),
    );

@Preview(name: 'WeightRecordSheet - 保存中')
Widget previewWeightRecordSheetSaving() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewWeightSheet(weight: '62.4', note: '朝イチ', saving: true),
    );

@Preview(name: 'WeightRecordSheet - 編集（削除あり・ダーク）')
Widget previewWeightRecordSheetEditDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewWeightSheet(weight: '62.4', note: '朝イチ', editing: true),
    );

@Preview(name: 'WeightRecordSheet - 文字 2.0（送る）')
Widget previewWeightRecordSheetLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewWeightSheet(weight: '62.4', share: true),
    );
