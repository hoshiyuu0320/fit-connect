// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'outbox_sender.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$outboxSenderHash() => r'b242bef6613bf8b16eb80d301a3f35b158c301b8';

/// 送信キューの送る係（アプリで1つ）。app.dart が start・onResumed・onPaused、ログアウトが stop、
/// 保存の service が attemptSoon、記録のタブの「今すぐ送る」が sendNow を呼ぶ
///
/// Copied from [outboxSender].
@ProviderFor(outboxSender)
final outboxSenderProvider = Provider<OutboxSender>.internal(
  outboxSender,
  name: r'outboxSenderProvider',
  debugGetCreateSourceHash:
      const bool.fromEnvironment('dart.vm.product') ? null : _$outboxSenderHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef OutboxSenderRef = ProviderRef<OutboxSender>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
