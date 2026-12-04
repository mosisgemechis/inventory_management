import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../utils/user_messages.dart';
import 'database_service.dart';

/// Result of validating and optimising an uploaded logo.
class LogoPreparation {
  const LogoPreparation._({
    required this.ok,
    this.bytes,
    this.width = 0,
    this.height = 0,
    this.error,
  });

  final bool ok;
  final Uint8List? bytes;
  final int width;
  final int height;
  final String? error;
}

/// Validates, resizes and optimises a business logo.
///
/// Accepted inputs: PNG, JPEG and WebP, up to [ShopLogoService.maxSourceBytes].
/// The output is always PNG, never stretched (aspect ratio preserved), with its
/// longest side capped at [ShopLogoService.maxDimension] and the encoded file
/// capped at [ShopLogoService.maxStoredBytes] so it stays small enough to
/// synchronise as a settings value.
LogoPreparation prepareShopLogo(Uint8List raw) {
  if (raw.isEmpty) {
    return const LogoPreparation._(
      ok: false,
      error: 'That file is empty. Choose an image and try again.',
    );
  }
  if (raw.length > ShopLogoService.maxSourceBytes) {
    return LogoPreparation._(
      ok: false,
      error:
          'That image is ${_megabytes(raw.length)} MB. Choose a file smaller than '
          '${ShopLogoService.maxSourceBytes ~/ (1024 * 1024)} MB.',
    );
  }

  final format = _detectFormat(raw);
  if (format == null) {
    return const LogoPreparation._(
      ok: false,
      error: 'Use a PNG, JPG or WebP image for your business logo.',
    );
  }

  img.Image? decoded;
  try {
    decoded = img.decodeImage(raw);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
    return const LogoPreparation._(
      ok: false,
      error: 'That image appears to be damaged and could not be opened.',
    );
  }
  if (decoded.width < ShopLogoService.minDimension ||
      decoded.height < ShopLogoService.minDimension) {
    return LogoPreparation._(
      ok: false,
      error:
          'That image is too small. Use an image at least '
          '${ShopLogoService.minDimension}×${ShopLogoService.minDimension} pixels.',
    );
  }

  // Try progressively smaller sizes until the PNG fits the sync budget.
  for (final maxSide in const [512, 384, 256, 192]) {
    final resized = _resize(decoded, maxSide);
    final encoded = Uint8List.fromList(img.encodePng(resized, level: 6));
    if (encoded.length <= ShopLogoService.maxStoredBytes || maxSide == 192) {
      if (encoded.length > ShopLogoService.maxStoredBytes) {
        return const LogoPreparation._(
          ok: false,
          error:
              'That logo is too detailed to store. Try a simpler image with '
              'fewer colours.',
        );
      }
      return LogoPreparation._(
        ok: true,
        bytes: encoded,
        width: resized.width,
        height: resized.height,
      );
    }
  }

  return const LogoPreparation._(
    ok: false,
    error: 'That logo could not be prepared. Try a different image.',
  );
}

img.Image _resize(img.Image source, int maxSide) {
  if (source.width <= maxSide && source.height <= maxSide) {
    return source;
  }
  if (source.width >= source.height) {
    return img.copyResize(
      source,
      width: maxSide,
      maintainAspect: true,
      interpolation: img.Interpolation.average,
    );
  }
  return img.copyResize(
    source,
    height: maxSide,
    maintainAspect: true,
    interpolation: img.Interpolation.average,
  );
}

String? _detectFormat(Uint8List bytes) {
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'jpeg';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'webp';
  }
  return null;
}

