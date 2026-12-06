import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show StorageException;
import 'package:uuid/uuid.dart';

import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/features/auth/providers/current_user_provider.dart';
import 'package:fit_connect_mobile/features/meal_records/data/meal_estimation_api.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_estimation_result.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_record_model.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_card.dart';
import 'package:fit_connect_mobile/features/meal_records/presentation/widgets/meal_type.dart';
import 'package:fit_connect_mobile/features/meal_records/utils/meal_estimation_payload.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/meal_estimation_confirm_view.dart';
import 'package:fit_connect_mobile/features/outbox/models/outbox_item.dart';
import 'package:fit_connect_mobile/features/quick_record/data/meal_estimator.dart';
import 'package:fit_connect_mobile/features/quick_record/data/record_photo_storage.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_date_time_field.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_photo_tiles.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_sheet_frame.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/record_write_feedback.dart';
import 'package:fit_connect_mobile/features/quick_record/presentation/widgets/trainer_share_toggle.dart';
import 'package:fit_connect_mobile/features/quick_record/providers/record_write_service.dart';
import 'package:fit_connect_mobile/features/subscription/providers/ai_features_enabled_provider.dart';
import 'package:fit_connect_mobile/services/storage_service.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

// ============================================
// 食事の記録のシート（フェーズ10.2 設計 §4.4・§4.6〜§4.9、フェーズ10.4 設計 D2・§4.5・§4.6）
//
// 作成 `showMealRecordSheet(context)`:
// - 欄: 区分（朝食・昼食・夕食・間食。既定は initialMealType、無ければ今の時刻で決める）・内容（任意・複数行）・
//   写真（3 枚まで）・日時・「トレーナーにも送る」（担当トレーナーが分かるときだけ）
// - 検証: 内容か写真のどちらかが要る（主ボタンのとき、写真の欄の下に知らせる）
// - 写真:
//   - 記録する（スイッチ オフ。送信キューに通す）: シートは上げない。並んでいる写真を画面の順で service へ渡す
//     （選んだ写真はファイル〈OutboxPhotoInput.file〉。service が送信キューの写真のフォルダへコピーし、送る係が上げる）
//   - 送る（スイッチ オン。10.2 のまま）: まだ上げていない写真だけを上げる。上がったパスは写真ごとに覚え、送り直しで
//     使い回す。1 枚でも上がらなければ送らない（写真の失敗の文言。上がった分は覚えたまま）
// - AI 推定（aiFeaturesEnabledProvider が true のときだけ「AI で推定」。内容か写真があるとき押せる）:
//   推定用に写真を上げ（同じ写真は使い回す）→ 推定 → 確認（MealEstimationConfirmView。合計を直せる）。
//   確認の間は区分・内容・写真の欄を出さない（推定に使った入力を変えさせない）。日時とスイッチは変えられる。
//   「戻る」で推定をやめ、書き込みに渡していない推定用の写真を消す。
//   推定ありの記録は、写真は推定用のパスのまま（もうストレージにある写真〈OutboxPhotoInput.stored〉として渡す）、
//   推定の列（mealEstimationColumns）を書く。送るときは推定を metadata（mealEstimationMetadata）に入れる。
//   推定の失敗は「AI で推定」のすぐ下に出し、入力は残す
// - 主ボタン: 「記録する」／スイッチがオンなら「送る」。推定の確認では「この内容で記録する」／「この内容で送る」
// - id: 記録の id とメッセージの id は別々（どちらも UUID v4）。同じ入力（下書き・写真・推定・日時）の
//   送り直しは同じ id を使う。入力を変えたら新しい id
//
// 編集 `showMealRecordSheet(context, editing: record, localPhotos: …)`（手入力の行・送信待ちの行から開く）:
// - 区分・内容・写真（外す・足す）・日時を直せる。推定の値は読むだけで出す（推定し直さない）。スイッチは出さない
// - 写真はシートでは上げない。記録に入っている写真はパス、足した写真はファイルで、画面の順に service へ渡す。
//   送信待ちの行から開いたときは、まだ端末にしかない写真（localPhotos。上げる先のパス → 端末のコピー）を
//   コピーのファイルで並べ（ストレージにまだ無いので署名 URL で読まない）、ファイルのまま渡す
//   （service は同じ上げる先として扱うので、変えていなければ写真の変更にならない）
// - 保存は service が元の行と比べて、変えた列だけを送る（外した写真は届いたあとに消す）。
//   日時は選び直したときだけ渡す
// - 「この記録を削除」は確かめてから。記録の写真も届いたあとに消す
//
// 結果（service が返す）: 届いた・送信待ちにした、のどちらもシートを閉じ、シートを開いたページの messenger で
// 短いトースト（届いた「記録しました」など、送信待ち「送信待ちにしました。つながったら送ります」など）。
// 送るは、送れたら届いた。拒否・端末に書けない・写真の失敗はシートの中（入力と写真は残す）
//
// 写真の後片付け（シートが上げたが記録・送信に使わなかった写真を消す。消せなくても気にしない）:
// - シートが上げるのは、送るときと推定のときだけ。その分を、写真を外したとき・推定をやめたとき・
//   シートを閉じたとき（破棄・成功・送信待ちのあと）に消す
// - 書き込み（記録・保存・送信）に渡した写真は、その書き込みが失敗しても・送信待ちになっても消さない
//   （実は届いていて記録に入っているかもしれない・送信待ちの項目が使っている）。
//   送信キューのコピーと、送る係が上げる写真は、キューが片付ける
//
// 共通: 失敗は主ボタンのすぐ上（入力は残す。入力を変えたら消す）。書き込み・推定の間は入力と操作を固め、
// シートは閉じない（枠の RecordSheetFrame。記録・保存・削除は service が最長 5 秒で返す）
// ============================================

/// 写真を 1 枚選ぶ関数（選ばなければ null）。既定は [StorageService.showImagePickerDialog]
typedef RecordPhotoPicker = Future<File?> Function(BuildContext context);

/// シートの戻り値（した操作と、その結果。送るは届いた）。閉じる・破棄では null
typedef _MealSheetResult = ({
  RecordWriteAction action,
  RecordSubmitOutcome outcome,
});

