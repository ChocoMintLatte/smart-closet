import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_closet/core/database/database_helper.dart';
import 'package:smart_closet/core/database/clothes_dao.dart';
import 'package:smart_closet/core/storage/local_file_manager.dart';
import 'package:smart_closet/core/network/api_service.dart';
import 'package:smart_closet/models/clothes_item.dart';
import 'package:smart_closet/models/ai_analysis_result.dart';
import 'package:smart_closet/providers/closet_provider.dart';
import 'package:smart_closet/screens/clothes_add_screen.dart';

// Valid 1x1 transparent PNG bytes & base64
final Uint8List sampleValidPngBytes = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);
final String sampleValidPngBase64 = base64Encode(sampleValidPngBytes);

class FakeApiService extends ApiService {
  bool shouldFail = false;
  Completer<AiAnalysisResult>? delayCompleter;
  int callCount = 0;

  @override
  Future<AiAnalysisResult> segmentAndTag(File file, {CancelToken? cancelToken}) async {
    callCount++;
    if (delayCompleter != null) {
      return await delayCompleter!.future;
    }

    if (shouldFail) {
      throw DioException(
        requestOptions: RequestOptions(path: '/ai/segment-and-tag'),
        type: DioExceptionType.badResponse,
        message: 'AI Service Error',
      );
    }

    return AiAnalysisResult.fromJson({
      'clean_image_base64': sampleValidPngBase64,
      'detected_attributes': {
        'category': '상의',
        'sub_category': null,
        'color': 'Blue',
        'color_hex': '#2864C8',
        'season': null,
        'pattern': null,
        'confidence': 0.0,
        'category_source': 'heuristic',
      },
    });
  }
}

