import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widget_previews.dart';
import 'package:fit_connect_mobile/core/theme/app_colors.dart';
import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/core/theme/app_text_styles.dart';
import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/form_card.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/tag_suggestion_list.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/reply_preview.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/quick_action_bar.dart';
import 'package:fit_connect_mobile/features/messages/presentation/widgets/structured_tag_form.dart';
import 'package:fit_connect_mobile/features/meal_records/models/meal_estimation_result.dart';
import 'package:fit_connect_mobile/services/storage_service.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:uuid/uuid.dart';

/// [ChatInput.onSend] の型。
///
/// - imageUrls: message-photos のバケット相対パス
///   （DB カラム `messages.image_urls` に合わせた引数名。表示時に署名URLへ解決する）
/// - messageId: 端末で決めたメッセージの id（UUID v4）。送れなかった下書きを変えずに送り直すあいだは
///   同じ値になる（前の試行が実はサーバーに届いていても、二重に登録しない）。編集の保存では使わない
///
/// 送れなかったときは例外を投げること。入力エリアが下書きを残して知らせる（呼び出し側では知らせない）
typedef ChatSendCallback = Future<void> Function(
  String text,
  List<String>? imageUrls,
  String? replyToMessageId,
  Map<String, dynamic>? metadata,
  String messageId,
);

/// メッセージの入力エリア（正本 `message-screens.js` の `Composer` / `InputRow` / `ComposerTags`）。
///
/// 3 つの見え方がある（どれも背景の上に直接置く。区切り線・塗りは持たない）:
/// - 会話: クイック操作（体重 / 食事 / 運動）＋入力行
/// - `#` 入力中: 「タグの候補」のカード＋（返信バナー）＋入力行（クイック操作は隠す）
/// - 記録フォーム: フォームのカード＋入力行（入力行は残す。「入力欄に入れる」で入る先を見せる）
///
/// 入力行 = 写真を添付（丸 44）＋テキスト欄（surface・角丸 22・最小高さ 44）＋送信（丸 44・actionFill）。
/// 全体は [SingleChildScrollView] で包み、親が高さを制限したとき（キーボード表示中にフォームを開いた
/// ときなど）はフォームの側がスクロールして、入力行は常に下に見える。
///
/// 送信（写真のアップロード〜メッセージの登録）の間は、送信ボタンを処理中の表示にして重ねて送らせず、
/// 下書き（本文・写真・返信先）を変える操作も止める（キーボードは閉じない）。
/// 送れなかったら下書きをすべて残し、入力行のすぐ上に知らせ（[FcInlineNotice.error]・×で閉じられる）を出す。
/// 同じ下書きのまま送り直すと同じメッセージの id・上がった写真をそのまま使う。送れたら空にする。
class ChatInput extends StatefulWidget {
  /// メッセージ送信コールバック（[ChatSendCallback]。送れなかったら例外を投げる）
  final ChatSendCallback onSend;
  final String? userId;
  final String? replyToMessageId;
  final String? replyToContent;

  /// 返信先を書いた人の呼び名（トレーナーの名前。自分のメッセージなら「自分」）。
  /// 返信バナーの「{名前}に返信」に使う。null なら「返信先」
  final String? replyToSenderName;
  final VoidCallback? onCancelReply;
  final String? editingMessageId;
  final String? editingMessageContent;
  final VoidCallback? onCancelEdit;

  /// 外部から流し込む定型文（セッションの「変更を相談」など）。
  /// 編集モードと同時に渡された場合は編集モードを優先する
  final String? initialDraft;

  /// 定型文を入力欄へ反映し終えたタイミングで呼ばれる。
  /// 呼び出し側はここで draft を破棄し、再ビルドでの再注入を防ぐ
  final VoidCallback? onDraftConsumed;

  /// 写真を 1 枚選ぶ（省略時は [StorageService.showImagePickerDialog]）。テストで差し替えるためのもの
  final Future<File?> Function(BuildContext context)? pickImage;

  /// 写真をまとめて上げる（省略時は [StorageService.uploadImages]）。戻り値は渡した写真と同じ順の
  /// バケット相対パスで、上がらなかった写真は null。テストで差し替えるためのもの
  final Future<List<String?>> Function(List<File> files, String userId)?
      uploadImages;

  /// Preview 用に、送れなかったときの知らせを最初から出す（本番の導線では未指定）
  final String? debugInitialFailureNotice;

  /// 送れなかったときの知らせ（入力行の上に出す。生の例外は出さない。詳しくは debugPrint に出す）
  static const String sendFailedMessage =
      '送信できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';

