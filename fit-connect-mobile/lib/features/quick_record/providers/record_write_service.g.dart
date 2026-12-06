// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'record_write_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

String _$recordWriteServiceHash() =>
    r'74c6dda022851091dace0e1391a11e95ca0d9f78';

/// 記録タブの記録のシートの保存・送信（アプリで1つ。フェーズ10.2 設計 §5、フェーズ10.4 設計 D2）。
///
/// 記録タブのページは作り直されるので、画面の外の処理（キューに入れる・送る・リマインダーの予約し直し）は、
/// ページの WidgetRef でなく、この keepAlive の provider の Ref で行う
///
/// Copied from [recordWriteService].
@ProviderFor(recordWriteService)
final recordWriteServiceProvider = Provider<RecordWriteService>.internal(
  recordWriteService,
  name: r'recordWriteServiceProvider',
  debugGetCreateSourceHash: const bool.fromEnvironment('dart.vm.product')
      ? null
      : _$recordWriteServiceHash,
  dependencies: null,
  allTransitiveDependencies: null,
);

@Deprecated('Will be removed in 3.0. Use Ref instead')
// ignore: unused_element
typedef RecordWriteServiceRef = ProviderRef<RecordWriteService>;
// ignore_for_file: type=lint
// ignore_for_file: subtype_of_sealed_class, invalid_use_of_internal_member, invalid_use_of_visible_for_testing_member, deprecated_member_use_from_same_package
