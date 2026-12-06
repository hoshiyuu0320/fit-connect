import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:fit_connect_mobile/core/theme/app_theme.dart';
import 'package:fit_connect_mobile/shared/storage/storage_buckets.dart';
import 'package:fit_connect_mobile/shared/widgets/full_screen_image_viewer.dart';
import 'package:fit_connect_mobile/shared/widgets/storage_image.dart';

/// 拡大の画面（FullScreenImageViewer）の、端末のファイル（localFiles）のテスト。
/// 端末のファイルはテストの一時ファイル。ストレージの画像は Supabase を初期化していないので、
/// 署名 URL を読めずに失敗の面になる（StorageImage を作ったかどうかだけを見る）

/// 1×1 の PNG（端末のファイルにする本物のファイル）
const _png = <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0B, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x60, 0x00, 0x02, 0x00,
  0x00, 0x05, 0x00, 0x01, 0x7A, 0x5E, 0xAB, 0x3F, 0x00, 0x00, 0x00, 0x00,
  0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

late Directory _dir;

/// まだストレージに無い写真の値（上げる先のパス）と、その端末のファイル
const _localValue = 'user-1/pending-photo-1.jpg';
File get _localFile => File('${_dir.path}/pending-photo-1.jpg');

/// もうストレージにある写真の値
const _storedValue = 'user-1/stored.jpg';

/// 端末のファイル [file] を出す Image
Finder _fileImageOf(File file) => find.byWidgetPredicate(
      (w) =>
          w is Image &&
          w.image is FileImage &&
          (w.image as FileImage).file.path == file.path,
    );

/// 端末のファイルを出す Image（どのファイルでも）
Finder get _anyFileImage =>
    find.byWidgetPredicate((w) => w is Image && w.image is FileImage);

/// 値 [value] のストレージの画像
Finder _storageImageOf(String value) =>
    find.byWidgetPredicate((w) => w is StorageImage && w.value == value);

/// [viewer] を置く。端末のファイルは読み終えるまで進み具合の輪が回り続けるので、pumpAndSettle はしない
Future<void> _pumpViewer(
  WidgetTester tester,
  FullScreenImageViewer viewer,
) async {
  await tester.pumpWidget(
    MaterialApp(theme: AppTheme.lightTheme, home: viewer),
  );
  await tester.pump();
}

void main() {
  setUpAll(() {
    _dir = Directory.systemTemp.createTempSync('full_screen_image_viewer_test');
    _localFile.writeAsBytesSync(_png);
  });
  tearDownAll(() => _dir.deleteSync(recursive: true));

  group('FullScreenImageViewer（端末のファイル localFiles）', () {
    testWidgets('localFiles にある値は端末のファイルで出し、署名 URL を読まない（StorageImage を作らない）',
        (tester) async {
      await _pumpViewer(
        tester,
        FullScreenImageViewer(
          values: const [_localValue, _storedValue],
          bucket: StorageBuckets.messagePhotos,
          localFiles: {_localValue: _localFile},
        ),
      );

      expect(_fileImageOf(_localFile), findsOneWidget);
      expect(find.byType(StorageImage), findsNothing);
      // 端末のファイルでも、ピンチで拡大でき、ページ番号は今のまま
      expect(
        find.ancestor(
          of: _fileImageOf(_localFile),
          matching: find.byType(InteractiveViewer),
        ),
        findsOneWidget,
      );
      expect(find.text('1 / 2'), findsOneWidget);
    });

    testWidgets('localFiles に無い値は、今までどおりストレージの画像', (tester) async {
      await _pumpViewer(
        tester,
        FullScreenImageViewer(
          values: const [_localValue, _storedValue],
          bucket: StorageBuckets.messagePhotos,
          initialIndex: 1,
          localFiles: {_localValue: _localFile},
        ),
      );

      expect(_storageImageOf(_storedValue), findsOneWidget);
      expect(_anyFileImage, findsNothing);
      expect(find.text('2 / 2'), findsOneWidget);
    });

    testWidgets('localFiles を渡さなければ今のまま（すべてストレージの画像）', (tester) async {
      await _pumpViewer(
        tester,
        const FullScreenImageViewer(
          values: [_localValue],
          bucket: StorageBuckets.messagePhotos,
        ),
      );

      expect(_storageImageOf(_localValue), findsOneWidget);
      expect(_anyFileImage, findsNothing);
    });

    testWidgets('show に渡した localFiles が拡大の画面に渡る', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => FullScreenImageViewer.show(
                  context: context,
                  values: const [_localValue],
                  bucket: StorageBuckets.messagePhotos,
                  localFiles: {_localValue: _localFile},
                ),
                child: const Text('開く'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('開く'));
      // 開く動きの分だけ進める（ファイルを読み終えるまで進み具合の輪が回り続ける）
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(FullScreenImageViewer), findsOneWidget);
      expect(_fileImageOf(_localFile), findsOneWidget);
      expect(find.byType(StorageImage), findsNothing);
    });
  });
}
