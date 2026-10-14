import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../core/network/api_service.dart';
import '../core/storage/local_file_manager.dart';
import '../core/storage/clothes_image_draft.dart';
import '../models/clothes_item.dart';
import '../providers/closet_provider.dart';
import '../widgets/clothes_image_widget.dart';

class ClothesAddScreen extends ConsumerStatefulWidget {
  final ClothesItem? item;
  const ClothesAddScreen({super.key, this.item});
  @override
  ConsumerState<ClothesAddScreen> createState() => _ClothesAddScreenState();
}

class _ClothesAddScreenState extends ConsumerState<ClothesAddScreen> {
  final _picker = ImagePicker();
  final _files = LocalFileManager.instance;
  late final ClothesImageDraft _draft;
  bool _isUploading = false;
  bool _isSaving = false;
  int _formVersion = 0;
  String? _originalPath;
  String? _cleanPath;
  String _category = '상의';
  String _subCategory = '';
  String _color = '';
  String _season = '사계절';
  String _material = '';
  String _pattern = '';
  String _styleTags = '';
  static const _categories = ['상의', '하의', '아우터', '신발', '액세서리', '원피스'];
  static const _seasons = ['봄', '여름', '가을', '겨울', '사계절'];
  bool get _editing => widget.item != null;

  @override
  void initState() {
    super.initState();
    _draft = ClothesImageDraft(_files);
    final item = widget.item;
    if (item != null) {
      _originalPath = item.imagePath;
      _cleanPath = item.cleanImagePath;
      _category = item.category;
      _subCategory = item.subCategory ?? '';
      _color = item.color ?? '';
      _season = item.season ?? '사계절';
      _material = item.material ?? '';
      _pattern = item.pattern ?? '';
      _styleTags = item.styleTags ?? '';
    }
  }