  /// 写真が 1 枚でも上がらなかったときの知らせ（メッセージは送らない）
  static const String photoFailedMessage =
      '写真を送れませんでした。入力と写真はそのまま残しています。通信の状態を確認して、もう一度お試しください。';

  /// 編集を保存できなかったときの知らせ
  static const String editFailedMessage =
      '編集を保存できませんでした。入力はそのまま残しています。通信の状態を確認して、もう一度お試しください。';

  const ChatInput({
    super.key,
    required this.onSend,
    this.userId,
    this.replyToMessageId,
    this.replyToContent,
    this.replyToSenderName,
    this.onCancelReply,
    this.editingMessageId,
    this.editingMessageContent,
    this.onCancelEdit,
    this.initialDraft,
    this.onDraftConsumed,
    this.pickImage,
    this.uploadImages,
    this.debugInitialFailureNotice,
  });

  @override
  State<ChatInput> createState() => _ChatInputState();
}

/// 送ろうとした下書きの中身。前の試行と同じなら同じメッセージとみなし、メッセージの id を使い回す
typedef _DraftKey = ({
  String text,
  String images,
  String? replyTo,
  String? editing,
  String? metadata,
});

class _ChatInputState extends State<ChatInput> {
  static const _uuid = Uuid();

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  bool _showSuggestions = false;
  String _currentTagQuery = '';
  String? _selectedTagHint; // タグ選択後に表示するヒント（タグ以降の部分）
  List<File> _selectedImages = []; // 選択された画像ファイル
  String? _activeFormType; // null: フォーム非表示, 'weight'/'meal'/'exercise': 対応フォーム表示

  /// 送信中（写真のアップロードからメッセージの登録まで。推定つきの送信も同じ）。
  /// この間は送信を受け付けず、下書き（本文・写真・返信先）を変える操作も止める
  bool _isSending = false;

  /// この下書きでもう上がった写真（写真 → バケット相対パス）。送り直すときはこのパスを使い、
  /// 同じ写真を二度上げない。送れたら空にする
  final Map<File, String> _uploadedImagePaths = {};

  /// 前に送ろうとした下書きの中身と、それに付けたメッセージの id（[_messageIdFor]）。送れたら捨てる
  _DraftKey? _pendingDraftKey;
  String? _pendingMessageId;

  /// 送れなかったときの知らせ（入力行のすぐ上に出す。null なら出さない）。
  /// スナックバーにしないのは、キーボードの真上に出て入力行と送信ボタンを覆い、送り直せなくなるため。
  /// 同時に 1 つだけで、新しい知らせが古い知らせを置き換える。
  /// 消すのは: 次の送信を始めたとき・送れたとき・×（閉じる）・下書きが空になったとき・
  /// 編集を始めた／やめたとき・記録フォームを閉じたとき
  String? _failureNotice;

  /// 入力行の包み（[Padding]）の key。会話と記録フォームのどちらでも同じ型・同じ key で包み、
  /// 切り替えても入力行（入力欄）を作り直さない。作り直すと、入力欄のフォーカスは残っても
  /// キーボードとの接続だけが切れて、キーボードが閉じる（新しい入力欄は接続を開き直さない）
  final GlobalKey _inputRowKey = GlobalKey(debugLabel: 'chat_input_row');

  /// 入力欄の文字を送信中だけ変えさせない（[_FreezeTextWhile]）
  late final List<TextInputFormatter> _inputFormatters = [
    _FreezeTextWhile(() => _isSending),
  ];

