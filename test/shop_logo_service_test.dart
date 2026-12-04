import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:inventory_manager/core/db/app_database.dart';
import 'package:inventory_manager/core/services/database_service.dart';
import 'package:inventory_manager/core/services/shop_logo_service.dart';

Uint8List _png(int width, int height) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(30, 90, 160, 255));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Logo validation and optimisation', () {
    test('accepts a normal PNG and keeps its aspect ratio', () {
      final result = prepareShopLogo(_png(300, 100));
      expect(result.ok, isTrue, reason: result.error);
      expect(result.width, lessThanOrEqualTo(ShopLogoService.maxDimension));
      expect(result.bytes!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      final ratio = result.width / result.height;
      expect(ratio, closeTo(3.0, 0.15));
    });

    test('large images are resized to the storage limit', () {
      final result = prepareShopLogo(_png(1500, 1500));
      expect(result.ok, isTrue, reason: result.error);
      expect(result.width, ShopLogoService.maxDimension);
      expect(result.height, ShopLogoService.maxDimension);
      expect(result.bytes!.length, lessThanOrEqualTo(ShopLogoService.maxStoredBytes));
    });

    test('JPEG is accepted', () {
      final image = img.Image(width: 200, height: 120, numChannels: 3);
      img.fill(image, color: img.ColorRgb8(200, 40, 40));
      final jpeg = Uint8List.fromList(img.encodeJpg(image, quality: 90));
      expect(prepareShopLogo(jpeg).ok, isTrue);
    });

    test('unsupported formats are rejected clearly', () {
      final result = prepareShopLogo(Uint8List.fromList([1, 2, 3, 4, 5]));
      expect(result.ok, isFalse);
      expect(result.error, contains('PNG'));
    });

    test('damaged PNG data is rejected', () {
      final valid = _png(200, 200);
      // Keep a PNG signature but destroy the payload so decode must fail.
      final damaged = Uint8List.fromList(valid);
      for (var i = 40; i < damaged.length; i++) {
        damaged[i] = 0;
      }
      final result = prepareShopLogo(damaged);
      expect(result.ok, isFalse);
      expect(result.error, isNotNull);
    });

    test('tiny images are rejected', () {
      final result = prepareShopLogo(_png(10, 10));
      expect(result.ok, isFalse);
      expect(result.error, contains('too small'));
    });

    test('files above the size limit are rejected before decoding', () {
      final oversize = Uint8List(ShopLogoService.maxSourceBytes + 1);
      oversize.setRange(0, 8, [0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10]);
      final result = prepareShopLogo(oversize);
      expect(result.ok, isFalse);
      expect(result.error, contains('MB'));
    });

    test('empty input is rejected', () {
      final result = prepareShopLogo(Uint8List(0));
      expect(result.ok, isFalse);
    });
  });

  group('Logo persistence', () {
    late Directory tempDir;

    setUp(() async {
      AppDatabase.forceInMemory = true;
      DatabaseService().resetForTest();
      tempDir = await Directory.systemTemp.createTemp('gm_logo_test');
      await DatabaseService().saveSetting('active_shop_id', 'shop_A');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('save, load and remove round-trip for the same shop', () async {
      final service = ShopLogoService(baseDirectory: tempDir);
      final png = _png(220, 80);
      await service.save(png, shopId: 'shop_A');

      final loaded = await service.loadBytes(shopId: 'shop_A');
      expect(loaded, isNotNull);
      expect(loaded!.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);

      // The metadata points at the current shop only.
      final meta = await DatabaseService().getSetting(ShopLogoService.metaKey);
      expect(meta, contains('shop_A'));
      expect(await DatabaseService().getSetting(ShopLogoService.dataKey), isNotNull);

      await service.remove(shopId: 'shop_A');
      expect(await service.loadBytes(shopId: 'shop_A'), isNull);
      expect(await DatabaseService().getSetting(ShopLogoService.dataKey), isNull);
    });

    test('another business cannot read the logo', () async {
      final service = ShopLogoService(baseDirectory: tempDir);
      await service.save(_png(200, 100), shopId: 'shop_A');
      expect(await service.loadBytes(shopId: 'shop_B'), isNull);
    });

    test('logo survives a restart when the cache file is missing', () async {
      final first = ShopLogoService(baseDirectory: tempDir);
      await first.save(_png(180, 90), shopId: 'shop_A');
      // Simulate a fresh device that received the synced base64 setting only.
      final cacheDir = Directory('${tempDir.path}/shop_logos');
      if (await cacheDir.exists()) await cacheDir.delete(recursive: true);

      final second = ShopLogoService(baseDirectory: tempDir);
      final restored = await second.loadBytes(shopId: 'shop_A');
      expect(restored, isNotNull);
      expect(restored!.length, greaterThan(0));
    });

    test('invalid logo is rejected with a user-facing message', () async {
      final service = ShopLogoService(baseDirectory: tempDir);
      await expectLater(
        service.save(Uint8List.fromList([0, 1, 2, 3]), shopId: 'shop_A'),
        throwsA(predicate((e) => e.toString().contains('PNG'))),
      );
    });
  });
}
