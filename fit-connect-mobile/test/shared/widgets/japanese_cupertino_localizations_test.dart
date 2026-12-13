import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/shared/widgets/japanese_cupertino_localizations.dart';

/// ホイールの文字と読み上げを日本語にする上書きのテスト
void main() {
  const labels = JapaneseCupertinoLocalizations();

  test('日付の列は「12月5日(金)」（半角のかっこ・曜日は日本語）', () {
    // 2025年12月1日（月）〜7日（日）
    const expected = [
      '12月1日(月)',
      '12月2日(火)',
      '12月3日(水)',
      '12月4日(木)',
      '12月5日(金)',
      '12月6日(土)',
      '12月7日(日)',
    ];
    for (var day = 1; day <= 7; day++) {
      expect(
        labels.datePickerMediumDate(DateTime(2025, 12, day, 19, 30)),
        expected[day - 1],
      );
    }
    expect(labels.datePickerMediumDate(DateTime(2026, 1, 10)), '1月10日(土)');
  });

  test('日付の列の今日は「今日」', () {
    expect(labels.todayLabel, '今日');
  });

  test('時・分の読み上げは「20時」「30分」', () {
    expect(labels.datePickerHourSemanticsLabel(20), '20時');
    expect(labels.datePickerHourSemanticsLabel(0), '0時');
    expect(labels.datePickerMinuteSemanticsLabel(30), '30分');
    expect(labels.datePickerMinuteSemanticsLabel(5), '5分');
  });

  test('数字の書き方は既定のまま（リマインダーの時刻のホイールの見た目を変えない）', () {
    const defaults = DefaultCupertinoLocalizations();
    for (final hour in [0, 7, 20]) {
      expect(labels.datePickerHour(hour), defaults.datePickerHour(hour));
    }
    for (final minute in [0, 5, 30]) {
      expect(
          labels.datePickerMinute(minute), defaults.datePickerMinute(minute));
    }
    expect(labels.datePickerDateTimeOrder, defaults.datePickerDateTimeOrder);
  });

  test('delegate はどの言語でも使え、同期で読み込む', () {
    const delegate = JapaneseCupertinoLocalizations.delegate;
    expect(delegate.isSupported(const Locale('en')), isTrue);
    expect(delegate.isSupported(const Locale('ja')), isTrue);
    final loaded = delegate.load(const Locale('en'));
    expect(loaded, isA<SynchronousFuture<CupertinoLocalizations>>());
    expect(delegate.shouldReload(delegate), isFalse);
  });

  testWidgets('Localizations.override で、その下だけ日本語になる', (tester) async {
    late CupertinoLocalizations outside;
    late CupertinoLocalizations inside;
    await tester.pumpWidget(
      CupertinoApp(
        home: Builder(
          builder: (context) {
            outside = CupertinoLocalizations.of(context);
            return Localizations.override(
              context: context,
              delegates: const [JapaneseCupertinoLocalizations.delegate],
              child: Builder(
                builder: (context) {
                  inside = CupertinoLocalizations.of(context);
                  return const SizedBox.shrink();
                },
              ),
            );
          },
        ),
      ),
    );

    expect(inside.todayLabel, '今日');
    expect(inside.datePickerHourSemanticsLabel(20), '20時');
    expect(outside.todayLabel, isNot('今日'));
  });
}