  @override
  void initState() {
    super.initState();
    _failureNotice = widget.debugInitialFailureNotice;
    _controller.addListener(_onTextChanged);
    // 初期化時に編集モードの場合はテキストをセット
    if (widget.editingMessageContent != null) {
      _controller.text = widget.editingMessageContent!;
      // 次フレームでカーソルを末尾に移動
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _controller.selection = TextSelection.fromPosition(
          TextPosition(offset: _controller.text.length),
        );
      });
    } else {
      // 編集モードでなければ定型文を流し込む
      _applyInitialDraft();
    }
  }

  @override
  void didUpdateWidget(ChatInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 編集を始めた／やめたら、入力欄の中身が入れ替わるので、前の送信の知らせは消す
    if (oldWidget.editingMessageId != widget.editingMessageId) {
      _failureNotice = null;
    }
    // 編集モードに入った場合（null → 値に変化）
    if (oldWidget.editingMessageId == null && widget.editingMessageId != null) {
      _controller.text = widget.editingMessageContent ?? '';
      // カーソルを末尾に移動
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _controller.selection = TextSelection.fromPosition(
          TextPosition(offset: _controller.text.length),
        );
      });
    }
    // 編集モードが解除された場合（値 → nullに変化）
    if (oldWidget.editingMessageId != null && widget.editingMessageId == null) {
      _controller.clear();
    }
    // 定型文が新しく渡された場合（null → 値、または別の文面に変化）
    if (widget.initialDraft != oldWidget.initialDraft) {
      _applyInitialDraft();
    }
  }

  /// 定型文を入力欄へ流し込む。
  /// 編集モード中は編集内容を壊さないよう何もしない（編集モードが優先）
  void _applyInitialDraft() {
    final draft = widget.initialDraft;
    if (draft == null || draft.isEmpty) return;
    if (widget.editingMessageId != null) return;

    _controller.text = draft;
    // 次フレームでカーソルを末尾に移動。
    // 消費通知も同じタイミングで行う（build 中の setState を避けるため）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.selection = TextSelection.fromPosition(
        TextPosition(offset: _controller.text.length),
      );
      widget.onDraftConsumed?.call();
    });
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final text = _controller.text;
    final selection = _controller.selection;

    // テキスト変更時は必ず再描画して送信ボタンの状態を更新する。
    // 下書きを空にしたら、送れなかったときの知らせも消す
    setState(() {
      if (_isDraftEmpty) _failureNotice = null;
    });

    if (selection.baseOffset >= 0) {
      final upToCursor = text.substring(0, selection.baseOffset);
      final lastHash = upToCursor.lastIndexOf('#');

      if (lastHash != -1) {
        final afterHash = upToCursor.substring(lastHash);
        // ハッシュの後にスペースや改行がない場合のみタグ入力中とみなす
        if (!afterHash.contains(' ') && !afterHash.contains('\n')) {
          if (mounted) {
            setState(() {
              _showSuggestions = true;
              _currentTagQuery = afterHash;
              _selectedTagHint = null; // タグ入力中はヒント非表示
            });
          }
          return;
        }

        // タグ+スペースの後、内容がまだ入力されていない場合はヒントを表示
        if (_selectedTagHint != null) {
          final spaceIndex = afterHash.indexOf(' ');
          if (spaceIndex != -1) {
            final afterSpace = afterHash.substring(spaceIndex + 1).trim();
            // 内容が入力されたらヒントを非表示
            if (afterSpace.isNotEmpty) {
              setState(() {
                _selectedTagHint = null;
              });
            }
          }
        }
      }
    }

    if (_showSuggestions && mounted) {
      setState(() {
        _showSuggestions = false;
        _currentTagQuery = '';
      });
    }
  }

  void _addTag(String tag, bool addSpace, String? example) {
    // 送信中は本文を変えない
    if (_isSending || !_showSuggestions) return;

    final text = _controller.text;
    final selection = _controller.selection;
    final suffixSpace = addSpace ? ' ' : '';

    // 入力例からタグ以降の部分を抽出してヒントとして保存
    if (example != null && addSpace) {
      // "例: #食事:昼食 サラダチキン、玄米おにぎり" → "サラダチキン、玄米おにぎり"
      final tagPattern = RegExp(r'^例:\s*#[^\s]+\s+');
      final hintMatch = tagPattern.firstMatch(example);
      if (hintMatch != null) {
        _selectedTagHint = example.substring(hintMatch.end);
      }
    }

    if (selection.baseOffset < 0) {
      _controller.text = '$text $tag$suffixSpace';
      _controller.selection = TextSelection.fromPosition(
        TextPosition(offset: _controller.text.length),
      );
    } else {
      final upToCursor = text.substring(0, selection.baseOffset);
      final lastHash = upToCursor.lastIndexOf('#');

      if (lastHash != -1) {
        final prefix = upToCursor.substring(0, lastHash);
        final suffix = text.substring(selection.baseOffset);

        final newText = '$prefix$tag$suffixSpace$suffix';
        _controller.value = TextEditingValue(
          text: newText,
          selection: TextSelection.collapsed(
              offset: prefix.length + tag.length + suffixSpace.length),
        );
      }
    }

    // 候補リストの表示状態は _onTextChanged リスナーがテキスト変更を検知して適切に更新するため、
    // ここで強制的に非表示にする必要はない。
  }

  /// タグを除いた本文があるかチェック
  bool _hasContentBesidesTag(String text) {
    // タグパターン: #食事:朝食, #運動:筋トレ, #体重 など
    final tagPattern = RegExp(r'#(食事|運動|体重)(?::[^\s]+)?');
    final withoutTags = text.replaceAll(tagPattern, '').trim();
    return withoutTags.isNotEmpty;
  }

  /// 送信可能かどうかを判定
  bool _canSend() {
    if (_isSending) return false;

    final text = _controller.text.trim();
    final hasImages = _selectedImages.isNotEmpty;

    // テキストも画像もない場合は送信不可
    if (text.isEmpty && !hasImages) return false;

    // タグが含まれている場合は、タグ以外の内容が必要（画像がある場合も可）
    final hasTag = RegExp(r'#(食事|運動|体重)').hasMatch(text);
    if (hasTag && !hasImages) {
      return _hasContentBesidesTag(text);
    }

    // タグがない場合、またはタグ+画像がある場合は送信可能
    return true;
  }

  /// 画像を選択
  Future<void> _pickImage() async {
    // 送信中は写真を変えない
    if (_isSending) return;
    if (_selectedImages.length >= StorageService.maxImagesPerMessage) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('画像は最大${StorageService.maxImagesPerMessage}枚までです'),
        ),
      );
      return;
    }

    final pick = widget.pickImage ?? StorageService.showImagePickerDialog;
    final file = await pick(context);
    if (file == null || !mounted || _isSending) return;
    setState(() {
      _selectedImages.add(file);
    });
  }

  /// 選択した画像を削除
  void _removeImage(int index) {
    // 送信中は写真を変えない
    if (_isSending) return;
    setState(() {
      _selectedImages.removeAt(index);
      // 下書きを空にしたら、送れなかったときの知らせも消す
      if (_isDraftEmpty) _failureNotice = null;
    });
  }

  /// 下書き（本文・写真）が空か
  bool get _isDraftEmpty =>
      _controller.text.trim().isEmpty && _selectedImages.isEmpty;

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// 送れなかったときの知らせを入力行の上に出す（出ている知らせは置き換える）
  void _showFailureNotice(String message) {
    if (!mounted) return;
    setState(() => _failureNotice = message);
  }

  /// 送れなかったときの知らせを消す（×・閉じる）
  void _dismissFailureNotice() {
    if (_failureNotice == null) return;
    setState(() => _failureNotice = null);
  }

  /// 下書き [key] に付けるメッセージの id（UUID v4）。前に送ろうとした下書きと中身が同じなら同じ id を返す
  /// （前の試行が実はサーバーに届いていたら、送り直しは二重に登録せずその行を返す）。
  /// 中身が変わっていたら（本文・写真・返信先などを直した）、別のメッセージとして新しい id にする
  String _messageIdFor(_DraftKey key) {
    final id = _pendingMessageId;
    if (id != null && key == _pendingDraftKey) return id;
    _pendingDraftKey = key;
    return _pendingMessageId = _uuid.v4();
  }

  /// [images] をすべて上げて、バケット相対パスを同じ順で返す。1 枚でも上がらなければ（失敗・時間切れ）null。
  /// この下書きでもう上がった写真は上げ直さない（上がった分は覚えておき、送り直しで使う）
  Future<List<String>?> _uploadImages(List<File> images, String userId) async {
    // 外した写真の分は忘れる（上がった画像そのものは Storage に残る）
    _uploadedImagePaths.removeWhere((file, _) => !images.contains(file));
    final pending = [
      for (final file in images)
        if (!_uploadedImagePaths.containsKey(file)) file,
    ];
    if (pending.isNotEmpty) {
      final upload = widget.uploadImages ?? StorageService.uploadImages;
      try {
        final results = await upload(pending, userId);
        for (var i = 0; i < pending.length && i < results.length; i++) {
          final path = results[i];
          if (path != null) _uploadedImagePaths[pending[i]] = path;
        }
      } catch (e, st) {
        debugPrint('[ChatInput] 写真を上げられませんでした: $e\n$st');
      }
    }
    final paths = [for (final file in images) _uploadedImagePaths[file]];
    return paths.contains(null) ? null : paths.cast<String>();
  }

  /// 送れた下書きを入力エリアから消す（これまでどおり）。次の下書きには新しい id を付け、写真も新しく上げる
  void _clearSentDraft() {
    _controller.clear();
    setState(() {
      _showSuggestions = false;
      _selectedTagHint = null;
      _selectedImages = [];
      _failureNotice = null;
    });
    _pendingDraftKey = null;
    _pendingMessageId = null;
    _uploadedImagePaths.clear();
  }

  Future<void> _handleSend() async {
    // 送信中の連打は受け付けない（送信ボタンは処理中の表示に変わっている）
    if (_isSending) return;

    final text = _controller.text.trim();

    // 送信可能かチェック
    if (!_canSend()) {
      if (text.isNotEmpty && RegExp(r'#(食事|運動|体重)').hasMatch(text)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('タグだけでなく、内容も入力してください'),
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    final images = List<File>.of(_selectedImages);
    final userId = widget.userId;
    if (images.isNotEmpty && userId == null) {
      _showSnackBar('ユーザー情報が取得できませんでした');
      return;
    }

    final isEditMode = widget.editingMessageId != null;
    // 中身が前に送ろうとした下書きと同じなら、同じ id で送る
    final messageId = _messageIdFor((
      text: text,
      images: images.map((file) => file.path).join('\n'),
      replyTo: widget.replyToMessageId,
      editing: widget.editingMessageId,
      metadata: null,
    ));

    var sent = false;
    setState(() {
      _isSending = true;
      // 前の知らせは、この送信の結果で置き換える（送信中は出さない）
      _failureNotice = null;
    });
    try {
      List<String>? imagePaths;
      if (images.isNotEmpty) {
        imagePaths = await _uploadImages(images, userId!);
        if (imagePaths == null) {
          // 1 枚でも上がらなければ送らない（写真を黙って落とさない）。上がった分は送り直しで使う
          _showFailureNotice(ChatInput.photoFailedMessage);
          return;
        }
      }
      await widget.onSend(
        text,
        imagePaths,
        widget.replyToMessageId,
        null,
        messageId,
      );
      sent = true;
    } catch (e, st) {
      debugPrint(isEditMode
          ? '[ChatInput] 編集を保存できませんでした: $e\n$st'
          : '[ChatInput] 送信できませんでした: $e\n$st');
      _showFailureNotice(
        isEditMode ? ChatInput.editFailedMessage : ChatInput.sendFailedMessage,
      );
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
    // 送れたら空にする。送れなかったときは本文・写真・タグの例・返信先をそのまま残す
    if (sent && mounted) _clearSentDraft();
  }

  /// MealTagForm からのAI推定送信フロー。
  /// metadata に meal_estimation を含めてメッセージを送信し、
  /// parse-message-tags webhook が PFC込みで meal_records を作成する。
  /// 送れなかったときはフォーム（推定の確認と直した値）を閉じずに残し、同じ内容なら同じ id で送り直せる
  Future<void> _handleSendWithEstimation(
    String composedText,
    MealEstimationResult estimation,
    List<String> preUploadedPaths,
  ) async {
    // 送信中は受け付けない（入力行からの送信と重ねない）
    if (_isSending) return;

    // AI 推定フェーズで既に upload 済みなら再 upload しない（二重 upload 防止）。
    // _selectedImages が空なら preUploadedPaths も空のまま、上流の検証で挿入は防がれている。
    final List<String> imageUrls = preUploadedPaths;

    final appName = estimation.appName;
    final String mealSource;
    if (appName != null && appName.isNotEmpty) {
      mealSource = 'screenshot:$appName';
    } else if (imageUrls.isNotEmpty) {
      mealSource = 'photo';
    } else {
      mealSource = 'text';
    }

    final metadata = <String, dynamic>{
      'meal_estimation': {
        'foods': estimation.foods.map((f) => f.toJson()).toList(),
        'calories': estimation.totals.calories,
        'protein_g': estimation.totals.proteinG,
        'fat_g': estimation.totals.fatG,
        'carbs_g': estimation.totals.carbsG,
        'source': mealSource,
      },
    };

    // 中身（本文・写真・直した推定値・返信先）が前に送ろうとしたものと同じなら、同じ id で送る
    final messageId = _messageIdFor((
      text: composedText,
      images: imageUrls.join('\n'),
      replyTo: widget.replyToMessageId,
      editing: null,
      metadata: jsonEncode(metadata),
    ));

    var sent = false;
    setState(() {
      _isSending = true;
      // 前の知らせは、この送信の結果で置き換える（送信中は出さない）
      _failureNotice = null;
    });
    try {
      await widget.onSend(
        composedText,
        imageUrls.isEmpty ? null : imageUrls,
        widget.replyToMessageId,
        metadata,
        messageId,
      );
      sent = true;
    } catch (e, st) {
      debugPrint('[ChatInput] 推定つきの送信ができませんでした: $e\n$st');
      _showFailureNotice(ChatInput.sendFailedMessage);
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
    if (!sent || !mounted) return;
    _closeStructuredForm();
    _clearSentDraft();
  }

  void _openStructuredForm(String type) {
    // 送信中はフォームを開かない（タグの例などの下書きを変えない）
    if (_isSending) return;
    // フォームを開いたあとに使うのはフォームの欄なので、入力欄のフォーカスを外してキーボードを閉じる
    // （開いたままだと、フォームの上の部分が入力エリアの上に隠れる）。
    // 入力行は作り直さない（[_inputRowKey]）ので、フォーカスとキーボードの接続はいっしょに外れる
    // （フォーカスだけ残ってキーボードが閉じる、という食い違いにしない）。
    // ×で閉じたときは、フォーカスを勝手に付けない
    _focusNode.unfocus();
    setState(() {
      _activeFormType = type;
      _showSuggestions = false;
      _selectedTagHint = null;
    });
  }

  void _closeStructuredForm() {
    setState(() {
      _activeFormType = null;
    });
  }

  /// 記録フォームの×。フォームの中身（推定の確認と直した値など）も消えるので、
  /// 「入力はそのまま残しています」の知らせも消す
  void _handleFormClosed() {
    setState(() {
      _activeFormType = null;
      _failureNotice = null;
    });
  }

  void _insertComposedText(String text) {
    // 送信中は本文を変えない
    if (_isSending) return;
    final currentText = _controller.text.trim();
    if (currentText.isEmpty) {
      _controller.text = text;
    } else {
      _controller.text = '$currentText\n$text';
    }
    _controller.selection = TextSelection.fromPosition(
      TextPosition(offset: _controller.text.length),
    );
    _closeStructuredForm();
    _focusNode.requestFocus();
  }

  /// 入力行（写真を添付・テキスト欄・送信）。正本 `InputRow`
  Widget _buildInputRow(BuildContext context, {required bool isEditMode}) {
    final colors = AppColors.of(context);
    final canSend = _canSend();

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // 押せないとき（送信中）に押しても、キーボードを閉じない
        _TapCatcher(
          child: FcIconButton(
            icon: LucideIcons.camera,
            semanticLabel: '写真を添付',
            onPressed: _isSending ? null : _pickImage,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: AppSizes.minTouch),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(22),
            ),
            alignment: Alignment.centerLeft,
            child: TextField(
              controller: _controller,
              focusNode: _focusNode,
              maxLines: 4,
              minLines: 1,
              // 送信中は文字を変えさせない（キーボードは閉じない。[_FreezeTextWhile]）。
              // 送信中であることは、文字を textSecondary にしてカーソルを消すことでも見せる
              inputFormatters: _inputFormatters,
              showCursor: !_isSending,
              cursorColor: colors.accent,
              style: _isSending
                  ? AppTextStyles.body(context)
                      .copyWith(color: colors.textSecondary)
                  : AppTextStyles.body(context),
              // テーマの InputDecoration（surface + 1px の枠）は使わず、外側の面だけにする
              decoration: InputDecoration(
                isCollapsed: true,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                hintText: 'メッセージを入力',
                hintStyle: AppTextStyles.body(context)
                    .copyWith(color: colors.textSecondary),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        // 送信中の表示・押せない送信ボタンを押しても、キーボードを閉じない（タップはここで受け止める）
        _TapCatcher(
          child: _isSending
              // 送信中は処理中の表示（押せない。連打しても重ねて送らない）
              ? Semantics(
                  label: '送信しています',
                  liveRegion: true,
                  child: Container(
                    width: AppSizes.minTouch,
                    height: AppSizes.minTouch,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colors.actionFill,
                    ),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.onAction,
                      ),
                    ),
                  ),
                )
              : FcIconButton(
                  icon: isEditMode ? LucideIcons.check : LucideIcons.arrowUp,
                  semanticLabel: isEditMode ? '編集を保存' : '送信',
                  primary: true,
                  onPressed: canSend ? _handleSend : null,
                ),
        ),
      ],
    );
  }

  /// 縦に並べる子の間に [gap] を挟む
  List<Widget> _spaced(List<Widget> children, double gap) {
    return [
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0) SizedBox(height: gap),
        children[i],
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    // 編集モードと返信モードの排他制御
    final isEditMode = widget.editingMessageId != null;
    final isReplyMode = widget.replyToContent != null && !isEditMode;
    final formOpen = _activeFormType != null;
    final suggesting = _showSuggestions && !formOpen;
    final inputRow = _buildInputRow(context, isEditMode: isEditMode);

    // 送信中は入力行より上（タグの候補・バナー・クイック操作・写真・記録フォーム）を押せなくする。
    // 下書き（本文・写真・返信先）を変えさせず、記録フォームの送信や「戻る」も重ねさせない。
    // 押したタップは受け止めて、キーボードも閉じない（[_TapCatcher]）。
    // 送信中かどうかで木の形を変えない（記録フォームの状態 = 推定の確認と直した値を保つため）
    Widget lockWhileSending(Widget child) => _TapCatcher(
          enabled: _isSending,
          child: AbsorbPointer(absorbing: _isSending, child: child),
        );

    // 送れなかったときの知らせ（入力行のすぐ上。入力行と送信ボタンは覆わない）
    final failureNotice = _failureNotice;
    final Widget? notice = failureNotice == null
        ? null
        : FcInlineNotice.error(
            message: failureNotice,
            actionLabel: '閉じる',
            actionIcon: LucideIcons.x,
            onAction: _dismissFailureNotice,
          );

    final Widget body;
    if (formOpen) {
      // 記録フォーム: フォームのカード＋入力行（入力行は残す）。正本 `mode="form"`
      body = Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            lockWhileSending(StructuredTagForm(
              formType: _activeFormType!,
              onCompose: _insertComposedText,
              onClose: _handleFormClosed,
              hasImages: _selectedImages.isNotEmpty,
              selectedImages: _selectedImages,
              onPickImage: _pickImage,
              onRemoveImage: _removeImage,
              onSendWithEstimation: _handleSendWithEstimation,
            )),
            const SizedBox(height: 10),
            if (notice != null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: notice,
              ),
              const SizedBox(height: 10),
            ],
            // 入力行は会話のときと同じ包み・同じ key（[_inputRowKey]）。
            // フォームの開け閉めや、前に知らせ（同じ Padding）が入っても作り直さない
            Padding(
              key: _inputRowKey,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
              child: inputRow,
            ),
          ],
        ),
      );
    } else {
      // 会話 / # 入力中。正本 `Composer` / `ComposerTags`
      body = Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          10,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _spaced(
            [
              // タグの候補（# を入力している間だけ）
              if (suggesting)
                lockWhileSending(TagSuggestionList(
                  query: _currentTagQuery,
                  onSelect: _addTag,
                  textFieldFocusNode: _focusNode,
                )),
              // 編集バナー（編集モード時のみ）
              if (isEditMode)
                lockWhileSending(ComposerBanner(
                  icon: LucideIcons.pencil,
                  title: 'メッセージを編集中',
                  quote: widget.editingMessageContent ?? '',
                  closeLabel: '編集をやめる',
                  onClose: widget.onCancelEdit ?? () {},
                )),
              // 返信バナー（返信モード時のみ）
              if (isReplyMode)
                lockWhileSending(ReplyPreview(
                  messageContent: widget.replyToContent!,
                  senderName: widget.replyToSenderName,
                  onCancel: widget.onCancelReply ?? () {},
                )),
              // クイック操作（# の候補を出している間は隠す）
              if (!suggesting)
                lockWhileSending(QuickActionBar(onTap: _openStructuredForm)),
              // タグ選択後のヒント（タグ以降の入力例）
              if (!suggesting && _selectedTagHint != null)
                Text(
                  '例: $_selectedTagHint',
                  style: AppTextStyles.caption(context),
                ),
              // 選んだ写真
              if (_selectedImages.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: lockWhileSending(PhotoTiles(
                    images: _selectedImages,
                    onRemove: _removeImage,
                  )),
                ),
              // 送れなかったときの知らせ（入力行のすぐ上）
              if (notice != null) notice,
              // 入力行は記録フォームのときと同じ包み・同じ key（[_inputRowKey]）。
              // 左右の余白はこの Column の外側が持つので 0
              Padding(
                key: _inputRowKey,
                padding: EdgeInsets.zero,
                child: inputRow,
              ),
            ],
            suggesting ? AppSpacing.sm : 10,
          ),
        ),
      );
    }

    // 親が高さを制限したときだけスクロールする（reverse: 入力行が下に残る）。
    // primary: false … 画面側の ScrollController（会話の一覧）と取り合わない
    return SingleChildScrollView(
      reverse: true,
      primary: false,
      child: body,
    );
  }
}

