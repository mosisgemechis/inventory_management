import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../constants/colors.dart';
import '../services/shop_logo_service.dart';

/// The saved business logo, loaded from [ShopLogoService].
///
/// Falls back to a neutral shop icon (or supplied [fallback]) when no logo has
/// been uploaded, so branding areas never show a broken image.
class BusinessLogo extends StatefulWidget {
  const BusinessLogo({
    super.key,
    this.size = 36,
    this.borderRadius = 10,
    this.fallback,
    this.backgroundColor,
    this.service,
  });

  final double size;
  final double borderRadius;
  final Widget? fallback;
  final Color? backgroundColor;
  final ShopLogoService? service;

  @override
  State<BusinessLogo> createState() => _BusinessLogoState();
}

class _BusinessLogoState extends State<BusinessLogo> {
  late Future<Uint8List?> _future;

  @override
  void initState() {
    super.initState();
    _future = (widget.service ?? const ShopLogoService()).loadBytes();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: _future,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        final radius = BorderRadius.circular(widget.borderRadius);
        if (bytes != null && bytes.isNotEmpty) {
          return ClipRRect(
            borderRadius: radius,
            child: Image.memory(
              bytes,
              width: widget.size,
              height: widget.size,
              fit: BoxFit.contain,
              gaplessPlayback: true,
              errorBuilder: (_, __, ___) => _fallback(radius),
            ),
          );
        }
        return _fallback(radius);
      },
    );
  }

  Widget _fallback(BorderRadius radius) {
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.backgroundColor ?? AppColors.secondary,
        borderRadius: radius,
      ),
      alignment: Alignment.center,
      child: widget.fallback ??
          Icon(
            Icons.storefront_rounded,
            color: Colors.white,
            size: widget.size * 0.55,
          ),
    );
  }
}
