import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/features/exercise_records/presentation/widgets/exercise_kind.dart';
import 'package:fit_connect_mobile/features/messages/utils/message_tag_parser.dart';
import 'package:fit_connect_mobile/features/quick_record/models/record_drafts.dart';
import 'package:fit_connect_mobile/features/record_reminders/domain/reminder_planner.dart';
import 'package:fit_connect_mobile/features/record_reminders/models/reminder_kind.dart';
import 'package:fit_connect_mobile/shared/utils/record_tags.dart';

/// parse-message-tags（supabase/functions/parse-message-tags/index.ts）がタグの文字列から読む値。
/// サーバーの parseTag・createMealRecord・createExerciseRecord・createWeightRecord と同じ読み方
/// （送るメッセージの tags はアプリの parseMessageTags が決め、サーバーはその先頭と同じタグとして読む）
({String fullTag, String category, String? detail, String rest}) _serverParse(
    String content) {
  final match = RegExp(r'#(食事|運動|体重)(?::(.+?))?(?:\s|$)').firstMatch(content)!;
  return (
    fullTag: match.group(0)!.trim(),
    category: match.group(1)!,
    detail: match.group(2),
    rest: content.replaceFirst(match.group(0)!, '').trim(),
  );
}

String _serverMealType(String content) =>
    _serverMealTypeOf(_serverParse(content).detail);

String _serverExerciseType(String content) =>
    _serverExerciseTypeOf(_serverParse(content).detail);

/// parse-message-tags の createMealRecord: タグの詳細（「:」のあと）から区分を決める
String _serverMealTypeOf(String? detail) {
  final text = detail ?? '';
  if (text.contains('朝')) return 'breakfast';
  if (text.contains('昼')) return 'lunch';
  if (text.contains('夕') || text.contains('晩')) return 'dinner';
  return 'snack';
}

/// parse-message-tags の createExerciseRecord: タグの詳細（「:」のあと）から種類を決める
/// （詳細があるときは本文からは推し量らない）
String _serverExerciseTypeOf(String? detail) {
  final text = detail ?? '';
  if (text.contains('筋トレ') || text.contains('筋肉')) {
    return 'strength_training';
  }
  if (text.contains('有酸素')) return 'cardio';
  if (text.contains('ランニング') || text.contains('走')) return 'running';
  if (text.contains('ウォーキング') || text.contains('歩')) return 'walking';
  if (text.contains('自転車') || text.contains('サイクリング')) return 'cycling';
  if (text.contains('水泳') || text.contains('プール')) return 'swimming';
  if (text.contains('ヨガ')) return 'yoga';
  if (text.contains('ピラティス')) return 'pilates';
  return 'other';
}

/// parse-message-tags の parseTagFromTags と同じ読み方（送った tags の 1 つ目を正とする）。
/// 記録のシートの「トレーナーにも送る」は tags を下書きから付けるので、サーバーはこちらで読む
/// （tags が空のときだけ、本文から読む parseTag にまわる）。
/// tags の 1 つ目が記録のタグの形でなければ null
({String category, String? detail, String rest})? _serverParseTags(
  List<String> tags,
  String content,
) {
  if (tags.isEmpty) return null;
  final fullTag = tags.first;
  final match = RegExp(r'^#(食事|運動|体重)(?::(.+))?$').firstMatch(fullTag);
  if (match == null) return null;
  return (
    category: match.group(1)!,
    detail: match.group(2),
    // JavaScript の String.prototype.replace（文字列）と同じく、最初の 1 か所だけ除く
    rest: content.replaceFirst(fullTag, '').trim(),
  );
}

double _serverWeight(String content) =>
    _serverWeightIn(_serverParse(content).rest);

int? _serverDuration(String content) =>
    _serverDurationIn(_serverParse(content).rest);

double? _serverCalories(String content) =>
    _serverCaloriesIn(_serverParse(content).rest);

/// parse-message-tags の createWeightRecord: タグを除いた残り（メモ）の最初の数値が体重
double _serverWeightIn(String rest) => double.parse(
    RegExp(r'(\d+\.?\d*)\s*(?:kg|キロ)?').firstMatch(rest)!.group(1)!);