/// ここで受けたタップを、どこにも渡さずに受け止める（[enabled] のときだけ）。
///
/// 押せないボタン・送信中の表示・送信中に止めた操作を押したタップが、画面の「余白を押したら
/// キーボードを閉じる」（message_screen.dart の GestureDetector）まで抜けると、送信中にキーボードが
/// 閉じてしまう。中の押せるボタンは自分が先にタップを受け取るので、ふだんの操作は変わらない。
/// 読み上げには何も足さない
class _TapCatcher extends StatelessWidget {
  const _TapCatcher({required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: enabled ? HitTestBehavior.opaque : HitTestBehavior.deferToChild,
      excludeFromSemantics: true,
      onTap: enabled ? () {} : null,
      child: child,
    );
  }
}

/// [frozen] が true のあいだ、入力欄の文字を変えさせない（カーソルの移動・選択は止めない）。
///
/// 送信中に下書きが変わると、送っている内容と入力欄が食い違う（送れたら消す・送れなければ同じ id で
/// 送り直す、が成り立たない）。`TextField.enabled: false` でも止められるが、フォーカスが外れて
/// 送るたびにキーボードが閉じてしまうので、フォーカスとキーボードはそのままにして文字の変更だけを止める。
/// コードからの書き換え（送れたあとの消去など）には効かない
class _FreezeTextWhile extends TextInputFormatter {
  _FreezeTextWhile(this.frozen);

