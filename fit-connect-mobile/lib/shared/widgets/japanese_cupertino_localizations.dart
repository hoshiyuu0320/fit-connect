import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;

/// ホイール（`CupertinoDatePicker`）の文字と読み上げを日本語にする上書き。
///
/// MaterialApp にローカライズの設定が無く、既定（英語）のままだと、ホイールは「Today」
/// 「Fri Dec 5」と出て、時・分は「20 o'clock」「30 minutes」と読まれる。
/// 使う所で `Localizations.override` に [JapaneseCupertinoLocalizations.delegate] を渡す:
///
/// ```dart
/// Localizations.override(
///   context: context,
///   delegates: const [JapaneseCupertinoLocalizations.delegate],
///   child: CupertinoDatePicker(...),
/// )
/// ```
///
/// - 時・分の読み上げ: 「20時」「30分」（記録のリマインダーの時刻のシートと、記録の日時を選ぶシート）
/// - 日付の列（日付と時刻のホイール）: 今日は「今日」、ほかの日は「12月5日(金)」（半角のかっこ）
/// - 数字の書き方（「20」「05」）と、列の並び（日付・時・分）は既定のまま
class JapaneseCupertinoLocalizations extends DefaultCupertinoLocalizations {
  const JapaneseCupertinoLocalizations();

  /// `Localizations.override` に渡す delegate
  static const LocalizationsDelegate<CupertinoLocalizations> delegate =
      _JapaneseCupertinoLocalizationsDelegate();

  /// 曜日（`DateTime.weekday` の 1 = 月曜 〜 7 = 日曜）
  static const List<String> _weekdays = ['月', '火', '水', '木', '金', '土', '日'];

  @override
  String datePickerHourSemanticsLabel(int hour) => '$hour時';

  @override
  String datePickerMinuteSemanticsLabel(int minute) => '$minute分';

  /// 日付の列の1項目。「12月5日(金)」（列の幅を詰めるため、かっこは半角）
  @override
  String datePickerMediumDate(DateTime date) =>
      '${date.month}月${date.day}日(${_weekdays[date.weekday - DateTime.monday]})';

  /// 日付の列の今日
  @override
  String get todayLabel => '今日';
}

class _JapaneseCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _JapaneseCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      SynchronousFuture<CupertinoLocalizations>(
        const JapaneseCupertinoLocalizations(),
      );

  @override
  bool shouldReload(_JapaneseCupertinoLocalizationsDelegate old) => false;
}
