import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../core/constants/app_colors.dart';
import '../core/network/api_service.dart';
import '../core/storage/local_file_manager.dart';
import '../core/storage/clothes_image_draft.dart';
import '../models/clothes_item.dart';
import '../models/ai_analysis_result.dart';
import '../providers/closet_provider.dart';
import '../widgets/clothes_image_widget.dart';
import '../widgets/color_palette_selector.dart';
import '../widgets/tag_chip.dart';

enum AddScreenState {
  idle,
  preparing,
  analyzing,
  ready,
  manual,
  saving,
}

class ClothesAddScreen extends ConsumerStatefulWidget {
  final ClothesItem? item;
  final ApiService? api;
  final File? initialPhoto;
  final ImagePicker? picker;
  final LocalFileManager? fileManager;

  const ClothesAddScreen({
    super.key,
    this.item,
    this.api,
    this.initialPhoto,
    this.picker,
    this.fileManager,
  });

  @override
  ConsumerState<ClothesAddScreen> createState() => _ClothesAddScreenState();
}

class _ClothesAddScreenState extends ConsumerState<ClothesAddScreen> {
  late final ImagePicker _picker = widget.picker ?? ImagePicker();
  late final LocalFileManager _files =
      widget.fileManager ?? LocalFileManager.instance;
  late final ApiService _api;
  late final ClothesImageDraft _draft;

  AddScreenState _state = AddScreenState.idle;
  int _requestGeneration = 0;
  CancelToken? _cancelToken;
  int _formVersion = 0;

  String? _originalPath;
  String? _cleanPath;
  bool _showCleanPreview = true;

  String _category = '상의';
  bool _categoryConfirmed = false;
  String? _suggestedCategory;

  String _subCategory = '';
  String _color = '';
  String? _colorHex;
  String _season = '사계절';
  String _material = '';
  String _pattern = '';
  String _styleTags = '';

  final Set<String> _dirtyFields = {};
  String? _statusMessage;

  static const _categories = ['상의', '하의', '아우터', '신발', '액세서리', '원피스'];
  static const _seasons = ['봄', '여름', '가을', '겨울', '사계절'];

  bool get _editing => widget.item != null;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? apiService;
    _draft = ClothesImageDraft(_files);

    final item = widget.item;
    if (item != null) {
      _originalPath = item.imagePath;
      _cleanPath = item.cleanImagePath;
      _category = item.category;
      _categoryConfirmed = true;
      _subCategory = item.subCategory ?? '';
      _color = item.color ?? '';
      _colorHex = item.colorHex;
      _season = item.season ?? '사계절';
      _material = item.material ?? '';
      _pattern = item.pattern ?? '';
      _styleTags = item.styleTags ?? '';
      _state = AddScreenState.ready;
    } else {
      _categoryConfirmed = false;
    }