  @override
  void dispose() {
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
    if (_isUploading || _isSaving) return;
    setState(() => _isUploading = true);
    try {
      final picked = await _picker.pickImage(
          source: source, maxWidth: 1200, maxHeight: 1200, imageQuality: 85);
      if (picked == null || !mounted) return;
      await _draft.clear();
      if (!mounted) return;
      setState(() {
        _originalPath = null;
        _cleanPath = null;
      });
      final original = await _draft.saveOriginal(File(picked.path));
      if (!mounted || original == null) return;
      _originalPath = original;
      // Reset previous image's attributes before applying a new result.
      _category = '상의';
      _subCategory = '';
      _color = '';
      _season = '사계절';
      _material = '';
      _pattern = '';
      _styleTags = '';
      try {
        final file = await _files.resolveFile(original);
        if (!mounted) return;
        final response = await apiService.segmentAndTag(file!);
        if (!mounted) return;
        final data = response.data as Map<String, dynamic>;
        final clean = data['clean_image_base64'] as String?;
        if (clean != null && clean.isNotEmpty) {
          _cleanPath = await _draft.saveClean(clean);
          if (!mounted) return;
        }
        final attrs =
            DetectedAttributes.fromJson(data['detected_attributes'] ?? {});
        if (_categories.contains(attrs.category)) _category = attrs.category!;
        _subCategory = attrs.subCategory ?? '';
        _color = attrs.color ?? '';
        _season = attrs.season?.isNotEmpty == true ? attrs.season! : '사계절';
        _pattern = attrs.pattern ?? '';
      } catch (_) {
        _message('AI 분석을 사용할 수 없습니다. 원본 사진으로 직접 정보를 입력해 등록할 수 있습니다.');
      }
      if (mounted) setState(() => _formVersion++);
    } catch (_) {
      _message('사진을 준비하지 못했습니다. 권한과 저장 공간을 확인하고 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  String? _optional(String value) => value.trim().isEmpty ? null : value.trim();

  Future<void> _save() async {
    if (_isSaving || _isUploading || _originalPath == null) return;
    setState(() => _isSaving = true);
    final previous = widget.item;
    final item = ClothesItem(
        clothesId: previous?.clothesId ?? 0,
        imagePath: _originalPath!,
        cleanImagePath: _cleanPath,
        category: _category,
        subCategory: _optional(_subCategory),
        color: _optional(_color),
        season: _season,
        material: _optional(_material),
        pattern: _optional(_pattern),
        styleTags: _optional(_styleTags),
        createdAt: previous?.createdAt ?? DateTime.now());
    final notifier = ref.read(closetProvider.notifier);
    final success = _editing
        ? await notifier.updateClothes(item)
        : await notifier.addClothesItem(item);
    if (success) _draft.commit();
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (success) {
      _message(_editing ? '의류 정보를 수정했습니다.' : '로컬 옷장에 등록했습니다.');
      Navigator.pop(context, true);
    } else {
      _message(
          ref.read(closetProvider).errorMessage ?? '저장하지 못했습니다. 다시 시도해 주세요.');
    }
  }

  Widget _textField(
          String label, String value, ValueChanged<String> onChanged) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: TextFormField(
            initialValue: value,
            decoration: InputDecoration(labelText: label),
            onChanged: onChanged,
            enabled: !_isSaving),
      );

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSaving,
      child: Scaffold(
        appBar: AppBar(title: Text(_editing ? '의류 정보 수정' : '옷 추가하기')),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
                height: 240,
                child: _isUploading
                    ? const Center(
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                            CircularProgressIndicator(),
                            SizedBox(height: 16),
                            Text('사진을 준비하고 분석하고 있습니다…')
                          ]))
                    : ClothesImageWidget(
                        imagePath: _cleanPath ?? _originalPath)),
            if (!_editing)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Wrap(spacing: 12, children: [
                    ElevatedButton.icon(
                        onPressed: _isUploading || _isSaving
                            ? null
                            : () => _pickImage(ImageSource.camera),
                        icon: const Icon(Icons.camera_alt),
                        label: const Text('카메라')),
                    OutlinedButton.icon(
                        onPressed: _isUploading || _isSaving
                            ? null
                            : () => _pickImage(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library),
                        label:
                            Text(_originalPath == null ? '갤러리' : '사진 다시 선택')),
                  ])),
            if (_originalPath != null && !_isUploading)
              KeyedSubtree(
                  key: ValueKey(_formVersion),
                  child: Column(children: [
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                        decoration: const InputDecoration(labelText: '카테고리'),
                        initialValue: _category,
                        items: {..._categories, _category}
                            .map((v) =>
                                DropdownMenuItem(value: v, child: Text(v)))
                            .toList(),
                        onChanged: _isSaving
                            ? null
                            : (v) => setState(() => _category = v!)),
                    const SizedBox(height: 16),
                    _textField('상세 품목', _subCategory, (v) => _subCategory = v),
                    _textField('색상', _color, (v) => _color = v),
                    DropdownButtonFormField<String>(
                        decoration: const InputDecoration(labelText: '계절'),
                        initialValue: _season,
                        items: {..._seasons, _season}
                            .map((v) =>
                                DropdownMenuItem(value: v, child: Text(v)))
                            .toList(),
                        onChanged: _isSaving
                            ? null
                            : (v) => setState(() => _season = v!)),
                    const SizedBox(height: 16),
                    _textField('소재', _material, (v) => _material = v),
                    _textField('패턴', _pattern, (v) => _pattern = v),
                    _textField(
                        '스타일 태그 (쉼표로 구분)', _styleTags, (v) => _styleTags = v),
                    SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                            onPressed: _isSaving ? null : _save,
                            child: Text(_isSaving
                                ? '저장 중…'
                                : _editing
                                    ? '수정 내용 저장'
                                    : '내 옷장에 등록하기'))),
                  ])),
          ]),
        ),
      ),
    );
  }
}
