import 'package:flutter/material.dart';
import 'package:flutter/widget_previews.dart';

import 'package:fit_connect_mobile/core/theme/app_spacing.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc.dart';
import 'package:fit_connect_mobile/shared/widgets/fc/fc_previews.dart';

/// 記録のシートの「トレーナーにも送る」（フェーズ10.2 設計 §4.7）。
///
/// `FcListRow.toggle` の形（行のどこを押しても切り替わる）。説明（caption）は状態で切り替える:
/// - オフ「トレーナーの記録の画面には出ます。通知はしません」
/// - オン「メッセージとして送ります。トレーナーに通知が届きます」
/// - [enabled] が false（過去の日時を選んでいる）「過去の日時の記録は送れません」（押せない）
///
/// 読み上げは「トレーナーにも送る、（説明）」とスイッチのオン・オフ。
/// 担当トレーナーが分からないとき・編集のときは出さない（呼び出し側）
class TrainerShareToggle extends StatelessWidget {
  const TrainerShareToggle({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
  });

  /// オンならメッセージとしても送る（初期値は毎回オフ。設計 D6）
  final bool value;

  final ValueChanged<bool> onChanged;

  /// false なら押せない（過去の日時を選んでいるとき）
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final caption = !enabled
        ? '過去の日時の記録は送れません'
        : (value ? 'メッセージとして送ります。トレーナーに通知が届きます' : 'トレーナーの記録の画面には出ます。通知はしません');

    return FcListRow.toggle(
      title: 'トレーナーにも送る',
      caption: caption,
      value: value,
      onChanged: enabled ? onChanged : null,
    );
  }
}

// ============================================
// Previews
// ============================================

/// オフ・オン・押せないの 3 つを並べる（オフ・オンは押して切り替えられる）
class _PreviewToggles extends StatefulWidget {
  const _PreviewToggles();

  @override
  State<_PreviewToggles> createState() => _PreviewTogglesState();
}

class _PreviewTogglesState extends State<_PreviewToggles> {
  bool _off = false;
  bool _on = true;

  @override
  Widget build(BuildContext context) {
    final horizontal = AppSpacing.pageHorizontalOf(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.symmetric(
            horizontal: horizontal,
            vertical: AppSpacing.xxl,
          ),
          children: [
            FcRowsCard(
              children: [
                TrainerShareToggle(
                  value: _off,
                  onChanged: (v) => setState(() => _off = v),
                ),
                TrainerShareToggle(
                  value: _on,
                  onChanged: (v) => setState(() => _on = v),
                ),
                TrainerShareToggle(
                  value: false,
                  enabled: false,
                  onChanged: (_) {},
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

@Preview(name: 'TrainerShareToggle - オフ・オン・押せない')
Widget previewTrainerShareToggle() => const FcPreviewApp(
      brightness: Brightness.light,
      home: _PreviewToggles(),
    );

@Preview(name: 'TrainerShareToggle - ダーク')
Widget previewTrainerShareToggleDark() => const FcPreviewApp(
      brightness: Brightness.dark,
      home: _PreviewToggles(),
    );

@Preview(name: 'TrainerShareToggle - 文字 2.0')
Widget previewTrainerShareToggleLargeText() => const FcPreviewApp(
      brightness: Brightness.light,
      textScale: 2.0,
      home: _PreviewToggles(),
    );
