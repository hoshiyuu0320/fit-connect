import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:fit_connect_mobile/features/messages/models/message_model.dart';
import 'package:fit_connect_mobile/services/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class MessageRepository {
  /// [client] はテストで偽のサーバーへ向けたクライアントを渡すためのもの（省略時はアプリ共通のクライアント）。
  /// [timeout] も同じく、テストで待つ上限を短くするためのもの（省略時は [sendTimeout]）
  MessageRepository({SupabaseClient? client, this.timeout = sendTimeout})
      : _supabase = client ?? SupabaseService.client;

  /// 送信・編集の問い合わせ 1 回を待つ上限。電波の悪い所で応答が無いまま待ち続けないよう、
  /// 過ぎたら [TimeoutException] で打ち切る（入力エリアは下書きを残し、同じ id で送り直せる）
  static const Duration sendTimeout = Duration(seconds: 20);

  /// 同じ id の 2 回目の INSERT が落ちるときの SQLSTATE（unique_violation）と、名指しされる主キー
  static const _uniqueViolation = '23505';
  static const _primaryKey = 'messages_pkey';

  final SupabaseClient _supabase;

  /// 送信・編集の問い合わせ 1 回を待つ上限
  final Duration timeout;

  /// メッセージを取得（トレーナーとのやり取り）
  Future<List<Message>> getMessages({
    required String userId,
    required String otherUserId,
    int? limit,
  }) async {
    var query = _supabase
        .from('messages')
        .select()
        .or('sender_id.eq.$userId,receiver_id.eq.$userId')
        .or('sender_id.eq.$otherUserId,receiver_id.eq.$otherUserId')
        .order('created_at', ascending: false);

    if (limit != null) {
      query = query.limit(limit);
    }

    final response = await query;
    final messages =
        (response as List).map((json) => Message.fromJson(json)).toList();

    // 時系列順にソート（古い順）
    messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return messages;
  }

  /// ページネーション付きメッセージ取得（cursor-based）
  Future<List<Message>> fetchMessages({
    required String userId,
    required String otherUserId,
    int limit = 30,
    DateTime? before,
  }) async {
    var query = _supabase.from('messages').select().or(
        'and(sender_id.eq.$userId,receiver_id.eq.$otherUserId),and(sender_id.eq.$otherUserId,receiver_id.eq.$userId)');

    if (before != null) {
      query = query.lt('created_at', before.toUtc().toIso8601String());
    }

    final response =
        await query.order('created_at', ascending: false).limit(limit);
    final messages =
        (response as List).map((json) => Message.fromJson(json)).toList();

    // 時系列順にソート（古い順）
    messages.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return messages;
  }

  /// Realtime channel購読
  RealtimeChannel subscribeToMessages({
    required String userId,
    required String otherUserId,
    required void Function(Message message) onInsert,
    required void Function(Message message) onUpdate,
  }) {
    final channel = _supabase.channel('messages:$userId:$otherUserId');

    channel
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final message = Message.fromJson(payload.newRecord);
            // 該当する会話ペアのメッセージのみ処理
            if ((message.senderId == userId &&
                    message.receiverId == otherUserId) ||
                (message.senderId == otherUserId &&
                    message.receiverId == userId)) {
              onInsert(message);
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'messages',
          callback: (payload) {
            final message = Message.fromJson(payload.newRecord);
            if ((message.senderId == userId &&
                    message.receiverId == otherUserId) ||
                (message.senderId == otherUserId &&
                    message.receiverId == userId)) {
              onUpdate(message);
            }
          },
        )
        .subscribe();

    return channel;
  }

  /// メッセージを送信
  ///
  /// [id] は端末で決めたメッセージの id（UUID v4。`messages.id` にそのまま入れる）。
  /// 同じ下書きを送り直すときは同じ値を渡す。前の試行が応答の前に時間切れ・通信断になっても、
  /// 実はサーバーに届いていたなら、同じ id の INSERT は主キーの重複（23505 / messages_pkey）で落ちるので、
  /// 二重に作らず、その行を送れた結果として返す（送った本人は RLS で自分のメッセージを読める）。
  /// それ以外の失敗と時間切れ（[TimeoutException]）はそのまま投げる。
  ///
  /// [imageUrls] には message-photos のバケット相対パスを渡す
  /// （DB カラム `image_urls` に合わせた引数名。表示時に署名URLへ解決する）
  Future<Message> sendMessage({
    required String id,
    required String senderId,
    required String receiverId,
    required String senderType,
    required String receiverType,
    String? content,
    List<String>? imageUrls,
    List<String>? tags,
    String? replyToMessageId,
    Map<String, dynamic>? metadata,
  }) async {
    try {
      final response = await _supabase
          .from('messages')
          .insert({
            'id': id,
            'sender_id': senderId,
            'receiver_id': receiverId,
            'sender_type': senderType,
            'receiver_type': receiverType,
            'content': content,
            'image_urls': imageUrls,
            'tags': tags,
            'reply_to_message_id': replyToMessageId,
            'is_edited': false,
            if (metadata != null) 'metadata': metadata,
          })
          .select()
          .single()
          .timeout(timeout);

      return Message.fromJson(response);
    } on PostgrestException catch (e) {
      if (!_isDuplicateId(e)) rethrow;
      // 前の試行がもう登録していた（届いたが、応答を受け取る前に時間切れ・通信断になった）
      final existing = await _fetchOwnMessage(id: id, senderId: senderId);
      if (existing == null) rethrow;
      debugPrint('[MessageRepository] 送信済みのメッセージ $id を、送り直しの結果として返す');
      return existing;
    }
  }

  /// 主キー（id）の重複で INSERT が落ちたか（同じ id の行がもうある）
  static bool _isDuplicateId(PostgrestException e) =>
      e.code == _uniqueViolation && e.message.contains(_primaryKey);

  /// 自分が送った [id] のメッセージ。無い（または自分の送信でない）なら null
  Future<Message?> _fetchOwnMessage({
    required String id,
    required String senderId,
  }) async {
    final row = await _supabase
        .from('messages')
        .select()
        .eq('id', id)
        .eq('sender_id', senderId)
        .maybeSingle()
        .timeout(timeout);
    return row == null ? null : Message.fromJson(row);
  }

  /// メッセージを編集（5分以内）
  ///
  /// 問い合わせはそれぞれ [timeout] で打ち切る（[TimeoutException]。入力エリアは編集中の本文を残す）
  Future<Message?> editMessage({
    required String messageId,
    required String newContent,
    List<String>? newTags,
  }) async {
    // 編集可能かチェック
    final canEdit = await _supabase.rpc('can_edit_message', params: {
      'message_id': messageId,
    }).timeout(timeout);

    if (canEdit != true) {
      return null; // 編集期限切れ
    }

    final response = await _supabase
        .from('messages')
        .update({
          'content': newContent,
          'tags': newTags,
          'is_edited': true,
          'edited_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', messageId)
        .select()
        .single()
        .timeout(timeout);

    return Message.fromJson(response);
  }

  /// 会話単位でメッセージを既読にする（SECURITY DEFINER関数経由）
  Future<void> markConversationAsRead(String otherUserId) async {
    await _supabase.rpc('mark_messages_as_read', params: {
      'p_other_user_id': otherUserId,
    });
  }

  /// 未読メッセージ数を取得
  Future<int> getUnreadCount({
    required String userId,
  }) async {
    final response = await _supabase
        .from('messages')
        .select('id')
        .eq('receiver_id', userId)
        .isFilter('read_at', null);

    return (response as List).length;
  }

  /// メッセージを削除
  Future<void> deleteMessage(String messageId) async {
    await _supabase.from('messages').delete().eq('id', messageId);
  }

  /// IDでメッセージを取得
  Future<Message?> getMessageById(String messageId) async {
    try {
      final response = await _supabase
          .from('messages')
          .select()
          .eq('id', messageId)
          .maybeSingle();

      if (response == null) return null;
      return Message.fromJson(response);
    } catch (e) {
      return null;
    }
  }
}