String _megabytes(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

/// Persists the business logo for one shop and makes it available to every
/// authorised device.
///
/// * The optimised PNG lives in the app-support folder for fast offline loads.
/// * The same PNG is stored as base64 under [dataKey] so the existing settings
///   synchronisation carries it to other devices of the *same* business.
/// * The settings row is only written when the logo actually changes, so it is
///   not part of the frequent sync payload.
class ShopLogoService {
  static const String metaKey = 'shop_logo_meta';
  static const String dataKey = 'shop_logo_data';
  static const int maxSourceBytes = 2 * 1024 * 1024;
  static const int maxStoredBytes = 120 * 1024;
  static const int maxDimension = 512;
  static const int minDimension = 32;

  const ShopLogoService({DatabaseService? database, Directory? baseDirectory})
      : _databaseOverride = database,
        _baseDirectory = baseDirectory;

  final DatabaseService? _databaseOverride;
  final Directory? _baseDirectory;

  DatabaseService get _db => _databaseOverride ?? DatabaseService();

  /// Loads the saved logo bytes for [shopId] (defaults to the active shop).
  ///
  /// Returns null when no logo exists, when the stored logo belongs to another
  /// business, or when the stored value is corrupt.
  Future<Uint8List?> loadBytes({String? shopId}) async {
    final activeShop = await _resolveShopId(shopId);
    if (activeShop == null) return null;

    final metaRaw = await _db.getSetting(metaKey);
    if (metaRaw == null || metaRaw.isEmpty) return null;

    Map<String, dynamic> meta;
    try {
      final decoded = jsonDecode(metaRaw);
      if (decoded is! Map) return null;
      meta = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }

    // Isolation: never show another shop's logo on this device.
    if (meta['shopId']?.toString() != activeShop) return null;

    final hash = meta['hash']?.toString() ?? '';
    final file = await _logoFile(activeShop, hash);
    try {
      if (await file.exists()) {
        final bytes = await file.readAsBytes();
        if (bytes.isNotEmpty) return bytes;
      }
    } catch (_) {
      // Fall through to the synced base64 payload.
    }

    final data = await _db.getSetting(dataKey);
    if (data == null || data.isEmpty) return null;
    try {
      final bytes = base64Decode(data);
      if (bytes.isEmpty) return null;
      await _writeCache(file, bytes);
      return bytes;
    } catch (_) {
      return null;
    }
  }

  /// Validates, optimises, stores and synchronises a new logo.
  ///
  /// Throws [UserFacingException] with a clear message when the image is not
  /// usable.
  Future<Uint8List> save(Uint8List raw, {String? shopId}) async {
    final activeShop = await _resolveShopId(shopId);
    if (activeShop == null) {
      throw UserFacingException(const UserMessage(
        title: 'Cannot save logo',
        message: 'Sign in and select a shop before uploading a logo.',
      ));
    }

    final prepared = prepareShopLogo(raw);
    if (!prepared.ok) {
      throw UserFacingException(UserMessage(
        title: 'Logo not accepted',
        message: prepared.error ?? 'That image could not be used.',
        action: 'Choose a different PNG, JPG or WebP image.',
      ));
    }
    final bytes = prepared.bytes!;
    final hash = _hashBytes(bytes);
    final now = DateTime.now().toUtc().toIso8601String();

    // Store locally first so an offline upload still shows immediately.
    final file = await _logoFile(activeShop, hash);
    await _writeCache(file, bytes);

    final previousMeta = await _db.getSetting(metaKey);
    if (previousMeta != null && previousMeta.isNotEmpty) {
      try {
        final decoded = jsonDecode(previousMeta);
        if (decoded is Map &&
            decoded['shopId']?.toString() == activeShop &&
            decoded['hash']?.toString() != hash) {
          final old = await _logoFile(
            activeShop,
            decoded['hash']?.toString() ?? '',
          );
          if (await old.exists()) await old.delete();
        }
      } catch (_) {
        // Old cache file cleanup is best-effort.
      }
    }

    final encoded = base64Encode(bytes);
    await _db.saveSetting(
      dataKey,
      encoded,
    );
    await _db.saveSetting(
      metaKey,
      jsonEncode({
        'shopId': activeShop,
        'hash': hash,
        'width': prepared.width,
        'height': prepared.height,
        'bytes': bytes.length,
        'format': 'png',
        'updatedAt': now,
      }),
    );
    return bytes;
  }

  /// Removes the logo locally and queues the removal for other devices.
  Future<void> remove({String? shopId}) async {
    final activeShop = await _resolveShopId(shopId);
    final metaRaw = await _db.getSetting(metaKey);
    if (metaRaw != null && metaRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(metaRaw);
        if (decoded is Map && decoded['shopId']?.toString() == activeShop) {
          final file = await _logoFile(
            activeShop ?? decoded['shopId'].toString(),
            decoded['hash']?.toString() ?? '',
          );
          if (await file.exists()) await file.delete();
        }
      } catch (_) {
        // Ignore cache cleanup failures; the settings rows are authoritative.
      }
    }
    await _db.deleteSetting(dataKey);
    await _db.deleteSetting(metaKey);
  }

  Future<String?> _resolveShopId(String? explicit) async {
    final requested = explicit?.trim();
    if (requested != null && requested.isNotEmpty) return requested;
    final active = await _db.getSetting('active_shop_id');
    if (active != null && active.trim().isNotEmpty) return active.trim();
    final identity = await _db.getSetting('identity_business_id');
    if (identity != null && identity.trim().isNotEmpty) return identity.trim();
    return null;
  }

  Future<File> _logoFile(String shopId, String hash) async {
    final base = _baseDirectory ?? await getApplicationSupportDirectory();
    final safeShop = shopId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final safeHash = hash.isEmpty
        ? 'empty'
        : hash.replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return File('${base.path}/shop_logos/$safeShop/$safeHash.png');
  }

  Future<void> _writeCache(File file, Uint8List bytes) async {
    try {
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {
      // The synced base64 copy remains usable even if the cache cannot be
      // written (read-only folder, quota, etc.).
    }
  }

  String _hashBytes(Uint8List bytes) {
    var hash = 0x811c9dc5;
    for (final b in bytes) {
      hash ^= b;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return '${hash.toRadixString(16)}_${bytes.length}';
  }
}