  final bool Function() frozen;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (frozen() && newValue.text != oldValue.text) return oldValue;
    return newValue;
  }
}

// ============================================
// Previews
// ============================================

Widget _previewApp({
  required Brightness brightness,
  required Widget child,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: brightness == Brightness.dark
        ? AppTheme.darkTheme
        : AppTheme.lightTheme,
    builder: (context, c) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: c!,
    ),
    home: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(),
            child,
          ],
        ),
      ),
    ),
  );
}

ChatInput _previewInput({
  String? replyToContent,
  String? replyToSenderName,
  String? editingMessageId,
  String? editingMessageContent,
  String? initialDraft,
  String? failureNotice,
}) {
  return ChatInput(
    onSend: (text, images, replyTo, metadata, messageId) async {},
    userId: 'user-123',
    replyToMessageId: replyToContent == null ? null : 'msg-123',
    replyToContent: replyToContent,
    replyToSenderName: replyToSenderName,
    onCancelReply: () {},
    editingMessageId: editingMessageId,
    editingMessageContent: editingMessageContent,
    onCancelEdit: () {},
    initialDraft: initialDraft,
    onDraftConsumed: () {},
    debugInitialFailureNotice: failureNotice,
  );
}

@Preview(name: 'ChatInput - 通常（会話）')
Widget previewChatInputNormal() =>
    _previewApp(brightness: Brightness.light, child: _previewInput());