    if (widget.item == null && widget.initialPhoto != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _onPhotoSelected(widget.initialPhoto!);
        }
      });
    }
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    _requestGeneration++;
    unawaited(_draft.dispose().catchError((Object e) {
      debugPrint('Draft photo cleanup failed: $e');
    }));
    super.dispose();
  }

  void _message(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    if (_state == AddScreenState.preparing ||
        _state == AddScreenState.analyzing ||
        _state == AddScreenState.saving) {
      return;
    }

    final prevState = _state;
    setState(() {
      _state = AddScreenState.preparing;
      _statusMessage = '사진을 준비하고 있습니다…';
    });

    try {
      final picked = await _picker.pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );

      if (picked == null) {
        if (mounted) {
          setState(() {
            _state = prevState;
            _statusMessage = null;
          });
        }
        return;
      }

      await _onPhotoSelected(File(picked.path), prevState: prevState);
    } catch (e) {
      if (mounted) {
        setState(() {
          _state = _originalPath != null
              ? AddScreenState.manual
              : AddScreenState.idle;
          _statusMessage = null;
        });
        _message('사진을 준비하지 못했습니다: $e');
      }
    }
  }

  Future<void> _onPhotoSelected(File sourceFile,
      {AddScreenState prevState = AddScreenState.idle}) async {
    final newOriginal = await _draft.saveOriginal(sourceFile);
    if (!mounted || newOriginal == null) {
      if (mounted) {
        setState(() {
          _state = prevState;
          _statusMessage = null;
        });
        _message('사진을 저장하지 못했습니다.');
      }
      return;
    }

    // Remove previous files if any were registered in this draft
    if (_originalPath != null && _originalPath != newOriginal) {
      await _draft.remove(_originalPath!);
    }
    if (_cleanPath != null) {
      await _draft.remove(_cleanPath!);
    }

    setState(() {
      _originalPath = newOriginal;
      _cleanPath = null;
      _showCleanPreview = true;
      _dirtyFields.clear();
      _category = '상의';
      _categoryConfirmed = false;
      _suggestedCategory = null;
      _subCategory = '';
      _color = '';
      _colorHex = null;
      _season = '사계절';
      _material = '';
      _pattern = '';
      _styleTags = '';
      _formVersion++;
    });

    await _startAnalysis(newOriginal);
  }

  Future<void> _startAnalysis(String originalRelativePath) async {
    final currentGen = ++_requestGeneration;
    final token = CancelToken();
    _cancelToken = token;

    setState(() {
      _state = AddScreenState.analyzing;
      _statusMessage = '기기에서 배경을 제거하고 색상을 분석하고 있습니다…';
    });

    try {
      final file = await _files.resolveFile(originalRelativePath);
      if (file == null || !file.existsSync()) {
        throw StateError('Original image file not found in sandbox');
      }

      final AiAnalysisResult result =
          await _api.segmentAndTag(file, cancelToken: token);

      if (_requestGeneration != currentGen || !mounted) {
        return;
      }

      // Save clean transparent PNG safely (handles decode or file errors)
      String? cleanPath;
      try {
        cleanPath = await _draft.saveClean(result.cleanImageBase64);
      } catch (e) {
        cleanPath = null;
        if (_requestGeneration == currentGen && mounted) {
          _message('배경 제거 이미지 저장에 실패하여 원본 사진으로 수동 등록합니다.');
        }
      }

      if (_requestGeneration != currentGen || !mounted) {
        if (cleanPath != null) {
          await _draft.remove(cleanPath);
        }
        return;
      }

      final attrs = result.detectedAttributes;

      setState(() {
        _cleanPath = cleanPath;
        _showCleanPreview = cleanPath != null;
        _state =
            cleanPath != null ? AddScreenState.ready : AddScreenState.manual;
        _statusMessage = null;

        // Apply attributes without overwriting user-edited fields
        if (!_dirtyFields.contains('category')) {
          if (attrs.category != null && _categories.contains(attrs.category)) {
            _suggestedCategory = attrs.category;
            // User must explicitly confirm category; do not auto-confirm
          } else {
            _suggestedCategory = null;
          }
        }

        if (!_dirtyFields.contains('color')) {
          if (attrs.color != null && attrs.color!.isNotEmpty) {
            _color = attrs.color!;
          }
          if (attrs.colorHex != null && attrs.colorHex!.isNotEmpty) {
            _colorHex = attrs.colorHex;
          }
        }

        if (!_dirtyFields.contains('season')) {
          if (attrs.season != null && _seasons.contains(attrs.season)) {
            _season = attrs.season!;
          }
        }

        _formVersion++;
      });
    } on DioException catch (e) {
      if (_requestGeneration != currentGen || !mounted) return;

      if (CancelToken.isCancel(e)) {
        setState(() {
          _state = AddScreenState.manual;
          _statusMessage =
              '분석이 취소되었습니다. 원본 사진으로 직접 등록하거나 다시 시도할 수 있습니다.';
        });
        _message('분석이 취소되었습니다.');
      } else {
        setState(() {
          _state = AddScreenState.manual;
          _statusMessage =
              'AI 분석을 완료하지 못했습니다. 원본 사진으로 직접 등록하거나 다시 시도할 수 있습니다.';
        });
        _message('AI 분석에 실패했습니다. 원본 사진으로 등록할 수 있습니다.');
      }
    } on FormatException catch (e) {
      if (_requestGeneration != currentGen || !mounted) return;
      setState(() {
        _state = AddScreenState.manual;
        _statusMessage = e.message;
      });
      _message(e.message);
    } catch (e) {
      if (_requestGeneration != currentGen || !mounted) return;
      setState(() {
        _state = AddScreenState.manual;
        _statusMessage =
            'AI 분석 중 오류가 발생했습니다. 원본 사진으로 직접 등록하거나 다시 시도할 수 있습니다.';
      });
      _message('분석 오류: $e');
    }
  }

  void _cancelAnalysis() {
    if (_state == AddScreenState.analyzing) {
      _cancelToken?.cancel('User cancelled analysis');
      _requestGeneration++;
      setState(() {
        _state = AddScreenState.manual;
        _statusMessage =
            '분석이 취소되었습니다. 원본 사진으로 직접 등록하거나 다시 시도할 수 있습니다.';
      });
    }
  }

  Future<void> _retryAnalysis() async {
    if (_originalPath == null) return;
    await _startAnalysis(_originalPath!);
  }

  void _onColorSelected(String name, String hex) {
    setState(() {
      _color = name;
      _colorHex = hex;
      _dirtyFields.add('color');
      _formVersion++;
    });
  }

  String? _optional(String value) => value.trim().isEmpty ? null : value.trim();

  Future<void> _save() async {
    if (_state == AddScreenState.saving || _originalPath == null) return;

    final previousState = _state;
    setState(() => _state = AddScreenState.saving);

    final previous = widget.item;
    final item = ClothesItem(
      clothesId: previous?.clothesId ?? 0,
      imagePath: _originalPath!,
      cleanImagePath: _cleanPath,
      category: _category,
      subCategory: _optional(_subCategory),
      color: _optional(_color),
      colorHex: _colorHex,
      season: _season,
      material: _optional(_material),
      pattern: _optional(_pattern),
      styleTags: _optional(_styleTags),
      createdAt: previous?.createdAt ?? DateTime.now(),
    );

    final notifier = ref.read(closetProvider.notifier);
    final success = _editing
        ? await notifier.updateClothes(item)
        : await notifier.addClothesItem(item);

    if (success) {
      _draft.commit();
    }

    if (!mounted) return;

    if (success) {
      _message(_editing ? '의류 정보를 수정했습니다.' : '로컬 옷장에 등록했습니다.');
      Navigator.pop(context, true);
    } else {
      setState(() {
        _state = previousState == AddScreenState.manual
            ? AddScreenState.manual
            : (_cleanPath != null
                ? AddScreenState.ready
                : AddScreenState.manual);
      });
      _message(
        ref.read(closetProvider).errorMessage ??
            '저장하지 못했습니다. 다시 시도해 주세요.',
      );
    }
  }

  Widget _textField(
    String label,
    String value,
    ValueChanged<String> onChanged, {
    String? fieldKey,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextFormField(
          initialValue: value,
          decoration: InputDecoration(labelText: label),
          onChanged: (v) {
            if (fieldKey != null) _dirtyFields.add(fieldKey);
            onChanged(v);
          },
          enabled: _state != AddScreenState.saving &&
              _state != AddScreenState.analyzing,
        ),
      );

  Widget _buildStateBanner() {
    IconData icon;
    Color bg;
    Color border;
    Color textColor;
    String title;
    String desc;

    switch (_state) {
      case AddScreenState.idle:
        icon = Icons.camera_alt_outlined;
        bg = const Color(0xFFF1F5F9);
        border = const Color(0xFFCBD5E1);
        textColor = const Color(0xFF334155);
        title = '사진 대기';
        desc = '카메라 촬영 또는 갤러리 선택';
        break;
      case AddScreenState.preparing:
        icon = Icons.hourglass_top_rounded;
        bg = const Color(0xFFEFF6FF);
        border = const Color(0xFFBFDBFE);
        textColor = const Color(0xFF1D4ED8);
        title = '사진 준비';
        desc = '선택한 이미지 전처리 중';
        break;
      case AddScreenState.analyzing:
        icon = Icons.auto_awesome_rounded;
        bg = const Color(0xFFEFF6FF);
        border = const Color(0xFFBFDBFE);
        textColor = const Color(0xFF1D4ED8);
        title = 'AI 분석 진행 중';
        desc = '배경 분리 및 색상 자동 분석';
        break;
      case AddScreenState.ready:
        icon = Icons.check_circle_outline_rounded;
        bg = const Color(0xFFF0FDF4);
        border = const Color(0xFFBBF7D0);
        textColor = const Color(0xFF15803D);
        title = '속성 확인 및 보정';
        desc = _cleanPath != null ? '배경 제거 완료' : '속성을 확인해 주세요';
        break;
      case AddScreenState.manual:
        icon = Icons.edit_note_rounded;
        bg = const Color(0xFFFFFBEB);
        border = const Color(0xFFFDE68A);
        textColor = const Color(0xFFB45309);
        title = '수동 등록 모드';
        desc = '직접 속성 입력 및 보정';
        break;
      case AddScreenState.saving:
        icon = Icons.save_outlined;
        bg = const Color(0xFFF5F3FF);
        border = const Color(0xFFDDD6FE);
        textColor = const Color(0xFF6D28D9);
        title = '옷장 저장 중';
        desc = '로컬 데이터베이스에 저장 중';
        break;
    }

    return Container(
      key: const ValueKey('add_state_banner'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: textColor),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              desc,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: textColor.withValues(alpha: 0.85),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPhotoArea() {
    final displayPath = (_showCleanPreview && _cleanPath != null)
        ? _cleanPath!
        : _originalPath;

    final photoHeight = (_cleanPath != null && _originalPath != null) ? 200.0 : 230.0;

    return Column(
      children: [
        Container(
          height: photoHeight,
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey.shade300),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (displayPath != null && _state != AddScreenState.preparing)
                ClothesImageWidget(
                    imagePath: displayPath, fileManager: _files)
              else
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.add_a_photo_outlined,
                        size: 56, color: Colors.grey.shade400),
                    const SizedBox(height: 8),
                    Text(
                      '의류 사진을 등록해 주세요',
                      style:
                          TextStyle(color: Colors.grey.shade600, fontSize: 14),
                    ),
                  ],
                ),
              if (_state == AddScreenState.preparing ||
                  _state == AddScreenState.analyzing)
                Container(
                  color: const Color(0x66000000),
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: Colors.white),
                        const SizedBox(height: 16),
                        Text(
                          _statusMessage ?? '처리 중…',
                          style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center,
                        ),
                        if (_state == AddScreenState.analyzing) ...[
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: Colors.black87,
                            ),
                            onPressed: _cancelAnalysis,
                            icon: const Icon(Icons.close),
                            label: const Text('분석 취소'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // Notice on on-device processing
        Text(
          '※ 배경 제거와 색상 분석은 기기 내부에서 처리되며 사진이 외부 서버로 전송되지 않습니다.',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          textAlign: TextAlign.center,
        ),
        if (_cleanPath != null && _originalPath != null) ...[
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: const Text('누끼 이미지'),
                selected: _showCleanPreview,
                onSelected: (val) {
                  if (val) setState(() => _showCleanPreview = true);
                },
              ),
              ChoiceChip(
                label: const Text('원본 사진'),
                selected: !_showCleanPreview,
                onSelected: (val) {
                  if (val) setState(() => _showCleanPreview = false);
                },
              ),
            ],
          ),
        ],
        if (_state == AddScreenState.manual) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.orange.shade50,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.orange.shade200),
            ),
            child: Column(
              children: [
                Text(
                  _statusMessage ?? 'AI 분석이 완료되지 않았습니다.',
                  style: TextStyle(
                      fontSize: 13, color: Colors.orange.shade900),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _retryAnalysis,
                      icon: const Icon(Icons.refresh),
                      label: const Text('다시 분석'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() {
                          _state = AddScreenState.ready;
                          _statusMessage = null;
                        });
                      },
                      icon: const Icon(Icons.edit_note),
                      label: const Text('수동 직접 등록'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCategorySuggestion() {
    if (_suggestedCategory != null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color:
              _categoryConfirmed ? Colors.green.shade50 : Colors.blue.shade50,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: _categoryConfirmed
                ? Colors.green.shade200
                : Colors.blue.shade200,
          ),
        ),
        child: Row(
          children: [
            Icon(
              _categoryConfirmed
                  ? Icons.check_circle_outline
                  : Icons.info_outline,
              size: 18,
              color: _categoryConfirmed
                  ? Colors.green.shade700
                  : Colors.blue.shade700,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _categoryConfirmed
                    ? '카테고리 확인 완료: "$_category"'
                    : 'AI 참고용 제안: "$_suggestedCategory" (저장 전 확인 필요)',
                style: TextStyle(
                  fontSize: 13,
                  color: _categoryConfirmed
                      ? Colors.green.shade900
                      : Colors.blue.shade900,
                  fontWeight: _categoryConfirmed
                      ? FontWeight.bold
                      : FontWeight.normal,
                ),
              ),
            ),
            if (!_categoryConfirmed)
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    _category = _suggestedCategory!;
                    _categoryConfirmed = true;
                    _dirtyFields.add('category');
                  });
                },
                icon: const Icon(Icons.check, size: 16),
                label: const Text('제안 확인'),
              ),
          ],
        ),
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final canSave = _originalPath != null &&
        _categoryConfirmed &&
        _state != AddScreenState.saving &&
        _state != AddScreenState.analyzing &&
        _state != AddScreenState.preparing;

    return PopScope(
      canPop: _state != AddScreenState.saving,
      child: Scaffold(
        appBar: AppBar(title: Text(_editing ? '의류 정보 수정' : '옷 추가하기')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Status Banner
              _buildStateBanner(),

              // 2. Photo Area & Previews
              _buildPhotoArea(),

              if (!_editing)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      ElevatedButton.icon(
                        onPressed: _state == AddScreenState.preparing ||
                                _state == AddScreenState.analyzing ||
                                _state == AddScreenState.saving
                            ? null
                            : () => _pickImage(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt),
                        label: const Text('카메라'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _state == AddScreenState.preparing ||
                                _state == AddScreenState.analyzing ||
                                _state == AddScreenState.saving
                            ? null
                            : () => _pickImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library),
                        label: Text(
                            _originalPath == null ? '갤러리' : '사진 다시 선택'),
                      ),
                    ],
                  ),
                ),

              if (_originalPath != null &&
                  _state != AddScreenState.analyzing &&
                  _state != AddScreenState.preparing)
                KeyedSubtree(
                  key: ValueKey(_formVersion),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(height: 20),
                      _buildCategorySuggestion(),
                      DropdownButtonFormField<String>(
                        decoration:
                            const InputDecoration(labelText: '카테고리 *'),
                        initialValue: _category,
                        items: {..._categories, _category}
                            .map((v) => DropdownMenuItem(
                                value: v, child: Text(v)))
                            .toList(),
                        onChanged: _state == AddScreenState.saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() {
                                    _category = v;
                                    _categoryConfirmed = true;
                                    _dirtyFields.add('category');
                                  });
                                }
                              },
                      ),
                      if (!_categoryConfirmed)
                        const Padding(
                          padding: EdgeInsets.only(top: 4, bottom: 4),
                          child: Text(
                            '※ 저장 전 카테고리를 확인하거나 드롭다운에서 직접 선택해 주세요.',
                            style:
                                TextStyle(color: Colors.orange, fontSize: 12),
                          ),
                        ),
                      const SizedBox(height: 16),
                      _textField(
                        '상세 품목 (예: 맨투맨, 청바지)',
                        _subCategory,
                        (v) => _subCategory = v,
                        fieldKey: 'subCategory',
                      ),

                      // Color Palette Selection (12 tokens with hex and labels)
                      ColorPaletteSelector(
                        chipKeyPrefix: 'chip_',
                        selectedColor: _color,
                        selectedHex: _colorHex,
                        enabled: _state != AddScreenState.saving &&
                            _state != AddScreenState.analyzing,
                        allowDeselect: true,
                        onSelected: (option) {
                          if (option != null) {
                            _onColorSelected(option.token, option.hex);
                          } else {
                            setState(() {
                              _color = '';
                              _colorHex = null;
                              _dirtyFields.add('color');
                              _formVersion++;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      _textField(
                        '색상명 (직접 입력 또는 팔레트 선택)',
                        _color,
                        (v) {
                          _color = v;
                          final matched =
                              AppColorTokens.findByTokenOrAlias(v);
                          if (matched != null) {
                            _colorHex = matched.hex;
                          } else {
                            _colorHex = null;
                          }
                        },
                        fieldKey: 'color',
                      ),

                      // Season Selection (One-click Chips & Dropdown)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '계절 선택',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: _seasons.map((s) {
                              final isSelected = _season == s;
                              return TagChip(
                                key: ValueKey('season_chip_$s'),
                                label: s,
                                isSelected: isSelected,
                                showCheckmark: isSelected,
                                onTap: (_state == AddScreenState.saving ||
                                        _state == AddScreenState.analyzing)
                                    ? null
                                    : () {
                                        setState(() {
                                          _season = s;
                                          _dirtyFields.add('season');
                                        });
                                      },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            decoration:
                                const InputDecoration(labelText: '계절'),
                            initialValue: _season,
                            items: {..._seasons, _season}
                                .map((v) => DropdownMenuItem(
                                    value: v, child: Text(v)))
                                .toList(),
                            onChanged: (_state == AddScreenState.saving ||
                                    _state == AddScreenState.analyzing)
                                ? null
                                : (v) {
                                    if (v != null) {
                                      setState(() {
                                        _season = v;
                                        _dirtyFields.add('season');
                                      });
                                    }
                                  },
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),
                      // Notice for manual-only attributes
                      const Text(
                        '추가 속성 (수동 입력 — AI가 자동 판별하지 않는 항목입니다)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _textField(
                        '소재',
                        _material,
                        (v) => _material = v,
                        fieldKey: 'material',
                      ),
                      _textField(
                        '패턴',
                        _pattern,
                        (v) => _pattern = v,
                        fieldKey: 'pattern',
                      ),
                      _textField(
                        '스타일 태그 (쉼표로 구분)',
                        _styleTags,
                        (v) => _styleTags = v,
                        fieldKey: 'styleTags',
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton(
                          onPressed: canSave ? _save : null,
                          child: Text(
                            _state == AddScreenState.saving
                                ? '저장 중…'
                                : _editing
                                    ? '수정 내용 저장'
                                    : '내 옷장에 등록하기',
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      if (!_categoryConfirmed && _originalPath != null)
                        const Padding(
                          padding: EdgeInsets.only(top: 8),
                          child: Center(
                            child: Text(
                              '카테고리를 확인해야 저장할 수 있습니다.',
                              style: TextStyle(
                                  color: Colors.grey, fontSize: 12),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