/// parse-message-tags の createExerciseRecord: タグを除いた残り（メモ）の「分」の前の数値が時間
int? _serverDurationIn(String rest) {
  final match = RegExp(r'(\d+)\s*(?:分|min)').firstMatch(rest);
  return match == null ? null : int.parse(match.group(1)!);
}

/// parse-message-tags の createExerciseRecord: タグを除いた残り（メモ）の「kcal」などの前の数値が消費カロリー
double? _serverCaloriesIn(String rest) {
  final match =
      RegExp(r'(\d+\.?\d*)\s*(?:kcal|カロリー|キロカロリー|cal)', caseSensitive: false)
          .firstMatch(rest);
  return match == null ? null : double.parse(match.group(1)!);
}

void main() {
  group('parseWeightKg（20〜300、小数1桁まで）', () {
    test('範囲の端（20・300）と小数1桁は読む', () {
      expect(parseWeightKg('20'), 20);
      expect(parseWeightKg('300'), 300);
      expect(parseWeightKg('65.2'), 65.2);
      expect(parseWeightKg('65.0'), 65);
      expect(parseWeightKg('300.0'), 300);
    });

    test('範囲の外は null（19.9・300.1・0）', () {
      expect(parseWeightKg('19.9'), isNull);
      expect(parseWeightKg('300.1'), isNull);
      expect(parseWeightKg('0'), isNull);
    });

    test('小数2桁・小数点で終わる・小数点で始まる・空・全角は null', () {
      expect(parseWeightKg('65.25'), isNull);
      expect(parseWeightKg('65.'), isNull);
      expect(parseWeightKg('.5'), isNull);
      expect(parseWeightKg(''), isNull);
      expect(parseWeightKg('   '), isNull);
      expect(parseWeightKg('６５'), isNull);
      expect(parseWeightKg('６５．２'), isNull);
      expect(parseWeightKg('65.2kg'), isNull);
      expect(parseWeightKg('-65'), isNull);
      expect(parseWeightKg('6..5'), isNull);
    });

    test('前後の空白は除いて読む', () {
      expect(parseWeightKg(' 65.2 '), 65.2);
    });
  });

  group('parsePositiveInt（1 以上の整数）', () {
    test('1 以上の整数は読む（先頭の 0 も）', () {
      expect(parsePositiveInt('1'), 1);
      expect(parsePositiveInt('30'), 30);
      expect(parsePositiveInt('030'), 30);
      expect(parsePositiveInt(' 45 '), 45);
      expect(parsePositiveInt('2147483647'), 2147483647);
    });

    test('0・小数・符号・空・全角・DB の integer に入らない値は null', () {
      expect(parsePositiveInt('0'), isNull);
      expect(parsePositiveInt('00'), isNull);
      expect(parsePositiveInt('1.5'), isNull);
      expect(parsePositiveInt('30.'), isNull);
      expect(parsePositiveInt('-1'), isNull);
      expect(parsePositiveInt('+1'), isNull);
      expect(parsePositiveInt(''), isNull);
      expect(parsePositiveInt('   '), isNull);
      expect(parsePositiveInt('３０'), isNull);
      expect(parsePositiveInt('30分'), isNull);
      expect(parsePositiveInt('2147483648'), isNull);
      expect(parsePositiveInt('99999999999999999999'), isNull);
    });
  });

  group('defaultMealTypeAt（チャットの記録フォームと同じ境目）', () {
    String at(int hour, int minute) =>
        defaultMealTypeAt(DateTime(2026, 12, 6, hour, minute));

    test('5〜9時 breakfast・10〜14時 lunch・15〜19時 dinner・ほか snack', () {
      expect(at(4, 59), 'snack');
      expect(at(5, 0), 'breakfast');
      expect(at(9, 59), 'breakfast');
      expect(at(10, 0), 'lunch');
      expect(at(14, 59), 'lunch');
      expect(at(15, 0), 'dinner');
      expect(at(19, 59), 'dinner');
      expect(at(20, 0), 'snack');
      expect(at(0, 0), 'snack');
      expect(at(23, 59), 'snack');
    });

    test('UTC の時刻を渡されても端末の時刻で決める', () {
      final local = DateTime(2026, 12, 6, 7, 30);
      expect(defaultMealTypeAt(local.toUtc()), defaultMealTypeAt(local));
    });
  });

  group('下書き', () {
    test('文字は前後の空白を除き、空（空白だけ）なら null', () {
      expect(WeightDraft(weightKg: 65, note: '  朝イチ  ').note, '朝イチ');
      expect(WeightDraft(weightKg: 65, note: '').note, isNull);
      expect(WeightDraft(weightKg: 65, note: ' \n ').note, isNull);
      expect(WeightDraft(weightKg: 65, note: '　').note, isNull);
      expect(WeightDraft(weightKg: 65).note, isNull);
      expect(MealDraft(mealType: 'lunch', content: ' 定食 ').content, '定食');
      expect(MealDraft(mealType: 'lunch', content: ' ').content, isNull);
      expect(
        ExerciseDraft(exerciseType: 'cardio', content: ' ラン ').content,
        'ラン',
      );
      expect(
        ExerciseDraft(exerciseType: 'cardio', content: '').content,
        isNull,
      );
    });

    test('== と hashCode: 同じ値なら等しい（空白の違い・空と null は同じ）', () {
      expect(
        WeightDraft(weightKg: 65.2, note: ' 朝 '),
        WeightDraft(weightKg: 65.2, note: '朝'),
      );
      expect(
        WeightDraft(weightKg: 65.2, note: ' 朝 ').hashCode,
        WeightDraft(weightKg: 65.2, note: '朝').hashCode,
      );
      expect(
          WeightDraft(weightKg: 65.2, note: ''), WeightDraft(weightKg: 65.2));
      expect(
        MealDraft(mealType: 'dinner', content: 'カレー '),
        MealDraft(mealType: 'dinner', content: 'カレー'),
      );
      expect(
        MealDraft(mealType: 'dinner', content: 'カレー').hashCode,
        MealDraft(mealType: 'dinner', content: 'カレー ').hashCode,
      );
      final exercise = ExerciseDraft(
        exerciseType: 'strength_training',
        content: 'スクワット',
        minutes: 30,
        kcal: 200,
      );
      expect(
        exercise,
        ExerciseDraft(
          exerciseType: 'strength_training',
          content: ' スクワット',
          minutes: 30,
          kcal: 200,
        ),
      );
      expect(
        exercise.hashCode,
        ExerciseDraft(
          exerciseType: 'strength_training',
          content: 'スクワット',
          minutes: 30,
          kcal: 200,
        ).hashCode,
      );
    });

    test('== : 値が 1 つでも違えば等しくない', () {
      expect(WeightDraft(weightKg: 65.2), isNot(WeightDraft(weightKg: 65.3)));
      expect(
        WeightDraft(weightKg: 65.2, note: '朝'),
        isNot(WeightDraft(weightKg: 65.2, note: '夜')),
      );
      expect(WeightDraft(weightKg: 65.2, note: '朝'),
          isNot(WeightDraft(weightKg: 65.2)));
      expect(
        MealDraft(mealType: 'lunch', content: '定食'),
        isNot(MealDraft(mealType: 'dinner', content: '定食')),
      );
      expect(
        MealDraft(mealType: 'lunch', content: '定食'),
        isNot(MealDraft(mealType: 'lunch')),
      );
      final base = ExerciseDraft(
        exerciseType: 'strength_training',
        content: 'スクワット',
        minutes: 30,
        kcal: 200,
      );
      for (final other in [
        ExerciseDraft(
            exerciseType: 'cardio', content: 'スクワット', minutes: 30, kcal: 200),
        ExerciseDraft(
            exerciseType: 'strength_training',
            content: 'ランジ',
            minutes: 30,
            kcal: 200),
        ExerciseDraft(
            exerciseType: 'strength_training',
            content: 'スクワット',
            minutes: 31,
            kcal: 200),
        ExerciseDraft(
            exerciseType: 'strength_training', content: 'スクワット', minutes: 30),
      ]) {
        expect(base, isNot(other));
      }
      // 種類が違えば別物（体重と食事の下書きは等しくならない）
      expect(WeightDraft(weightKg: 65), isNot(MealDraft(mealType: 'lunch')));
    });
  });

  group('weightTagText', () {
    test('`#体重 65.2kg`、ひとことがあれば後ろに足す', () {
      expect(weightTagText(WeightDraft(weightKg: 65.2)), '#体重 65.2kg');
      expect(
        weightTagText(WeightDraft(weightKg: 65.2, note: '朝イチ')),
        '#体重 65.2kg 朝イチ',
      );
      expect(
        weightTagText(WeightDraft(weightKg: 62.4, note: ' 朝の計測。昨日より少し減りました ')),
        '#体重 62.4kg 朝の計測。昨日より少し減りました',
      );
      expect(
          weightTagText(WeightDraft(weightKg: 65.2, note: '  ')), '#体重 65.2kg');
    });

    test('数値は整数なら小数点を付けない（65.0 → 65）', () {
      expect(weightTagText(WeightDraft(weightKg: 65)), '#体重 65kg');
      expect(
          weightTagText(WeightDraft(weightKg: 65.0, note: '朝')), '#体重 65kg 朝');
      expect(weightTagText(WeightDraft(weightKg: 20)), '#体重 20kg');
      expect(weightTagText(WeightDraft(weightKg: 300)), '#体重 300kg');
    });

    test('読めるすべての値（20.0〜300.0 の 0.1 刻み）で、入れた数字のとおりの文字列になる', () {
      for (var tenths = 200; tenths <= 3000; tenths++) {
        final text = tenths % 10 == 0
            ? '${tenths ~/ 10}'
            : '${tenths ~/ 10}.${tenths % 10}';
        final kg = parseWeightKg(text);
        expect(kg, isNotNull, reason: text);
        final tag = weightTagText(WeightDraft(weightKg: kg!));
        expect(tag, '#体重 ${text}kg');
        // サーバーは同じ体重として読む（送るタグはアプリの parseMessageTags で決まる）
        expect(parseMessageTags(tag), ['#体重']);
        expect(_serverWeight(tag), kg, reason: tag);
      }
    });

    test('ひとことに数字があっても、サーバーは先頭の体重を読む', () {
      final tag = weightTagText(WeightDraft(weightKg: 64.8, note: '2回目の計測'));
      expect(tag, '#体重 64.8kg 2回目の計測');
      expect(_serverParse(tag).category, '体重');
      expect(_serverWeight(tag), 64.8);
    });
  });

  group('mealTagText', () {
    test('区分の名前は朝食・昼食・夕食・間食。内容があれば後ろに足す', () {
      expect(mealTagText(MealDraft(mealType: 'breakfast')), '#食事:朝食');
      expect(mealTagText(MealDraft(mealType: 'lunch')), '#食事:昼食');
      expect(mealTagText(MealDraft(mealType: 'dinner')), '#食事:夕食');
      expect(mealTagText(MealDraft(mealType: 'snack')), '#食事:間食');
      expect(
        mealTagText(MealDraft(mealType: 'breakfast', content: '鮭とごはん')),
        '#食事:朝食 鮭とごはん',
      );
      expect(
        mealTagText(MealDraft(mealType: 'lunch', content: ' 鶏むね肉のグリル定食 ')),
        '#食事:昼食 鶏むね肉のグリル定食',
      );
      expect(mealTagText(MealDraft(mealType: 'lunch', content: ' ')), '#食事:昼食');
    });

    test('サーバーは同じ区分として読む', () {
      for (final type in ['breakfast', 'lunch', 'dinner', 'snack']) {
        for (final content in [null, '鮭とごはん']) {
          final tag = mealTagText(MealDraft(mealType: type, content: content));
          expect(parseMessageTags(tag), [_serverParse(tag).fullTag]);
          expect(_serverParse(tag).category, '食事');
          expect(_serverMealType(tag), type, reason: tag);
          expect(_serverParse(tag).rest, content ?? '');
        }
      }
    });
  });

  group('exerciseTagText', () {
    test('種類の名前は筋トレ・有酸素', () {
      expect(exerciseFormTypes, ['strength_training', 'cardio']);
      expect(exerciseFormLabel('strength_training'), '筋トレ');
      expect(exerciseFormLabel('cardio'), '有酸素');
      expect(
        exerciseTagText(ExerciseDraft(exerciseType: 'strength_training')),
        '#運動:筋トレ',
      );
      expect(exerciseTagText(ExerciseDraft(exerciseType: 'cardio')), '#運動:有酸素');
    });

    test('内容・分・kcal は値があるものだけ、この順で足す', () {
      String tag({String? content, int? minutes, int? kcal}) =>
          exerciseTagText(ExerciseDraft(
            exerciseType: 'strength_training',
            content: content,
            minutes: minutes,
            kcal: kcal,
          ));

      expect(tag(content: 'スクワット', minutes: 30, kcal: 200),
          '#運動:筋トレ スクワット 30分 200kcal');
      expect(tag(content: 'スクワット'), '#運動:筋トレ スクワット');
      expect(tag(content: 'スクワット', minutes: 30), '#運動:筋トレ スクワット 30分');
      expect(tag(content: 'スクワット', kcal: 200), '#運動:筋トレ スクワット 200kcal');
      expect(tag(minutes: 30, kcal: 200), '#運動:筋トレ 30分 200kcal');
      expect(tag(minutes: 30), '#運動:筋トレ 30分');
      expect(tag(kcal: 200), '#運動:筋トレ 200kcal');
      expect(tag(content: '  ', minutes: 30), '#運動:筋トレ 30分');
      expect(
        exerciseTagText(ExerciseDraft(
          exerciseType: 'cardio',
          content: 'ランニング',
          minutes: 30,
          kcal: 250,
        )),
        '#運動:有酸素 ランニング 30分 250kcal',
      );
    });

    test('サーバーは同じ種類・時間・消費カロリーとして読む', () {
      for (final type in exerciseFormTypes) {
        final tag = exerciseTagText(ExerciseDraft(
          exerciseType: type,
          content: 'スクワット',
          minutes: 45,
          kcal: 320,
        ));
        expect(parseMessageTags(tag), [_serverParse(tag).fullTag]);
        expect(_serverParse(tag).category, '運動');
        expect(_serverExerciseType(tag), type, reason: tag);
        expect(_serverDuration(tag), 45);
        expect(_serverCalories(tag), 320);
      }
      final noValues =
          exerciseTagText(ExerciseDraft(exerciseType: 'cardio', content: 'ヨガ'));
      expect(_serverDuration(noValues), isNull);
      expect(_serverCalories(noValues), isNull);
    });

    test('ほかの種類（編集で残す種類）の名前は exerciseTypeLabel', () {
      expect(exerciseFormLabel('running'), 'ランニング');
      expect(exerciseFormLabel('walking'), 'ウォーキング');
      expect(exerciseFormLabel('other'), 'その他');
    });
  });

  group('メッセージのタグ（「トレーナーにも送る」の messages.tags）', () {
    test('体重は #体重（ひとことの有無によらない）。サーバーは本文の残りから同じ体重を読む', () {
      for (final draft in [
        WeightDraft(weightKg: 65.2),
        WeightDraft(weightKg: 65, note: '2回目の計測'),
      ]) {
        final tags = weightMessageTags(draft);
        expect(tags, ['#体重']);
        final server = _serverParseTags(tags, weightTagText(draft))!;
        expect(server.category, '体重');
        expect(server.detail, isNull);
        expect(_serverWeightIn(server.rest), draft.weightKg);
        expect(tagsCreateRecord(tags), isTrue);
        expect(reminderKindsFromTags(tags), {ReminderKind.weight});
      }
    });

    test('食事は区分の名前（朝食・昼食・夕食・間食）。サーバーは 4 つとも同じ区分として読み、内容をメモにする', () {
      const labels = {
        'breakfast': '朝食',
        'lunch': '昼食',
        'dinner': '夕食',
        'snack': '間食',
      };
      for (final MapEntry(key: type, value: label) in labels.entries) {
        final draft = MealDraft(mealType: type, content: '鮭とごはん');
        final tags = mealMessageTags(draft);
        expect(tags, ['#食事:$label']);
        final server = _serverParseTags(tags, mealTagText(draft))!;
        expect(server.category, '食事');
        expect(server.detail, label);
        expect(_serverMealTypeOf(server.detail), type, reason: label);
        expect(server.rest, '鮭とごはん');
        // 記録の連続の先取りも記録になるタグとして扱う
        expect(tagsCreateRecord(tags), isTrue);
      }
      // 内容が無くても同じタグ
      expect(mealMessageTags(MealDraft(mealType: 'lunch')), ['#食事:昼食']);
    });

    test('食事の区分は内容に左右されない（チャットの parseMessageTags は本文の「朝食」で朝食にする）', () {
      final draft = MealDraft(mealType: 'dinner', content: '朝食の残り');
      final text = mealTagText(draft);
      expect(text, '#食事:夕食 朝食の残り');
      // チャットの読み方（記録のシートは使わない）では朝食になってしまう
      expect(parseMessageTags(text), ['#食事:朝食']);

      final tags = mealMessageTags(draft);
      expect(tags, ['#食事:夕食']);
      final server = _serverParseTags(tags, text)!;
      expect(_serverMealTypeOf(server.detail), 'dinner');
      expect(server.rest, '朝食の残り');
      // リマインダーも夕食の分を止める
      expect(reminderKindsFromTags(tags), {ReminderKind.dinner});
    });

    test('運動は種類の名前（筋トレ・有酸素）。サーバーは 2 つとも同じ種類・時間・消費カロリーとして読む', () {
      const labels = {'strength_training': '筋トレ', 'cardio': '有酸素'};
      for (final MapEntry(key: type, value: label) in labels.entries) {
        final draft = ExerciseDraft(
          exerciseType: type,
          content: 'スクワット',
          minutes: 45,
          kcal: 320,
        );
        final tags = exerciseMessageTags(draft);
        expect(tags, ['#運動:$label']);
        final server = _serverParseTags(tags, exerciseTagText(draft))!;
        expect(server.category, '運動');
        expect(_serverExerciseTypeOf(server.detail), type, reason: label);
        expect(server.rest, 'スクワット 45分 320kcal');
        expect(_serverDurationIn(server.rest), 45);
        expect(_serverCaloriesIn(server.rest), 320);
        expect(tagsCreateRecord(tags), isTrue);
      }
      // 内容・時間・消費カロリーが無くても同じタグ
      expect(
        exerciseMessageTags(ExerciseDraft(exerciseType: 'cardio')),
        ['#運動:有酸素'],
      );
    });

    test('運動の種類も内容に左右されない（チャットの parseMessageTags は本文の「筋トレ」「完了」で決める）', () {
      String serverType(ExerciseDraft draft) => _serverExerciseTypeOf(
            _serverParseTags(
              exerciseMessageTags(draft),
              exerciseTagText(draft),
            )!
                .detail,
          );

      final cardio = ExerciseDraft(
        exerciseType: 'cardio',
        content: '筋トレのあとにバイク',
        minutes: 20,
      );
      expect(parseMessageTags(exerciseTagText(cardio)), ['#運動:筋トレ']);
      expect(exerciseMessageTags(cardio), ['#運動:有酸素']);
      expect(serverType(cardio), 'cardio');

      final strength =
          ExerciseDraft(exerciseType: 'strength_training', content: '脚のメニュー完了');
      expect(parseMessageTags(exerciseTagText(strength)), ['#運動:完了']);
      expect(exerciseMessageTags(strength), ['#運動:筋トレ']);
      expect(serverType(strength), 'strength_training');
    });

    test('フォームに無い種類（編集で残す種類）の名前でも、サーバーは同じ種類として読む', () {
      for (final type in [
        'walking',
        'running',
        'cycling',
        'swimming',
        'yoga',
        'pilates',
        'other',
      ]) {
        final tags = exerciseMessageTags(ExerciseDraft(exerciseType: type));
        expect(tags, ['#運動:${exerciseTypeLabel(type)}']);
        expect(
          _serverExerciseTypeOf(_serverParseTags(tags, tags.single)!.detail),
          type,
          reason: tags.single,
        );
      }
    });
  });
}
