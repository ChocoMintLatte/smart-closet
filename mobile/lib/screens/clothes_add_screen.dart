import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../core/constants/app_colors.dart';
import '../core/network/api_service.dart';
import '../models/clothes_item.dart';
import '../providers/closet_provider.dart';

class ClothesAddScreen extends ConsumerStatefulWidget {
  const ClothesAddScreen({Key? key}) : super(key: key);

  @override
  ConsumerState<ClothesAddScreen> createState() => _ClothesAddScreenState();
}

class _ClothesAddScreenState extends ConsumerState<ClothesAddScreen> {
  final ImagePicker _picker = ImagePicker();
  File? _selectedImage;
  bool _isUploading = false;
  bool _isProcessed = false;

  String? _originalUrl;
  String? _cleanUrl;
  
  // Attributes Form
  String _category = "상의";
  String _subCategory = "티셔츠";
  String _color = "Black";
  String _season = "사계절";
  String _material = "면";
  String _pattern = "단색";

  final List<String> _categories = ["상의", "하의", "아우터", "신발", "액세서리"];
  final List<String> _seasons = ["봄", "여름", "가을", "겨울", "사계절"];

  Future<void> _pickImage(ImageSource source) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 1200,
        maxHeight: 1200,
        imageQuality: 85,
      );
      if (file == null) return;

      setState(() {
        _selectedImage = File(file.path);
        _isUploading = true;
        _isProcessed = false;
      });

      // Call API for background removal & AI vision tagging
      final res = await apiService.uploadClothesImage(_selectedImage!);
      if (res.statusCode == 200) {
        final data = res.data;
        final detected = DetectedAttributes.fromJson(data['detected_attributes'] ?? {});

        setState(() {
          _originalUrl = data['original_url'];
          _cleanUrl = data['clean_url'];
          if (detected.category != null && _categories.contains(detected.category)) {
            _category = detected.category!;
          }
          if (detected.subCategory != null) {
            _subCategory = detected.subCategory!;
          }
          if (detected.color != null) {
            _color = detected.color!;
          }
          if (detected.season != null) {
            _season = detected.season!;
          }
          _isProcessed = true;
        });
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("이미지 처리 중 오류가 발생했습니다: $e")),
      );
    } finally {
      setState(() {
        _isUploading = false;
      });
    }
  }

  Future<void> _saveClothes() async {
    if (_originalUrl == null) return;

    final success = await ref.read(closetProvider.notifier).addClothes({
      "image_url": _originalUrl,
      "clean_image_url": _cleanUrl,
      "category": _category,
      "sub_category": _subCategory,
      "color": _color,
      "season": _season,
      "material": _material,
      "pattern": _pattern,
      "style_tags": "캐주얼, 데일리",
    });

    if (success && mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("옷장에 성공적으로 등록되었습니다!")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("옷 추가하기"),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Image Box
            Container(
              height: 260,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: _isUploading
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: const [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text("AI가 배경을 분리하고 옷의 특징을 분석 중입니다...",
                            style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                      ],
                    )
                  : _cleanUrl != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.network(_cleanUrl!, fit: BoxFit.contain),
                        )
                      : _selectedImage != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: Image.file(_selectedImage!, fit: BoxFit.contain),
                            )
                          : Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.add_a_photo_outlined, size: 52, color: AppColors.textMuted),
                                const SizedBox(height: 12),
                                const Text("옷 사진을 촬영하거나 갤러리에서 선택하세요",
                                    style: TextStyle(color: AppColors.textSecondary)),
                                const SizedBox(height: 16),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    ElevatedButton.icon(
                                      icon: const Icon(Icons.camera_alt, size: 16),
                                      label: const Text("카메라"),
                                      onPressed: () => _pickImage(ImageSource.camera),
                                    ),
                                    const SizedBox(width: 12),
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.photo_library, size: 16),
                                      label: const Text("갤러리"),
                                      onPressed: () => _pickImage(ImageSource.gallery),
                                    ),
                                  ],
                                ),
                              ],
                            ),
            ),

            if (_isProcessed) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.success.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.success.withOpacity(0.3)),
                ),
                child: Row(
                  children: const [
                    Icon(Icons.check_circle_rounded, color: AppColors.success, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        "AI가 옷의 특징을 자동 감지했습니다! 아래 정보를 검토 후 저장해 주세요.",
                        style: TextStyle(fontSize: 12, color: AppColors.success, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Category dropdown
              const Text("카테고리", style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _category,
                items: _categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                onChanged: (val) => setState(() => _category = val ?? _category),
              ),

              const SizedBox(height: 16),

              // Sub Category
              const Text("상세 품목 (서브 카테고리)", style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              TextFormField(
                initialValue: _subCategory,
                decoration: const InputDecoration(hintText: "예: 린넨 셔츠, 세미와이드 슬랙스 등"),
                onChanged: (val) => _subCategory = val,
              ),

              const SizedBox(height: 16),

              // Color & Season row
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("색상", style: TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        TextFormField(
                          initialValue: _color,
                          onChanged: (val) => _color = val,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text("계절감", style: TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          value: _season,
                          items: _seasons.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                          onChanged: (val) => setState(() => _season = val ?? _season),
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 28),

              ElevatedButton(
                onPressed: _saveClothes,
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                ),
                child: const Text("내 옷장에 등록하기", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