/// 食事の記録のシートを開く。[editing] を渡すと、その記録（手入力の行・送信待ちの行）の編集になる。
///
/// [initialMealType] は作成のときの区分の初期値（breakfast・lunch・dinner・snack。無い・読めないときは
/// 今の時刻で決める）。[pickImage] は写真を選ぶ関数（テストで差し替える。省略時は
/// [StorageService.showImagePickerDialog]）。
/// [localPhotos] は、まだ端末にしかない写真（上げる先のパス → 端末のコピー。送信待ちの行から開くとき）。
/// 編集で [editing] の写真のパスがここにあれば、その写真は端末のコピーで並べる（作成では使わない）。
///
/// 記録・送信・保存・削除が通ったらシートを閉じ、短いトーストを出す（messenger はシートを開く前に、
/// このページのものを取っておく）: 届いたら「記録しました」「送りました」「保存しました」「削除しました」
/// （[RecordWriteAction.successText]）、送信待ちにしたら「送信待ちにしました。つながったら送ります」など
/// （[RecordWriteAction.queuedText]）。
/// 閉じる・破棄では何も出さない。記録のシートがもう開いているときは開かない（[showRecordSheet]）
Future<void> showMealRecordSheet(
  BuildContext context, {
  MealRecord? editing,
  String? initialMealType,
  RecordPhotoPicker? pickImage,
  Map<String, File> localPhotos = const {},
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = await showRecordSheet<_MealSheetResult>(
    context,
    builder: (_) => MealRecordSheet(
      editing: editing,
      initialMealType: initialMealType,
      pickImage: pickImage,
      localPhotos: localPhotos,
    ),
  );
  if (done == null) return;
  showRecordToast(
    messenger,
    done.outcome == RecordSubmitOutcome.queued
        ? done.action.queuedText
        : done.action.successText,
  );
}

/// 食事の記録のシートの中身（[showMealRecordSheet] が開く）。
///
/// 入力（下書き・写真・推定）はこの State が持つ。書き込みは [recordWriteServiceProvider]、写真
/// （送るとき・推定のときに上げる分）は [recordPhotoStorageProvider]、推定は [mealEstimatorProvider]。
/// 書き込みが通ったら、した操作と結果（`({RecordWriteAction action, RecordSubmitOutcome outcome})`）を
/// `Navigator.pop` で返す
class MealRecordSheet extends ConsumerStatefulWidget {
  const MealRecordSheet({
    super.key,
    this.editing,
    this.initialMealType,
    this.pickImage,
    this.localPhotos = const {},
  });

  /// 編集する記録（手入力の行・送信待ちの値を重ねた行）。null なら作成
  final MealRecord? editing;

  /// 作成のときの区分の初期値（null・読めない値なら今の時刻で決める）
  final String? initialMealType;

  /// 写真を選ぶ関数（null なら [StorageService.showImagePickerDialog]）
  final RecordPhotoPicker? pickImage;

  /// まだ端末にしかない写真（上げる先のパス → 端末のコピー。送信待ちの行から開いた編集）。
  /// [editing] の写真のパスがここにあれば、その写真は端末のコピーで並べ、保存でファイルのまま渡す
  final Map<String, File> localPhotos;

  /// 内容も写真も無いときの知らせ（写真の欄のすぐ下）
  static const String emptyErrorText = '内容か写真のどちらかを入れてください';

  /// 付けられる写真の数（チャットの送信と同じ 3 枚）
  static const int maxPhotos = StorageService.maxImagesPerMessage;

  @override
  ConsumerState<MealRecordSheet> createState() => _MealRecordSheetState();
}

/// 1 回の書き込みの入力（下書き・写真・推定・日時）。前の試行と同じなら、同じ id で送り直す
@immutable
class _MealAttempt {
  const _MealAttempt({
    required this.draft,
    required this.photos,
    required this.estimation,
    required this.totals,
    required this.recordedAt,
  });

  final MealDraft draft;

  /// 書き込みに渡す写真（画面の順。もうストレージにある写真はパス、選んだ写真はファイル。
  /// 同じパス・同じファイルのパスなら同じ写真）
  final List<OutboxPhotoInput> photos;

  /// 推定の結果（同じ推定か。推定し直したら別の試行）と、確認で直した合計
  final MealEstimationResult? estimation;
  final EstimationTotals? totals;

  final DateTime? recordedAt;

  static bool _sameTotals(EstimationTotals? a, EstimationTotals? b) {
    if (a == null || b == null) return a == b;
    return a.calories == b.calories &&
        a.proteinG == b.proteinG &&
        a.fatG == b.fatG &&
        a.carbsG == b.carbsG;
  }

  @override
  bool operator ==(Object other) =>
      other is _MealAttempt &&
      other.draft == draft &&
      listEquals(other.photos, photos) &&
      identical(other.estimation, estimation) &&
      _sameTotals(other.totals, totals) &&
      other.recordedAt == recordedAt;

  @override
  int get hashCode => Object.hash(
        draft,
        Object.hashAll(photos),
        identityHashCode(estimation),
        totals?.calories,
        totals?.proteinG,
        totals?.fatG,
        totals?.carbsG,
        recordedAt,
      );
}

class _MealRecordSheetState extends ConsumerState<MealRecordSheet> {
  static const _uuid = Uuid();

  late final TextEditingController _contentController;

  /// 写真の保存（送るとき・推定のときに上げる。閉じたあとの後片付けでも使うので、始めに取っておく）
  late final RecordPhotoStorage _storage;

  /// 写真の欄（検証の知らせが見えるところまで動かす）
  final GlobalKey _photoSectionKey = GlobalKey();

  /// 区分（meal_records.meal_type）
  late String _mealType;

  /// 並んでいる写真（画面の順。編集では記録の写真と、足した写真）
  late List<RecordPhoto> _photos;

  /// 端末のコピーで並べた、まだ端末にしかない写真 → その上げる先のパス（送信待ちの行から開いた編集。
  /// 元の写真から変えたかを比べるときに、パスに読み替える）
  final Map<File, String> _localUploadPaths = Map.identity();

  /// 選んだ日時。作成では null が「今」（日時を送らない）、編集では null が「変えない」
  DateTime? _recordedAt;

  /// 「トレーナーにも送る」（作成のときだけ。初期値は毎回オフ。設計 D6）
  bool _share = false;

  /// 内容も写真も無いときの知らせ（写真の欄のすぐ下）。null なら出さない
  String? _photoError;

  /// 書き込みの失敗の知らせ（主ボタンのすぐ上）。null なら出さない
  String? _failure;

  /// 推定の失敗の知らせ（「AI で推定」のすぐ下）。null なら出さない
  String? _estimateError;

  /// 主ボタンの書き込み中（写真を上げている間も含む）
  bool _saving = false;

  /// 削除の書き込み中
  bool _deleting = false;

  /// 推定中（推定用に写真を上げている間も含む）
  bool _estimating = false;

  /// 推定の結果と、確認で直した合計。どちらもあれば確認の段（区分・内容・写真の欄は出さない）
  MealEstimationResult? _estimation;
  EstimationTotals? _totals;

  /// 推定に使った写真（画面の順のバケット相対パス）。推定ありの記録の写真になる
  List<String> _estimatePaths = const [];

  /// 推定の実行の世代。推定をやめた・シートを閉じたら進め、前の実行が await のあとで状態を触らないようにする
  int _estimateGeneration = 0;

  /// シートが上げた写真のパス（写真ごと。送り直しで使い回す）。送るとき（`{uid}/{uuid}.jpg`）と
  /// 推定のとき（`{uid}/ai/…`）だけ上げる（記録する・保存するときは上げずに service へ渡す）
  final Map<File, String> _uploaded = Map.identity();
  final Map<File, String> _uploadedForEstimate = Map.identity();

  /// 書き込み（記録・保存・送信）に渡した、もうストレージにある写真のパス（送るときに上げた写真・推定に使った写真・
  /// 記録の写真）。その書き込みが失敗しても・送信待ちになっても、後片付けで消さない
  final Set<String> _passedToWrite = {};

  /// 前に記録しようとした入力と、それに付けた記録の id（[_recordIdFor]）
  _MealAttempt? _recordAttempt;
  String? _recordId;

  /// 前にトレーナーへ送ろうとした入力と、それに付けたメッセージの id（[_messageIdFor]。記録の id とは別）
  _MealAttempt? _messageAttempt;
  String? _messageId;

  MealRecord? get _editing => widget.editing;

  bool get _locked => _saving || _deleting || _estimating;

  /// 推定の確認の段か
  bool get _confirming => _estimation != null && _totals != null;

  @override
  void initState() {
    super.initState();
    final editing = _editing;
    _contentController = TextEditingController(text: editing?.notes ?? '');
    _mealType = editing?.mealType ?? _initialMealTypeOf(widget.initialMealType);
    // 記録の写真はパスで並べる。まだ端末にしかない写真（送信待ちの行から開いたとき）は端末のコピーで並べる
    final photos = <RecordPhoto>[];
    for (final path in editing?.images ?? const <String>[]) {
      final copy = widget.localPhotos[path];
      if (copy == null) {
        photos.add(RecordPhoto.stored(path));
      } else {
        _localUploadPaths[copy] = path;
        photos.add(RecordPhoto.file(copy));
      }
    }
    _photos = photos;
    _storage = ref.read(recordPhotoStorageProvider);
    // AI の機能が使えるかを先に読み始める（「AI で推定」を出すかが、開いてすぐ決まるように）
    if (editing == null) ref.read(aiFeaturesEnabledProvider);
  }

  @override
  void dispose() {
    // 進んでいる推定を無効にし、送るとき・推定のときに上げたが書き込みに渡していない写真を消す
    // （破棄・成功・送信待ちのあと。service へ渡した写真・送信キューのコピーには触れない）
    _estimateGeneration++;
    _deletePhotos([
      for (final path in [..._uploaded.values, ..._uploadedForEstimate.values])
        if (!_passedToWrite.contains(path)) path,
    ]);
    _contentController.dispose();
    super.dispose();
  }

  /// 作成のときの区分の初期値。区分の値として読めなければ、今の時刻で決める
  static String _initialMealTypeOf(String? requested) {
    if (requested != null &&
        mealTypeSlots.any((slot) => slot.type == requested)) {
      return requested;
    }
    return defaultMealTypeAt(DateTime.now());
  }

  // ============================================
  // 入力の読み取り
  // ============================================

  /// 内容の値（前後の空白を除き、空なら null。[MealDraft.content] と同じ形）
  String? get _content => _textOrNull(_contentController.text);

  MealDraft get _draft =>
      MealDraft(mealType: _mealType, content: _contentController.text);

  /// 内容か写真があるか（記録できる・推定できる）
  bool get _hasInput => _content != null || _photos.isNotEmpty;

  /// 編集で選び直した日時。元の日時と同じ分（行に出ている日時と同じ）なら「変えない」（null）とみなす
  DateTime? get _changedRecordedAt {
    final picked = _recordedAt;
    final editing = _editing;
    if (picked == null || editing == null) return picked;
    return _sameMinute(picked, editing.recordedAt) ? null : picked;
  }

  /// 入力があるか（閉じるときに破棄の確認を出す）。区分・「トレーナーにも送る」だけの変更は数えない。
  /// 作成: 内容・写真がある、推定した、または日時を選んだ。編集: 元の値から 1 つでも変えた
  bool get _dirty {
    final editing = _editing;
    if (editing == null) {
      return _content != null ||
          _photos.isNotEmpty ||
          _estimation != null ||
          _recordedAt != null;
    }
    // 写真は上げる先のパスの並びで比べる（端末のコピーで並べた写真はその上げる先、足した写真はパスが無いので変更）
    final photosChanged = !listEquals<String?>(
      [for (final photo in _photos) _uploadPathOf(photo)],
      editing.images ?? const <String>[],
    );
    return _mealType != editing.mealType ||
        _content != _textOrNull(editing.notes) ||
        photosChanged ||
        _changedRecordedAt != null;
  }

  /// 「トレーナーにも送る」を出すか（作成で、担当のトレーナーが分かるときだけ）
  bool _canShare(String? trainerId) => _editing == null && trainerId != null;

  // ============================================
  // 入力の変更（変えたら、前の失敗の知らせは消す）
  // ============================================

  void _onMealTypeChanged(String value) {
    setState(() {
      _mealType = value;
      _failure = null;
      _estimateError = null;
    });
  }

  void _onContentChanged(String _) {
    setState(() {
      _failure = null;
      _estimateError = null;
      if (_photoError != null && _hasInput) _photoError = null;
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

  void _onTotalsChanged(EstimationTotals totals) {
    setState(() {
      _totals = totals;
      _failure = null;
    });
  }

  /// 「追加」: 写真を 1 枚選んで足す（[MealRecordSheet.maxPhotos] 枚まで）
  Future<void> _addPhoto() async {
    if (_locked || _photos.length >= MealRecordSheet.maxPhotos) return;
    final pick = widget.pickImage ?? StorageService.showImagePickerDialog;
    final file = await pick(context);
    if (file == null ||
        !mounted ||
        _locked ||
        _confirming ||
        _photos.length >= MealRecordSheet.maxPhotos) {
      return;
    }
    setState(() {
      _photos = [..._photos, RecordPhoto.file(file)];
      _photoError = null;
      _failure = null;
      _estimateError = null;
    });
  }

  /// 写真の「×」: 並びから外す。選んだ写真なら、送るとき・推定のときに上げた分を消す
  /// （書き込みに渡した写真は残す）。記録に入っている写真は、届いたあとに消す（service へ渡す並びから外れる）。
  /// 端末のコピーで並べた送信待ちの写真は、コピーには触れない（送信キューが片付ける）
  void _removePhoto(int index) {
    if (_locked || index < 0 || index >= _photos.length) return;
    final file = _photos[index].file;
    setState(() {
      _photos = [..._photos]..removeAt(index);
      _failure = null;
      _estimateError = null;
    });
    if (file == null) return;
    _deletePhotos([
      for (final path in [
        _uploaded.remove(file),
        _uploadedForEstimate.remove(file)
      ])
        if (path != null && !_passedToWrite.contains(path)) path,
    ]);
  }

  // ============================================
  // 写真
  // ============================================

  /// 写真 [photo] の上げる先のパス（記録に入っている写真はそのパス、端末のコピーで並べた送信待ちの写真は
  /// その上げる先。足した写真は null）
  String? _uploadPathOf(RecordPhoto photo) =>
      photo.path ?? _localUploadPaths[photo.file];

  /// 並んでいる写真を、記録する・保存するときに service へ渡す写真にする（画面の順。シートは上げない）。
  /// 記録に入っている写真はパス（stored）、選んだ写真と、端末のコピーで並べた送信待ちの写真はファイル（file）
  List<OutboxPhotoInput> get _photoInputs => [
        for (final photo in _photos)
          if (photo.file case final file?)
            OutboxPhotoInput.file(file)
          else if (photo.path case final path?)
            OutboxPhotoInput.stored(path),
      ];

  /// 送るときの写真を、画面の順のバケット相対パスにする。記録に入っている写真はそのまま、選んだ写真は
  /// まだ上げていない分だけ上げる（上がったパスは写真ごとに覚え、送り直しで使い回す）。
  /// 1 枚でも上がらなければ null（上がった分は覚えたまま）
  Future<List<String>?> _uploadPhotos() async {
    final pending = [
      for (final photo in _photos)
        if (photo.file case final file? when !_uploaded.containsKey(file)) file,
    ];
    if (pending.isNotEmpty) {
      final results = await Future.wait(pending.map(_uploadQuietly));
      for (var i = 0; i < pending.length; i++) {
        final path = results[i];
        if (path == null) continue;
        if (mounted) {
          _uploaded[pending[i]] = path;
        } else {
          // 上げている間にシートが閉じた（後片付けは済んでいる）ので、使わない写真として消す
          _deletePhotos([path]);
        }
      }
    }
    final paths = [
      for (final photo in _photos) photo.path ?? _uploaded[photo.file],
    ];
    return paths.contains(null) ? null : paths.cast<String>();
  }

  /// 推定用に写真を上げ、画面の順のバケット相対パスを返す（もう上げた写真は使い回す）。
  /// 1 枚でも上がらなければ null（上がった分は覚えたまま）。上げている間に推定をやめた・シートを閉じたら、
  /// 今上がった分を消して null
  Future<List<String>?> _uploadPhotosForEstimate(int generation) async {
    final files = [
      for (final photo in _photos)
        if (photo.file case final file?) file,
    ];
    final pending = [
      for (final file in files)
        if (!_uploadedForEstimate.containsKey(file)) file,
    ];
    if (pending.isNotEmpty) {
      final results = await Future.wait(pending.map(_uploadForEstimateQuietly));
      final stale = !mounted || generation != _estimateGeneration;
      for (var i = 0; i < pending.length; i++) {
        final path = results[i];
        if (path == null) continue;
        if (stale) {
          _deletePhotos([path]);
        } else {
          _uploadedForEstimate[pending[i]] = path;
        }
      }
      if (stale) return null;
    }
    final paths = [for (final file in files) _uploadedForEstimate[file]];
    return paths.contains(null) ? null : paths.cast<String>();
  }

  /// 上げ終えた写真のパス [paths] を、保存の service へ渡す写真にする（もうストレージにある写真）
  static List<OutboxPhotoInput> _storedPhotoInputs(List<String> paths) =>
      [for (final path in paths) OutboxPhotoInput.stored(path)];

  /// [photos] のうち、もうストレージにある写真のパス
  static List<String> _storedPathsOf(List<OutboxPhotoInput> photos) => [
        for (final photo in photos)
          if (photo case OutboxStoredPhotoInput(:final path)) path,
      ];

  Future<String?> _uploadQuietly(File file) async {
    try {
      return await _storage.upload(file);
    } catch (e) {
      debugPrint('[MealRecordSheet] 写真を上げられませんでした: $e');
      return null;
    }
  }

  Future<String?> _uploadForEstimateQuietly(File file) async {
    try {
      return await _storage.uploadForEstimate(file);
    } catch (e) {
      debugPrint('[MealRecordSheet] 推定用の写真を上げられませんでした: $e');
      return null;
    }
  }

  /// 使わなくなった写真 [paths] を消す（待たない。消せなくても気にしない）
  void _deletePhotos(List<String> paths) {
    for (final path in paths) {
      unawaited(_deleteQuietly(path));
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      await _storage.delete(path);
    } catch (e) {
      debugPrint('[MealRecordSheet] 写真 $path を消せませんでした: $e');
    }
  }

  // ============================================
  // AI 推定
  // ============================================

  /// 「AI で推定」: 推定用に写真を上げて推定し、確認の段へ進む。失敗はボタンのすぐ下に出す
  Future<void> _estimate() async {
    if (_locked || _editing != null || _confirming || !_hasInput) return;
    final generation = ++_estimateGeneration;
    final draft = _draft;
    final estimator = ref.read(mealEstimatorProvider);
    setState(() {
      _estimating = true;
      _estimateError = null;
      _failure = null;
      _photoError = null;
    });

    final paths = await _uploadPhotosForEstimate(generation);
    if (!mounted || generation != _estimateGeneration) return;
    if (paths == null) {
      // 写真を黙って落として推定しない（上がった分は、もう一度押したときに使い回す）
      setState(() {
        _estimating = false;
        _estimateError = mealEstimationErrorText(
          MealEstimationException(
            MealEstimationErrorCode.network,
            '推定用の写真を上げられませんでした',
          ),
        );
      });
      return;
    }

    try {
      final result = await estimator.estimate(
        mealType: draft.mealType,
        content: draft.content ?? '',
        imagePaths: paths,
      );
      if (!mounted || generation != _estimateGeneration) return;
      setState(() {
        _estimating = false;
        _estimation = result;
        _totals = result.totals;
        _estimatePaths = paths;
      });
    } catch (e) {
      debugPrint('[MealRecordSheet] 推定できませんでした: $e');
      if (!mounted || generation != _estimateGeneration) return;
      setState(() {
        _estimating = false;
        _estimateError = mealEstimationErrorText(e);
      });
    }
  }

  /// 確認の「戻る」: 推定をやめて入力に戻る。書き込みに渡していない推定用の写真を消す
  void _cancelEstimate() {
    if (_locked) return;
    _estimateGeneration++;
    final unused = [
      for (final path in _uploadedForEstimate.values)
        if (!_passedToWrite.contains(path)) path,
    ];
    _uploadedForEstimate.clear();
    setState(() {
      _estimation = null;
      _totals = null;
      _estimatePaths = const [];
      _failure = null;
    });
    _deletePhotos(unused);
  }

  // ============================================
  // 書き込み
  // ============================================

  /// 記録の id（UUID v4）。前に記録しようとした入力と同じなら同じ id を返す
  /// （前の試行が実は届いていたら、送り直しはその行を返す）。入力が変わっていたら新しい id
  String _recordIdFor(_MealAttempt attempt) {
    final id = _recordId;
    if (id != null && attempt == _recordAttempt) return id;
    _recordAttempt = attempt;
    return _recordId = _uuid.v4();
  }

  /// メッセージの id（UUID v4。記録の id とは別）。考え方は [_recordIdFor] と同じ
  String _messageIdFor(_MealAttempt attempt) {
    final id = _messageId;
    if (id != null && attempt == _messageAttempt) return id;
    _messageAttempt = attempt;
    return _messageId = _uuid.v4();
  }

  /// 内容も写真も無いときの知らせを、写真の欄の下に出す（欄が見えるところまで動かす）
  void _showPhotoError() {
    setState(() {
      _photoError = MealRecordSheet.emptyErrorText;
      _estimateError = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _revealPhotoSection());
  }

  Future<void> _revealPhotoSection() async {
    if (!mounted) return;
    final duration =
        AppMotion.reduceOf(context) ? Duration.zero : AppMotion.select;
    for (final policy in const [
      ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ]) {
      final section = _photoSectionKey.currentContext;
      if (!mounted || section == null) return;
      await Scrollable.ensureVisible(
        section,
        duration: duration,
        alignmentPolicy: policy,
      );
    }
  }

  /// 主ボタン: 検証して、記録する・保存する・送る。通ったらシートを閉じ、した操作と結果を返す。
  ///
  /// - 記録する・保存する（送信キューに通す）: 写真は上げずに、並んでいる写真を service へ渡す（[_photoInputs]）。
  ///   推定ありは、推定に使った写真のパスのまま渡す。service は届いた・送信待ちを返す
  /// - 送る（「トレーナーにも送る」がオン。10.2 のまま）: 推定ありは推定に使った写真のパス、ほかは
  ///   まだ上げていない写真を上げてから送る。送れたら届いた
  ///
  /// 失敗は主ボタンのすぐ上に出し、入力と写真を残す（記録する・保存するは [_writeFailureText]）
  Future<void> _submit() async {
    if (_locked) return;
    final estimation = _estimation;
    final totals = _totals;
    // 推定の確認の段なら、直した合計で記録する推定
    final estimate = estimation != null && totals != null
        ? MealEstimationResult(
            foods: estimation.foods,
            totals: totals,
            appName: estimation.appName,
          )
        : null;
    if (estimate == null && !_hasInput) {
      _showPhotoError();
      return;
    }

    final editing = _editing;
    final draft = _draft;
    final share = _canShare(ref.read(currentTrainerIdProvider)) && _share;
    final action = editing != null
        ? RecordWriteAction.update
        : (share ? RecordWriteAction.send : RecordWriteAction.create);
    final service = ref.read(recordWriteServiceProvider);
    // 推定の経路（ai_source・metadata の source）は、推定に使った写真があれば photo、無ければ text
    final source = mealEstimationSource(hasImages: _estimatePaths.isNotEmpty);

    setState(() {
      _saving = true;
      _failure = null;
      _estimateError = null;
      _photoError = null;
    });

    final RecordSubmitOutcome outcome;
    if (share) {
      // 推定ありは、推定に使った写真のパスのまま（上げ直さない）。ほかは、まだ上げていない写真を上げる
      final imagePaths =
          estimate != null ? _estimatePaths : await _uploadPhotos();
      if (!mounted) return;
      if (imagePaths == null) {
        _showFailure(recordPhotoFailureText(action));
        return;
      }
      // 送信に渡した写真は、この送信が失敗しても消さない（実は届いているかもしれない）
      _passedToWrite.addAll(imagePaths);
      try {
        // 送るときの日時はいつも「今」（送った時刻。日時の行は押せない）
        await service.sendToTrainer(
          messageId: _messageIdFor(_MealAttempt(
            draft: draft,
            photos: _storedPhotoInputs(imagePaths),
            estimation: estimation,
            totals: totals,
            recordedAt: null,
          )),
          kind: RecordKind.meal,
          text: mealTagText(draft),
          tags: mealMessageTags(draft),
          imagePaths: imagePaths,
          metadata: estimate == null
              ? null
              : mealEstimationMetadata(estimate, source: source),
        );
      } catch (e) {
        debugPrint('[MealRecordSheet] ${action.name} に失敗しました: $e');
        if (mounted) _showFailure(recordWriteFailureText(e, action: action));
        return;
      }
      outcome = RecordSubmitOutcome.delivered;
    } else {
      // 写真は上げずに渡す（service が送信キューの写真のフォルダへコピーし、送る係が上げる）。
      // 推定ありは、推定に使った写真のパスのまま
      final photos =
          estimate != null ? _storedPhotoInputs(_estimatePaths) : _photoInputs;
      // 渡した、もうストレージにある写真（推定に使った写真など）は、この書き込みが失敗しても・
      // 送信待ちになっても消さない（実は届いている・送信待ちの項目が使っているかもしれない）
      _passedToWrite.addAll(_storedPathsOf(photos));
      try {
        if (editing != null) {
          outcome = await service.updateMeal(
            original: editing,
            draft: draft,
            photos: photos,
            recordedAt: _changedRecordedAt,
          );
        } else {
          final recordedAt = _recordedAt;
          outcome = await service.createMeal(
            id: _recordIdFor(_MealAttempt(
              draft: draft,
              photos: photos,
              estimation: estimation,
              totals: totals,
              recordedAt: recordedAt,
            )),
            draft: draft,
            photos: photos,
            estimateColumns: estimate == null
                ? null
                : mealEstimationColumns(estimate, source: source),
            recordedAt: recordedAt,
          );
        }
      } catch (e) {
        debugPrint('[MealRecordSheet] ${action.name} に失敗しました: $e');
        if (mounted) _showFailure(_writeFailureText(e, action));
        return;
      }
    }
    if (mounted) Navigator.of(context).pop((action: action, outcome: outcome));
  }

  /// 主ボタンの書き込みの失敗 [text] を、主ボタンのすぐ上に出す（書き込み中を解く。入力と写真は残す）
  void _showFailure(String text) {
    setState(() {
      _saving = false;
      _failure = text;
    });
  }

  /// 記録する・保存する（送信キューに通す）の失敗 [error] の文言。写真が原因の失敗（送る係の 1 回目で、
  /// ストレージに拒まれた [StorageException]・送信キューの写真のコピーが無い [FileSystemException]）は
  /// 写真の文言（[recordPhotoFailureText]）、ほか（拒否・端末に書けない・そのほか）は [recordWriteFailureText]
  static String _writeFailureText(Object error, RecordWriteAction action) =>
      error is StorageException || error is FileSystemException
          ? recordPhotoFailureText(action)
          : recordWriteFailureText(error, action: action);

  /// 「この記録を削除」: 確かめてから消す。記録の写真（上げる先のパス）は、届いたあとに消す（service へ渡す）。
  /// 通ったらシートを閉じ、結果（届いた・送信待ち）を返す。失敗は主ボタンのすぐ上に出す
  Future<void> _delete() async {
    final editing = _editing;
    if (editing == null || _locked) return;
    final confirmed = await showRecordConfirmDialog(
      context,
      title: 'この記録を削除しますか？',
      confirmLabel: '削除する',
    );
    if (!confirmed || !mounted || _locked) return;

    const action = RecordWriteAction.delete;
    final service = ref.read(recordWriteServiceProvider);
    setState(() {
      _deleting = true;
      _failure = null;
    });
    final RecordSubmitOutcome outcome;
    try {
      outcome = await service.deleteRecord(
        kind: RecordKind.meal,
        id: editing.id,
        imagePaths: [...?editing.images],
      );
    } catch (e) {
      debugPrint('[MealRecordSheet] delete に失敗しました: $e');
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _failure = recordWriteFailureText(e, action: action);
      });
      return;
    }
    if (mounted) Navigator.of(context).pop((action: action, outcome: outcome));
  }

  @override
  Widget build(BuildContext context) {
    final editing = _editing;
    final canShare = _canShare(ref.watch(currentTrainerIdProvider));
    final aiEnabled = editing == null &&
        (ref.watch(aiFeaturesEnabledProvider).valueOrNull ?? false);
    final estimation = _estimation;
    final totals = _totals;
    final labels = _primaryLabels(
      editing: editing != null,
      share: canShare && _share,
      estimated: estimation != null && totals != null,
    );

    return RecordSheetFrame(
      title: editing == null ? '食事を記録' : '食事の記録を編集',
      primaryLabel: labels.label,
      primaryLoadingLabel: labels.loading,
      onPrimary: _submit,
      saving: _saving,
      busy: _deleting || _estimating,
      dirty: _dirty,
      errorMessage: _failure,
      footer: editing == null
          ? null
          : RecordDeleteButton(
              onPressed: _saving ? null : _delete,
              loading: _deleting,
            ),
      child: _MealRecordFields(
        mealType: _mealType,
        onMealTypeChanged: _onMealTypeChanged,
        contentController: _contentController,
        onContentChanged: _onContentChanged,
        photos: _photos,
        onRemovePhoto: _removePhoto,
        onAddPhoto: _addPhoto,
        photoError: _photoError,
        photoSectionKey: _photoSectionKey,
        locked: _locked,
        savedEstimate: editing,
        showEstimate: aiEnabled,
        estimating: _estimating,
        onEstimate: _hasInput ? _estimate : null,
        estimateError: _estimateError,
        confirmation: estimation == null || totals == null
            ? null
            : MealEstimationConfirmView(
                estimation: estimation,
                totals: totals,
                onTotalsChanged: _onTotalsChanged,
                onBack: _cancelEstimate,
                onSend: _submit,
                isSending: _saving,
                imageValues: _estimatePaths,
                showSendButton: false,
              ),
        recordedAt: _recordedAt,
        originalRecordedAt: editing?.recordedAt,
        onRecordedAtChanged: _onRecordedAtChanged,
        share: canShare ? _share : null,
        onShareChanged: _onShareChanged,
      ),
    );
  }
}

/// 食事のシートの欄（区分・内容・写真・推定・日時・「トレーナーにも送る」）。状態は持たない
/// （[MealRecordSheet] が持つ。プレビューでもそのまま使う）。
///
/// - [confirmation]（推定の確認）があれば、区分・内容・写真・推定の入口の代わりに出す
/// - [savedEstimate]（編集の元の行）に推定の値があれば、写真の下に読むだけで出す
/// - [showEstimate] なら写真の下に「AI で推定」（[onEstimate] が null なら押せない）と、推定の失敗
/// - [locked]（書き込み中）は内容の欄を `enabled: false` にする（押せなくするのは枠）
/// - [share] が null なら「トレーナーにも送る」を出さない。オンなら日時は「今」で押せない。
///   日時を選んでいるならスイッチはオフで押せない
class _MealRecordFields extends StatelessWidget {
  const _MealRecordFields({
    required this.mealType,
    required this.onMealTypeChanged,
    required this.contentController,
    required this.photos,
    required this.recordedAt,
    required this.onRecordedAtChanged,
    this.onContentChanged,
    this.onRemovePhoto,
    this.onAddPhoto,
    this.photoError,
    this.photoSectionKey,
    this.locked = false,
    this.savedEstimate,
    this.showEstimate = false,
    this.estimating = false,
    this.onEstimate,
    this.estimateError,
    this.confirmation,
    this.originalRecordedAt,
    this.share,
    this.onShareChanged,
  });

  final String mealType;
  final ValueChanged<String> onMealTypeChanged;

  final TextEditingController contentController;
  final ValueChanged<String>? onContentChanged;

  final List<RecordPhoto> photos;
  final ValueChanged<int>? onRemovePhoto;
  final VoidCallback? onAddPhoto;

  /// 内容も写真も無いときの知らせ（写真の欄のすぐ下）
  final String? photoError;
  final Key? photoSectionKey;

  /// 書き込み中（入力欄を無効の見た目にする）
  final bool locked;

  /// 編集の元の行（推定の値があれば読むだけで出す）。作成では null
  final MealRecord? savedEstimate;

  /// 「AI で推定」を出すか（作成で、AI の機能が使えるとき）
  final bool showEstimate;
  final bool estimating;
  final VoidCallback? onEstimate;

  /// 推定の失敗の知らせ（「AI で推定」のすぐ下）
  final String? estimateError;

  /// 推定の確認（[MealEstimationConfirmView]）。null なら入力の段
  final Widget? confirmation;

  /// 選んだ日時（作成の null は「今」、編集の null は元の日時）
  final DateTime? recordedAt;

  /// 編集のときの元の日時（作成では null）
  final DateTime? originalRecordedAt;
  final ValueChanged<DateTime?> onRecordedAtChanged;

  /// 「トレーナーにも送る」の値。null なら出さない
  final bool? share;
  final ValueChanged<bool>? onShareChanged;

  @override
  Widget build(BuildContext context) {
    final share = this.share;
    final dateChosen = recordedAt != null;
    final confirmation = this.confirmation;
    final savedEstimate = this.savedEstimate;
    final estimateError = this.estimateError;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (confirmation != null)
          confirmation
        else ...[
          FcSegmentedControl<String>(
            items: [
              for (final slot in mealTypeSlots)
                FcSegmentedItem(value: slot.type, label: slot.label),
            ],
            selected: mealType,
            onChanged: onMealTypeChanged,
          ),
          const SizedBox(height: AppSpacing.lg),
          FcTextField(
            label: '内容',
            controller: contentController,
            minLines: 3,
            maxLines: 5,
            enabled: !locked,
            onChanged: onContentChanged,
          ),
          const SizedBox(height: AppSpacing.lg),
          _PhotoSection(
            key: photoSectionKey,
            photos: photos,
            onRemove: onRemovePhoto,
            onAdd: onAddPhoto,
            error: photoError,
          ),
          if (savedEstimate != null &&
              mealEstimateLabel(savedEstimate) != null) ...[
            const SizedBox(height: AppSpacing.lg),
            _SavedEstimate(record: savedEstimate),
          ],
          if (showEstimate) ...[
            const SizedBox(height: AppSpacing.lg),
            FcButton.pill(
              label: 'AI で推定',
              icon: LucideIcons.calculator,
              iconPosition: FcIconPosition.start,
              quiet: true,
              expand: true,
              loading: estimating,
              loadingLabel: '推定しています…',
              onPressed: onEstimate,
            ),
            if (estimateError != null) ...[
              const SizedBox(height: AppSpacing.sm),
              FcInlineNotice.error(message: estimateError),
            ],
          ],
        ],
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

/// 写真の欄（見出し「写真」・写真の並びと「追加」・内容も写真も無いときの知らせ）
class _PhotoSection extends StatelessWidget {
  const _PhotoSection({
    super.key,
    required this.photos,
    this.onRemove,
    this.onAdd,
    this.error,
  });

  final List<RecordPhoto> photos;
  final ValueChanged<int>? onRemove;
  final VoidCallback? onAdd;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final error = this.error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 見出しは入力欄（FcTextField）の見出しと同じ見た目
        Text(
          '写真',
          style: AppTextStyles.actionLabel(context).copyWith(
            fontWeight: FontWeight.w400,
            height: 1.5,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: RecordPhotoTiles(
            photos: photos,
            onRemove: onRemove,
            onAdd: onAdd,
            maxCount: MealRecordSheet.maxPhotos,
          ),
        ),
        if (error != null) _FieldError(message: error),
      ],
    );
  }
}

/// 欄のすぐ下の検証の知らせ（入力欄 FcTextField の errorText と同じ見た目: error の色の文字と alert のアイコン）
class _FieldError extends StatelessWidget {
  const _FieldError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      // 入力欄の errorText と同じ上の余白・アイコンの大きさ・間隔
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Row(
          children: [
            ExcludeSemantics(
              child:
                  Icon(LucideIcons.alertCircle, size: 15, color: colors.error),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                message,
                style: AppTextStyles.supplement(context)
                    .copyWith(color: colors.error),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 編集のときの推定の値（読むだけ）。カードと同じ書き方（「推定 640 kcal · たんぱく質 38 g …」）と、
/// 推定した食品の一覧
class _SavedEstimate extends StatelessWidget {
  const _SavedEstimate({required this.record});

  final MealRecord record;

  @override
  Widget build(BuildContext context) {
    final label = mealEstimateLabel(record);
    if (label == null) return const SizedBox.shrink();
    final foods = record.aiFoods ?? const <EstimatedFood>[];
    return FcInfoBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: AppTextStyles.supplement(context).copyWith(
              fontFeatures: AppTextStyles.tabularFigures,
            ),
          ),
          if (foods.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            for (final food in foods)
              Text(
                '・${food.name}（${food.calories.toStringAsFixed(0)} kcal）',
                style: AppTextStyles.supplement(context),
              ),
          ],
        ],
      ),
    );
  }
}

/// 主ボタンの文言と、書き込み中の文言（編集「保存」／送る「送る」／作成「記録する」。
/// 推定の確認では「この内容で送る」「この内容で記録する」）
({String label, String loading}) _primaryLabels({
  required bool editing,
  required bool share,
  required bool estimated,
}) {
  if (editing) return (label: '保存', loading: '保存しています…');
  if (share) {
    return (label: estimated ? 'この内容で送る' : '送る', loading: '送っています…');
  }
  return (label: estimated ? 'この内容で記録する' : '記録する', loading: '記録しています…');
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
// Previews（シートの State は Riverpod を使うので、枠と欄だけを静的に組む。写真は代替面になる）
// ============================================

/// プレビューの推定（食品 3 つ）
const _previewEstimation = MealEstimationResult(
  foods: [
    EstimatedFood(
        name: '鶏むね肉のグリル', calories: 320, proteinG: 30, fatG: 10, carbsG: 4),
    EstimatedFood(name: 'ごはん', calories: 280, proteinG: 4, fatG: 1, carbsG: 62),
    EstimatedFood(name: 'サラダ', calories: 40, proteinG: 2, fatG: 3, carbsG: 5),
  ],
  totals: EstimationTotals(calories: 640, proteinG: 38, fatG: 18, carbsG: 82),
);

/// 本物のシートと同じ面・角丸（23）・暗幕で、食事のシートを画面の下に重ねて見せる
class _PreviewMealSheet extends StatefulWidget {
  const _PreviewMealSheet({
    this.content = '',
    this.photoCount = 0,
    this.photoError,
    this.failure,
    this.estimateError,
    this.aiEnabled = true,
    this.estimating = false,
    this.confirming = false,
    this.share = false,
    this.editing = false,
    this.saving = false,
  });

  final String content;

  /// 選んだ写真の数（作成）。編集では記録の写真 1 枚
  final int photoCount;
  final String? photoError;
  final String? failure;
  final String? estimateError;
  final bool aiEnabled;
  final bool estimating;

  /// 推定の確認の段
  final bool confirming;

  /// 「トレーナーにも送る」（作成のときだけ出す）
  final bool share;
  final bool editing;
  final bool saving;

  @override
  State<_PreviewMealSheet> createState() => _PreviewMealSheetState();
}

class _PreviewMealSheetState extends State<_PreviewMealSheet> {
  late final TextEditingController _content =
      TextEditingController(text: widget.content);

  @override
  void dispose() {
    _content.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.editing;
    final labels = _primaryLabels(
      editing: editing,
      share: widget.share,
      estimated: widget.confirming,
    );
    final now = DateTime.now();
    // 編集の元の行（今日の 12:30・推定の値あり・写真 1 枚）
    final record = MealRecord(
      id: 'preview-meal',
      clientId: 'client-1',
      mealType: 'lunch',
      notes: widget.content,
      images: const ['preview/photo-1.jpg'],
      calories: 640,
      proteinG: 38,
      fatG: 18,
      carbsG: 82,
      estimatedByAi: true,
      aiFoods: _previewEstimation.foods,
      aiSource: 'photo',
      recordedAt: DateTime(now.year, now.month, now.day, 12, 30),
      source: 'manual',
      createdAt: now,
      updatedAt: now,
    );
    final photos = editing
        ? [for (final path in record.images!) RecordPhoto.stored(path)]
        : [
            for (var i = 1; i <= widget.photoCount; i++)
              RecordPhoto.file(File('preview/photo-$i.jpg')),
          ];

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
                title: editing ? '食事の記録を編集' : '食事を記録',
                primaryLabel: labels.label,
                primaryLoadingLabel: labels.loading,
                onPrimary: () {},
                saving: widget.saving,
                busy: widget.estimating,
                errorMessage: widget.failure,
                footer: editing ? RecordDeleteButton(onPressed: () {}) : null,
                child: _MealRecordFields(
                  mealType: editing ? record.mealType : 'lunch',
                  onMealTypeChanged: (_) {},
                  contentController: _content,
                  photos: photos,
                  onRemovePhoto: (_) {},
                  onAddPhoto: () {},
                  photoError: widget.photoError,
                  locked: widget.saving || widget.estimating,
                  savedEstimate: editing ? record : null,
                  showEstimate: widget.aiEnabled && !editing,
                  estimating: widget.estimating,
                  onEstimate: widget.content.isNotEmpty || photos.isNotEmpty
                      ? () {}
                      : null,
                  estimateError: widget.estimateError,
                  confirmation: widget.confirming
                      ? MealEstimationConfirmView(
                          estimation: _previewEstimation,
                          totals: _previewEstimation.totals,
                          onTotalsChanged: (_) {},
                          onBack: () {},
                          onSend: () {},
                          isSending: widget.saving,
                          showSendButton: false,
                        )
                      : null,
                  recordedAt: null,
                  originalRecordedAt: editing ? record.recordedAt : null,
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

@Preview(name: 'MealRecordSheet - 作成')
Widget previewMealRecordSheet() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewMealSheet(),
    );

@Preview(name: 'MealRecordSheet - AI の推定が使えないとき')
Widget previewMealRecordSheetWithoutAi() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewMealSheet(content: '鶏むね肉のグリル定食', aiEnabled: false),
    );

@Preview(name: 'MealRecordSheet - 写真 2 枚・送る（スイッチ オン）')
Widget previewMealRecordSheetShare() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewMealSheet(
        content: '鶏むね肉のグリル定食',
        photoCount: 2,
        share: true,
      ),
    );

@Preview(name: 'MealRecordSheet - 検証の知らせ（内容も写真も無い）')
Widget previewMealRecordSheetEmptyError() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewMealSheet(photoError: MealRecordSheet.emptyErrorText),
    );

@Preview(name: 'MealRecordSheet - 推定しています')
Widget previewMealRecordSheetEstimating() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewMealSheet(
        content: '鶏むね肉のグリル定食',
        photoCount: 1,
        estimating: true,
      ),
    );

@Preview(name: 'MealRecordSheet - 推定の失敗・写真の失敗')
Widget previewMealRecordSheetEstimateError() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewMealSheet(
        content: '鶏むね肉のグリル定食',
        photoCount: 1,
        estimateError: '通信エラーが発生しました',
        failure: recordPhotoFailedText,
      ),
    );

@Preview(name: 'MealRecordSheet - 推定の確認（この内容で記録する）')
Widget previewMealRecordSheetConfirm() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewMealSheet(content: '鶏むね肉のグリル定食', confirming: true),
    );

@Preview(name: 'MealRecordSheet - 推定の確認・送っています（ダーク）')
Widget previewMealRecordSheetConfirmSendingDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewMealSheet(
        content: '鶏むね肉のグリル定食',
        confirming: true,
        share: true,
        saving: true,
      ),
    );

@Preview(name: 'MealRecordSheet - 記録しています')
Widget previewMealRecordSheetSaving() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewMealSheet(
        content: '鶏むね肉のグリル定食',
        photoCount: 2,
        saving: true,
      ),
    );

@Preview(name: 'MealRecordSheet - 編集（推定の値・削除あり・ダーク）')
Widget previewMealRecordSheetEditDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewMealSheet(content: '鶏むね肉のグリル定食', editing: true),
    );

@Preview(name: 'MealRecordSheet - 文字 2.0（写真・検証の知らせ）')
Widget previewMealRecordSheetLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewMealSheet(
        photoCount: 1,
        photoError: MealRecordSheet.emptyErrorText,
      ),
    );
