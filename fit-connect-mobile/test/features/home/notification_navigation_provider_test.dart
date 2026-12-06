import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/home/providers/notification_navigation_provider.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';

/// 通知を押したときの「開く先」の要求（notificationNavigationProvider）のテスト。
void main() {
  late ProviderContainer container;

  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
  });

  NotificationNavigation notifier() =>
      container.read(notificationNavigationProvider.notifier);

  test('はじめは要求なし', () {
    expect(container.read(notificationNavigationProvider), isNull);
    expect(notifier().consume(), isNull);
  });

  test('request で置き、consume で取り出すと消える', () {
    notifier().request(const OpenRecordSheet(kind: RecordKind.weight));
    expect(container.read(notificationNavigationProvider),
        const OpenRecordSheet(kind: RecordKind.weight));

    expect(
        notifier().consume(), const OpenRecordSheet(kind: RecordKind.weight));
    expect(container.read(notificationNavigationProvider), isNull);
    expect(notifier().consume(), isNull);
  });

  test('実行前に次の要求が来たら、新しい要求に置き換える', () {
    notifier().request(
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'breakfast'));
    notifier().request(const OpenPlanTab());

    expect(notifier().consume(), const OpenPlanTab());
    expect(notifier().consume(), isNull);
  });

  test('監視する画面が無くても要求は消えない（keepAlive）', () async {
    notifier().request(const OpenPlanTab());
    // autoDispose なら、監視が無いまま次のイベントで破棄される
    await Future<void>.delayed(Duration.zero);
    await container.pump();

    expect(container.read(notificationNavigationProvider), const OpenPlanTab());
  });

  test('監視している側には、置いたときと消したときに知らせる', () {
    final changes = <NotificationNavigationRequest?>[];
    container.listen<NotificationNavigationRequest?>(
      notificationNavigationProvider,
      (previous, next) => changes.add(next),
    );

    notifier().request(
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'));
    notifier().consume();
    // 何も無いときの consume は知らせない
    notifier().consume();

    expect(changes, [
      const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'),
      null,
    ]);
  });

  test('要求の比較は中身（種類と区分）で行う', () {
    // const でない（別の）インスタンスでも、中身が同じなら等しい
    final dinner =
        OpenRecordSheet(kind: RecordKind.meal, mealType: ['din', 'ner'].join());
    expect(const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'),
        dinner);
    expect(
      const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner').hashCode,
      dinner.hashCode,
    );
    // 区分・種類が違えば別
    expect(const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'),
        isNot(const OpenRecordSheet(kind: RecordKind.meal, mealType: 'lunch')));
    expect(const OpenRecordSheet(kind: RecordKind.meal),
        isNot(const OpenRecordSheet(kind: RecordKind.weight)));
    expect(const OpenPlanTab(),
        isNot(const OpenRecordSheet(kind: RecordKind.exercise)));
    expect(
      const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner')
          .toString(),
      'OpenRecordSheet(kind: meal, mealType: dinner)',
    );
  });

  /// 通知タップ（NotificationService が payload を ':' で分けた type と id）→ 開く先
  group('notificationNavigationRequestFor', () {
    test('体重のリマインダーは、記録タブの体重の記録のシートを開く', () {
      expect(
        notificationNavigationRequestFor(
            'record_reminder', 'weight@202611070730'),
        const OpenRecordSheet(kind: RecordKind.weight),
      );
    });

    test('朝食・昼食・夕食のリマインダーは、食事の記録のシートを通知の区分で開く', () {
      expect(
        notificationNavigationRequestFor(
            'record_reminder', 'breakfast@202611070900'),
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'breakfast'),
      );
      expect(
        notificationNavigationRequestFor(
            'record_reminder', 'lunch@202611071300'),
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'lunch'),
      );
      expect(
        notificationNavigationRequestFor(
            'record_reminder', 'dinner@202611072000'),
        const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'),
      );
    });

    test('運動のリマインダーは、プランタブを開く', () {
      expect(
        notificationNavigationRequestFor(
            'record_reminder', 'workout@202611071800'),
        const OpenPlanTab(),
      );
    });

    test('時刻の部分が無くても項目で決める', () {
      expect(notificationNavigationRequestFor('record_reminder', 'dinner'),
          const OpenRecordSheet(kind: RecordKind.meal, mealType: 'dinner'));
    });

    test('知らない項目・id なしは何もしない', () {
      expect(
        notificationNavigationRequestFor(
            'record_reminder', 'sleep@202611070700'),
        isNull,
      );
      expect(notificationNavigationRequestFor('record_reminder', null), isNull);
      expect(notificationNavigationRequestFor('record_reminder', ''), isNull);
    });

    test('ほかの通知（メッセージ・セッション・ヘルスケア同期エラー）はこれまでどおり何もしない', () {
      expect(notificationNavigationRequestFor('message', 'abc-123'), isNull);
      expect(
          notificationNavigationRequestFor('session_reminder', 'abc'), isNull);
      expect(
          notificationNavigationRequestFor('health_sync_error', null), isNull);
      expect(notificationNavigationRequestFor('unknown', 'dinner@202611072000'),
          isNull);
    });
  });
}