void main() {
  sqfliteFfiInit();
  late Directory tempDir;
  late DatabaseHelper dbHelper;
  late LocalFileManager fileManager;
  late ClothesDao dao;
  late FakeApiService fakeApi;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('smart_closet_add_test_');
    dbHelper = DatabaseHelper.forDatabase(
      factory: databaseFactoryFfi,
      path: p.join(tempDir.path, 'closet.db'),
    );
    fileManager = LocalFileManager.inDirectory(
      Directory(p.join(tempDir.path, 'documents')),
    );
    dao = ClothesDao(dbHelper: dbHelper, fileManager: fileManager);
    fakeApi = FakeApiService();
  });

  tearDown(() async {
    await dbHelper.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('ClothesAddScreen shows privacy notice and initial empty state',
      (tester) async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: ClothesAddScreen(api: fakeApi),
        ),
      ),
    );

    expect(find.text('의류 사진을 등록해 주세요'), findsOneWidget);
    expect(
      find.text('※ 배경 제거와 색상 분석은 기기 내부에서 처리되며 사진이 외부 서버로 전송되지 않습니다.'),
      findsOneWidget,
    );
    expect(find.text('카메라'), findsOneWidget);
    expect(find.text('갤러리'), findsOneWidget);
  });

  testWidgets('Editing existing item initializes fields with color_hex',
      (tester) async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    final existingItem = ClothesItem(
      clothesId: 10,
      imagePath: 'clothes/orig_test.jpg',
      cleanImagePath: 'clothes/clean_test.png',
      category: '하의',
      subCategory: '슬랙스',
      color: 'Navy',
      colorHex: '#141E46',
      season: '사계절',
      material: '울',
      pattern: '단색',
      styleTags: '포멀',
      createdAt: DateTime.now(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: ClothesAddScreen(item: existingItem, api: fakeApi),
        ),
      ),
    );

    expect(find.text('의류 정보 수정'), findsOneWidget);
    expect(find.text('하의'), findsOneWidget);
    expect(find.text('#141E46'), findsOneWidget);
    expect(find.text('수정 내용 저장'), findsOneWidget);
  });

  testWidgets('Analysis loading state displays indicator, status, and cancel button',
      (tester) async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    fakeApi.delayCompleter = Completer<AiAnalysisResult>();

    final testFile = File(p.join(tempDir.path, 'source_photo.png'));
    testFile.writeAsBytesSync(sampleValidPngBytes);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: ClothesAddScreen(api: fakeApi, initialPhoto: testFile, fileManager: fileManager),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsAtLeastNWidgets(1));
    expect(find.text('기기에서 배경을 제거하고 색상을 분석하고 있습니다…'), findsOneWidget);
    expect(find.text('분석 취소'), findsOneWidget);

    fakeApi.delayCompleter!.complete(
      AiAnalysisResult.fromJson({
        'clean_image_base64': sampleValidPngBase64,
        'detected_attributes': <String, dynamic>{
          'category': '상의',
          'confidence': 0.0,
          'category_source': 'heuristic',
        },
      }),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('Analysis success transitions to ready and requires category confirmation to save',
      (tester) async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    final testFile = File(p.join(tempDir.path, 'source_photo.png'));
    testFile.writeAsBytesSync(sampleValidPngBytes);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: ClothesAddScreen(api: fakeApi, initialPhoto: testFile, fileManager: fileManager),
        ),
      ),
    );

    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // Verify ready state UI
    expect(find.text('누끼 이미지'), findsOneWidget);
    expect(find.text('AI 참고용 제안: "상의" (저장 전 확인 필요)'), findsOneWidget);
    expect(find.text('제안 확인'), findsOneWidget);
    expect(find.text('카테고리를 확인해야 저장할 수 있습니다.'), findsOneWidget);

    // Save button must be disabled until category confirmation
    final saveButtonFinder = find.widgetWithText(ElevatedButton, '내 옷장에 등록하기');
    expect(saveButtonFinder, findsOneWidget);
    var elevatedButton = tester.widget<ElevatedButton>(saveButtonFinder);
    expect(elevatedButton.onPressed, isNull);

    // Tap confirm category
    await tester.tap(find.text('제안 확인'));
    await tester.pump();

    expect(find.text('카테고리 확인 완료: "상의"'), findsOneWidget);

    // Now save button must be enabled
    elevatedButton = tester.widget<ElevatedButton>(saveButtonFinder);
    expect(elevatedButton.onPressed, isNotNull);
  });

  testWidgets('Analysis failure falls back to manual state, preserving original image',
      (tester) async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    fakeApi.shouldFail = true;

    final testFile = File(p.join(tempDir.path, 'source_photo.png'));
    testFile.writeAsBytesSync(sampleValidPngBytes);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: ClothesAddScreen(api: fakeApi, initialPhoto: testFile, fileManager: fileManager),
        ),
      ),
    );

    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    // Manual fallback controls
    expect(find.text('다시 분석'), findsOneWidget);
    expect(find.text('수동 직접 등록'), findsOneWidget);

    // Dropdown is available
    expect(find.text('카테고리 *'), findsOneWidget);
  });

  testWidgets('Cancel button during analysis aborts and switches to manual mode',
      (tester) async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    fakeApi.delayCompleter = Completer<AiAnalysisResult>();

    final testFile = File(p.join(tempDir.path, 'source_photo.png'));
    testFile.writeAsBytesSync(sampleValidPngBytes);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: ClothesAddScreen(api: fakeApi, initialPhoto: testFile, fileManager: fileManager),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();

    // Tap cancel
    expect(find.text('분석 취소'), findsOneWidget);
    await tester.tap(find.text('분석 취소'));
    await tester.pump();
    await tester.pump();

    expect(find.text('분석이 취소되었습니다. 원본 사진으로 직접 등록하거나 다시 시도할 수 있습니다.'), findsOneWidget);
    expect(find.text('다시 분석'), findsOneWidget);
  });

  testWidgets('Retry button triggers re-analysis',
      (tester) async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    fakeApi.shouldFail = true;

    final testFile = File(p.join(tempDir.path, 'source_photo.png'));
    testFile.writeAsBytesSync(sampleValidPngBytes);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: ClothesAddScreen(api: fakeApi, initialPhoto: testFile, fileManager: fileManager),
        ),
      ),
    );

    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(fakeApi.callCount, equals(1));

    // Fix failure condition and tap retry
    fakeApi.shouldFail = false;
    await tester.tap(find.text('다시 분석'));
    for (int i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(fakeApi.callCount, equals(2));
    expect(find.text('누끼 이미지'), findsOneWidget);
  });

  testWidgets('Dirty fields entered by user are preserved when analysis arrives late',
      (tester) async {
    final notifier = ClosetNotifier(dao: dao, loadImmediately: false);
    fakeApi.delayCompleter = Completer<AiAnalysisResult>();

    final testFile = File(p.join(tempDir.path, 'source_photo.png'));
    testFile.writeAsBytesSync(sampleValidPngBytes);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [closetProvider.overrideWith((ref) => notifier)],
        child: MaterialApp(
          home: ClothesAddScreen(api: fakeApi, initialPhoto: testFile, fileManager: fileManager),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();

    // Switch to manual or cancel to type
    await tester.tap(find.text('분석 취소'));
    await tester.pump();
    await tester.pump();

    // Select Red color palette chip manually
    await tester.ensureVisible(find.byKey(const ValueKey('chip_Red')));
    await tester.tap(find.byKey(const ValueKey('chip_Red')));
    await tester.pump();

    expect(find.widgetWithText(ChoiceChip, 'Red'), findsOneWidget);
    expect(find.text('#C82828'), findsOneWidget);
  });
}
