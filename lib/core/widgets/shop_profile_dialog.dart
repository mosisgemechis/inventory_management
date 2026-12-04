import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../constants/colors.dart';
import '../services/auth_service.dart';
import '../services/database_service.dart';
import '../services/shop_logo_service.dart';
import '../utils/user_messages.dart';

/// Settings → Shop Profile: business name, phone and the business logo.
///
/// The logo is validated, resized and stored through [ShopLogoService], which
/// also queues it for the shop's other devices. File picking is injectable so
/// the dialog can be exercised in tests without a real file dialog.
class ShopProfileDialog extends StatefulWidget {
  const ShopProfileDialog({
    super.key,
    this.logoService,
    this.pickImage,
    this.profileSaver,
  });

  final ShopLogoService? logoService;
  final Future<Uint8List?> Function()? pickImage;
  final Future<void> Function(String name, String phone)? profileSaver;

  @override
  State<ShopProfileDialog> createState() => _ShopProfileDialogState();
}

class _ShopProfileDialogState extends State<ShopProfileDialog> {
  late final ShopLogoService _logos;
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();

  Uint8List? _logo;
  bool _loading = true;
  bool _busy = false;
  bool _logoRemoved = false;
  String? _error;
  String? _logoError;

  @override
  void initState() {
    super.initState();
    _logos = widget.logoService ?? const ShopLogoService();
    _load();
  }

  Future<void> _load() async {
    final db = DatabaseService();
    final name = await db.getSetting('shopName');
    final phone = await db.getSetting('shopPhone');
    Uint8List? logo;
    try {
      logo = await _logos.loadBytes();
    } catch (_) {
      logo = null;
    }
    if (!mounted) return;
    setState(() {
      _nameController.text = name ?? '';
      _phoneController.text = phone ?? '';
      _logo = logo;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<Uint8List?> _pickFromDevice() async {
    if (widget.pickImage != null) return widget.pickImage!();
    final result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Choose business logo',
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
      withData: true,
    );
    if (result == null || result.files.isEmpty) return null;
    final file = result.files.first;
    if (file.bytes != null) return file.bytes;
    final path = file.path;
    if (path == null) return null;
    return File(path).readAsBytes();
  }

  Future<void> _chooseLogo() async {
    setState(() => _logoError = null);
    try {
      final bytes = await _pickFromDevice();
      if (bytes == null) return;
      final prepared = prepareShopLogo(bytes);
      if (!prepared.ok) {
        setState(() => _logoError = prepared.error);
        return;
      }
      setState(() {
        _logo = prepared.bytes;
        _logoRemoved = false;
      });
    } catch (error) {
      final message = describeError(error,
          action: 'Try choosing the image again.');
      if (mounted) setState(() => _logoError = message.oneLine);
    }
  }

  Future<void> _removeLogo() async {
    setState(() {
      _logo = null;
      _logoRemoved = true;
      _logoError = null;
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.length < 2) {
      setState(() => _error = 'Enter a business name of at least 2 characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saver = widget.profileSaver ??
          (n, p) => AuthService().updateShop(n, p);
      await saver(name, _phoneController.text.trim());

      if (_logoRemoved) {
        await _logos.remove();
      } else if (_logo != null) {
        await _logos.save(_logo!);
      }

      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      final message = describeError(error);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '${message.message} ${message.action ?? ''}'.trim();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context);
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text('Edit Shop Profile'),
      content: SizedBox(
        width: 460,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 40),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _logoSection(),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _nameController,
                      enabled: !_busy,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Business Name',
                        prefixIcon: Icon(Icons.storefront_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _phoneController,
                      enabled: !_busy,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Public Phone Number',
                        prefixIcon: Icon(Icons.call_outlined),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: AppColors.danger,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Text(
                      'The logo appears on generated PDF and Excel reports. '
                      'It stays with this business and syncs to its other devices.',
                      style: palette.textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _busy || _loading ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save Changes'),
        ),
      ],
    );
  }

  Widget _logoSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Business Logo',
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 96,
              height: 96,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.textSecondary.withValues(alpha: 0.25),
                ),
              ),
              child: _logo == null
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.image_outlined,
                          color: AppColors.textSecondary.withValues(alpha: 0.6),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'No logo',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    )
                  : Image.memory(
                      _logo!,
                      key: const ValueKey('shop-logo-preview'),
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      errorBuilder: (_, __, ___) => const Center(
                        child: Icon(Icons.broken_image_outlined,
                            color: AppColors.danger),
                      ),
                    ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _chooseLogo,
                        icon: const Icon(Icons.upload_rounded, size: 18),
                        label: Text(_logo == null ? 'Upload logo' : 'Replace'),
                      ),
                      if (_logo != null || !_logoRemoved)
                        TextButton.icon(
                          onPressed: _busy ? null : _removeLogo,
                          icon: const Icon(Icons.delete_outline_rounded,
                              size: 18),
                          label: const Text('Remove'),
                          style:
                              TextButton.styleFrom(foregroundColor: AppColors.danger),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'PNG, JPG or WebP. At least 32×32 px, up to 2 MB. '
                    'The image is optimised automatically and never stretched.',
                    style: TextStyle(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_logoError != null) ...[
          const SizedBox(height: 8),
          Text(
            _logoError!,
            style: TextStyle(
              color: AppColors.danger,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }
}
