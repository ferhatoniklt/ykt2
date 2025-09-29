import 'dart:ui';
import 'package:flutter/material.dart';

class BrandLogo extends StatelessWidget {
  final String? brand;          // Örn: "BMW", "Mercedes-Benz"
  final double size;            // Rozet boyutu
  final EdgeInsets padding;     // İç boşluk

  const BrandLogo({
    super.key,
    required this.brand,
    this.size = 36,
    this.padding = const EdgeInsets.all(6),
  });

  // assets/logos/ klasöründeki küçük svg/png dosyalarını kullan.
  // İsimlendirme: bmw.png, mercedes-benz.png, alfa-romeo.png ...
  String? _assetFor(String? b) {
    if (b == null || b.trim().isEmpty) return null;
    final fileName = b
        .toLowerCase()
        .replaceAll('&', 'and')
        .replaceAll('.', '')
        .replaceAll(RegExp(r'\s+'), '-'); // "Mercedes Benz" -> "mercedes-benz"
    return 'assets/logos/$fileName.png';
  }

  @override
  Widget build(BuildContext context) {
    final asset = _assetFor(brand);
    final initials = (brand ?? '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .map((p) => p[0].toUpperCase())
        .take(2)
        .join();

    // Arka planla uyum için hafif blur + yarı saydam kapsayıcı
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withOpacity(0.70),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Theme.of(context).colorScheme.outline.withOpacity(0.25),
            ),
          ),
          child: SizedBox(
            width: size,
            height: size,
            child: asset != null
                ? Image.asset(
                    asset,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) {
                      // Asset bulunamazsa fallback
                      return _fallback(initials, context);
                    },
                  )
                : _fallback(initials, context),
          ),
        ),
      ),
    );
  }

  Widget _fallback(String initials, BuildContext context) {
    return CircleAvatar(
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: FittedBox(
        child: Text(
          initials.isEmpty ? '?' : initials,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}
