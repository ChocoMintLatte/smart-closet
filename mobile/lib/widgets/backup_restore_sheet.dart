import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../core/constants/app_colors.dart';
import '../core/storage/local_backup_manager.dart';
import '../providers/closet_provider.dart';
import '../providers/outfit_provider.dart';
import '../providers/recommendation_provider.dart';

// shortcut: uses app sandbox backups/ directory without file_picker plugin; add file_picker/share_plus if cross-app OS picker is needed
class BackupRestoreSheet extends ConsumerStatefulWidget {
  final LocalBackupManager? backupManager;

  const BackupRestoreSheet({
    super.key,
    this.backupManager,
  });

  @override
  ConsumerState<BackupRestoreSheet> createState() => _BackupRestoreSheetState();
}

class _BackupRestoreSheetState extends ConsumerState<BackupRestoreSheet> {
  late final LocalBackupManager _manager =
      widget.backupManager ?? LocalBackupManager.instance;

  List<File> _backups = const [];
  bool _isLoading = true;
  bool _isBusy = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _loadBackups();
  }

  Future<void> _loadBackups() async {
    try {
      final list = await _manager.listBackups();
      if (mounted) {
        setState(() {
          _backups = list;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isError = true;
          _statusMessage = '백업 목록을 불러오지 못했습니다: $e';
        });
      }
    }
  }

  Future<void> _createBackup() async {
    if (_isBusy) return;
    setState(() {
      _isBusy = true;
      _statusMessage = null;
      _isError = false;
    });

    try {
      final result = await _manager.exportBackup();
      final list = await _manager.listBackups();
      if (!mounted) return;
      setState(() {
        _backups = list;
        _isBusy = false;
        _isError = false;
        _statusMessage =
            '의류 ${result.summary.clothesCount}벌 · 코디 ${result.summary.outfitsCount}건 · 이미지 ${result.summary.imageCount}개 백업 완료';
      });
    } on BackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _isError = true;
        _statusMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _isError = true;
        _statusMessage = '백업 생성에 실패했습니다: $e';
      });
    }
  }

  Future<void> _confirmAndRestore(File file) async {
    if (_isBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('백업 복원'),
        content: const Text('현재 옷장 데이터를 선택한 백업으로 덮어쓰시겠습니까?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소'),
          ),
          FilledButton(
            key: const ValueKey('confirm_restore_button'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('복원하기'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isBusy = true;
      _statusMessage = null;
      _isError = false;
    });

    try {
      final result = await _manager.restoreBackup(file);
      await ref.read(closetProvider.notifier).clearFilters();
      await ref.read(outfitProvider.notifier).refreshAfterClothesChanged();
      await ref.read(recommendationProvider.notifier).refreshRecommendations();
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _isError = false;
        _statusMessage =
            '복원 완료: 의류 ${result.clothesCount}벌 · 코디 ${result.outfitsCount}건 · 이미지 ${result.restoredImageCount}개';
      });
    } on BackupException catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _isError = true;
        _statusMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _isError = true;
        _statusMessage = '복원하지 못했습니다: $e';
      });
    }
  }

  String _formatSize(File file) {
    try {
      if (!file.existsSync()) return '0.0 KB';
      final kb = (file.lengthSync() / 1024).clamp(0.1, 999999.0);
      return '${kb.toStringAsFixed(1)} KB';
    } catch (_) {
      return '0.0 KB';
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: 16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '로컬 데이터 백업 및 복원',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '닫기',
                    onPressed: _isBusy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                '옷장 DB와 의류 이미지를 단일 ZIP 파일로 백업하고, 필요 시 그대로 복원합니다.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                key: const ValueKey('create_backup_button'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                ),
                onPressed: _isBusy ? null : _createBackup,
                icon: _isBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.archive_outlined, size: 20),
                label: const Text('로컬 백업 만들기'),
              ),
              if (_statusMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('backup_status_banner'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _isError
                        ? const Color(0xFFFEF2F2)
                        : const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _isError
                          ? const Color(0xFFFECACA)
                          : const Color(0xFFBBF7D0),
                    ),
                  ),
                  child: Text(
                    _statusMessage!,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: _isError
                          ? const Color(0xFF991B1B)
                          : const Color(0xFF15803D),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              const Text(
                '저장된 백업 목록',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_backups.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: const Text(
                    '저장된 백업 파일이 없습니다.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                )
              else
                ...List.generate(_backups.length, (index) {
                  final file = _backups[index];
                  final fileName = p.basename(file.path);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.folder_zip_outlined,
                          size: 20,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                _formatSize(file),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Semantics(
                          button: true,
                          label: '$fileName 복원',
                          child: OutlinedButton(
                            key: ValueKey('restore_backup_$index'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(64, 48),
                            ),
                            onPressed:
                                _isBusy ? null : () => _confirmAndRestore(file),
                            child: const Text('복원'),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}