@Preview(name: 'ChatInput - 返信')
Widget previewChatInputReply() => _previewApp(
      brightness: Brightness.light,
      child: _previewInput(
        replyToContent: 'お疲れさまでした。最後のセットが重いときは、重さはそのままで回数を10回にしてみましょう。',
        replyToSenderName: '田中トレーナー',
      ),
    );

@Preview(name: 'ChatInput - 編集')
Widget previewChatInputEdit() => _previewApp(
      brightness: Brightness.light,
      child: _previewInput(
        editingMessageId: 'msg-456',
        editingMessageContent: '今日のトレーニングは30分のランニングと腹筋100回をやりました！',
      ),
    );

@Preview(name: 'ChatInput - 定型文あり')
Widget previewChatInputWithDraft() {
  // セッションの「変更を相談」から定型文が流し込まれた直後の状態
  return _previewApp(
    brightness: Brightness.light,
    child: _previewInput(initialDraft: '9月10日(水) 18:00 のセッションについて相談です。'),
  );
}

@Preview(name: 'ChatInput - ダーク')
Widget previewChatInputDark() =>
    _previewApp(brightness: Brightness.dark, child: _previewInput());

@Preview(name: 'ChatInput - 文字1.35')
Widget previewChatInputLarge() => _previewApp(
      brightness: Brightness.light,
      textScale: 1.35,
      child: _previewInput(
        replyToContent: 'お疲れさまでした。',
        replyToSenderName: '田中トレーナー',
      ),
    );

@Preview(name: 'ChatInput - 送れなかった（入力行の上の知らせ）')
Widget previewChatInputSendFailed() => _previewApp(
      brightness: Brightness.light,
      child: _previewInput(
        initialDraft: '今日は30分歩きました。',
        failureNotice: ChatInput.sendFailedMessage,
      ),
    );

@Preview(name: 'ChatInput - 送れなかった・返信中（ダーク）')
Widget previewChatInputSendFailedDark() => _previewApp(
      brightness: Brightness.dark,
      child: _previewInput(
        replyToContent: 'お疲れさまでした。最後のセットが重いときは、重さはそのままで回数を10回にしてみましょう。',
        replyToSenderName: '田中トレーナー',
        initialDraft: '10回でやってみます。',
        failureNotice: ChatInput.sendFailedMessage,
      ),
    );

@Preview(name: 'ChatInput - 写真を送れなかった（文字2倍）')
Widget previewChatInputPhotoFailedLarge() => _previewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      child: _previewInput(
        initialDraft: '#食事:昼食 鶏むね肉のグリル定食',
        failureNotice: ChatInput.photoFailedMessage,
      ),
    );
