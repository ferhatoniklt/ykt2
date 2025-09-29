import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'widgets/brand_logo.dart'; // LOGO rozeti

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await MobileAds.instance.initialize();
  runApp(const CarRefulApp());
}

/// 🚗 Car Reful — Profesyonel Yakıt Hesaplayıcı
class CarRefulApp extends StatelessWidget {
  const CarRefulApp({super.key});
  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF0EA5E9);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Yakıt Krş Hesaplama',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Color(0xFFF7FAFC),
          isDense: true,
        ),
        cardTheme: const CardThemeData(
          margin: EdgeInsets.zero,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
      ),
      home: const FuelScreen(),
    );
  }
}

class FuelScreen extends StatefulWidget {
  const FuelScreen({super.key});
  @override
  State<FuelScreen> createState() => _FuelScreenState();
}

class _FuelScreenState extends State<FuelScreen>
    with SingleTickerProviderStateMixin {
  // — Hızlı Hesap girişleri
  final _fuelPriceCtrl = TextEditingController(text: '45'); // TL/L
  final _oneWayKmCtrl = TextEditingController(text: '30'); // tek yön km
  final _consCtrl = TextEditingController(text: '7.5'); // L/100km
  final _monthlyKmCtrl = TextEditingController(text: '1000'); // opsiyonel

  bool _roundTrip = true;
  FuelType _fuelType = FuelType.gasoline;

  // — Araç Seçimi
  int? _year;
  bool _loadingYears = false,
      _loadingMakes = false,
      _loadingModels = false,
      _loadingTrims = false;
  List<int> _years = [];
  Make? _make;
  List<Make> _makes = [];
  Model? _model;
  List<Model> _models = [];

  // — Animasyon
  late final AnimationController _carAnim;
  late final Animation<double> _carMove;

  // — Ads
  BannerAd? _bannerAd;
  bool _isBannerReady = false;
  RewardedInterstitialAd? _rewardedInterstitial;

  // — Sonuç
  FuelReport? _report;

  @override
  void initState() {
    super.initState();
    _carAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _carMove = CurvedAnimation(parent: _carAnim, curve: Curves.easeInOutCubic);
    _loadBanner();
    _loadRewardedInterstitial();
    _bootstrapYears(); // hazırlanmış dursun
  }

  @override
  void dispose() {
    _fuelPriceCtrl.dispose();
    _oneWayKmCtrl.dispose();
    _consCtrl.dispose();
    _monthlyKmCtrl.dispose();
    _carAnim.dispose();
    _bannerAd?.dispose();
    _rewardedInterstitial?.dispose();
    super.dispose();
  }

  // — Ads
  void _loadBanner() {
    _bannerAd = BannerAd(
      adUnitId: AdIds.bannerUnitId,
      request: const AdRequest(),
      size: AdSize.banner,
      listener: BannerAdListener(
        onAdLoaded: (_) {
          if (mounted) setState(() => _isBannerReady = true);
        },
        onAdFailedToLoad: (ad, _) {
          ad.dispose();
          if (mounted) setState(() => _isBannerReady = false);
        },
      ),
    )..load();
  }

  void _loadRewardedInterstitial() {
    RewardedInterstitialAd.load(
      adUnitId: AdIds.rewardedInterstitialUnitId,
      request: const AdRequest(),
      rewardedInterstitialAdLoadCallback: RewardedInterstitialAdLoadCallback(
        onAdLoaded: (ad) => _rewardedInterstitial = ad,
        onAdFailedToLoad: (_) => _rewardedInterstitial = null,
      ),
    );
  }

  // — vPIC (NHTSA)
  Future<void> _bootstrapYears() async {
    if (mounted) setState(() => _loadingYears = true);
    try {
      final yr = await VehicleDataService.getYears();
      final list = [for (int y = yr.max; y >= math.max(yr.max - 24, yr.min); y--) y];
      if (!mounted) return;
      setState(() { _years = list; _year = list.first; });
      await _loadMakes();
    } catch (e) {
      final now = DateTime.now().year;
      if (!mounted) return;
      setState(() {
        _years = [for (int y = now; y > now - 10; y--) y];
        _year = _years.first;
      });
      _snack('Yıl listesi yerelde hazırlandı.');
      await _loadMakes();
    } finally {
      if (mounted) setState(() => _loadingYears = false);
    }
  }

  Future<void> _loadMakes() async {
    if (_year == null) return;
    if (mounted) {
      setState(() {
        _loadingMakes = true;
        _make = null;
        _model = null;
        _models = [];
      });
    }
    try {
      final list = await VehicleDataService.getMakes(year: _year!);
      if (!mounted) return;
      _makes = list;
      if (_makes.isEmpty) _snack('Bu yıl için marka verisi bulunamadı.');
    } catch (e) {
      if (!mounted) return;
      _makes = [];
      _snack('Markalar yüklenemedi: $e');
    } finally {
      if (mounted) setState(() => _loadingMakes = false);
    }
  }

  Future<void> _loadModels() async {
    if (_make == null) return;
    if (mounted) {
      setState(() {
        _loadingModels = true;
        _model = null;
      });
    }
    try {
      final list =
          await VehicleDataService.getModels(makeName: _make!.display, year: _year);
      if (!mounted) return;
      _models = list;
      if (_models.isEmpty) _snack('Bu seçim için model bulunamadı.');
    } catch (e) {
      if (!mounted) return;
      _models = [];
      _snack('Modeller yüklenemedi: $e');
    } finally {
      if (mounted) setState(() => _loadingModels = false);
    }
  }

  Future<void> _applyBestTrimToInputs() async {
    // vPIC trim/tüketim vermez — kullanıcı girdisiyle devam.
    if (mounted) setState(() => _loadingTrims = true);
    try {
      _snack('Bu kaynak trim verisi sağlamaz. Tüketimi elle girebilirsiniz.');
    } finally {
      if (mounted) setState(() => _loadingTrims = false);
    }
  }

  // — Hesapla
  void _calculate() {
    if (_rewardedInterstitial != null) {
      _rewardedInterstitial!.fullScreenContentCallback =
          FullScreenContentCallback(
        onAdDismissedFullScreenContent: (ad) {
          ad.dispose();
          _loadRewardedInterstitial();
        },
        onAdFailedToShowFullScreenContent: (ad, _) {
          ad.dispose();
          _loadRewardedInterstitial();
        },
      );
      _rewardedInterstitial!.show(onUserEarnedReward: (_, __) {});
      _rewardedInterstitial = null;
    }

    final price = double.tryParse(_fuelPriceCtrl.text.replaceAll(',', '.'));
    final oneWay = double.tryParse(_oneWayKmCtrl.text.replaceAll(',', '.'));
    final cons = double.tryParse(_consCtrl.text.replaceAll(',', '.'));
    final monthlyKm =
        double.tryParse(_monthlyKmCtrl.text.replaceAll(',', '.')) ?? 0;

    if ([price, oneWay, cons].any((e) => e == null || e!.isNaN || e! <= 0)) {
      _snack('Lütfen yakıt fiyatı, mesafe ve tüketimi doğru girin.');
      return;
    }

    final totalKm = (_roundTrip ? 2.0 : 1.0) * oneWay!;
    final inputs = SimpleInputs(
      fuelType: _fuelType,
      fuelPriceTLperL: price!,
      distanceKm: totalKm,
      lPer100km: cons!,
      monthlyKm: monthlyKm > 0 ? monthlyKm : null,
    );

    final r = SimpleCalculator.compute(inputs);
    if (mounted) {
      setState(() => _report = FuelReport(inputs: inputs, result: r));
      _carAnim.forward(from: 0);
    }
  }

  void _snack(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  // — UI
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;

    // Üst başlık + logo rozeti (marka seçiliyse)
    final header = Stack(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Yakıt Hesaplayıcı',
                style: t.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '3 adımda maliyetini öğren. İstersen araç seçimiyle otomatik tüketim önerisi al.',
                style: t.textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (_make != null)
          Positioned(
            right: 12,
            top: 12,
            child: SafeArea(
              child: BrandLogo(
                brand: _make!.display, // örn: "Mercedes-Benz"
                size: 36,
              ),
            ),
          ),
      ],
    );

    // Küçük ek UX: listeler boşsa “Yeniden Dene”
    Widget _retryBtn(VoidCallback onTap) => Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onTap,
            icon: const Icon(Icons.refresh),
            label: const Text('Yeniden dene'),
          ),
        );

    return Scaffold(
      appBar:
          AppBar(title: const Text('Yakıt Krş Hesaplama'), centerTitle: true),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,

            // — ARAÇ SEÇİMİ (OPSİYONEL)
            _Section(
              icon: Icons.directions_car_filled_rounded,
              title: 'Araç Seçimi (Opsiyonel)',
              subtitle:
                  'Seçerseniz tüketim & yakıt türü otomatik önerilir ve marka logosu görünür.',
              child: Column(
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: 160,
                        child: DropdownButtonFormField<int>(
                          value: _year,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'Yıl',
                            helperText: 'Araç model yılı.',
                            suffixIcon: _loadingYears
                                ? const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          items: _years
                              .map(
                                (y) => DropdownMenuItem(
                                  value: y,
                                  child: Text('$y'),
                                ),
                              )
                              .toList(),
                          onChanged: _loadingYears
                              ? null
                              : (y) async {
                                  if (mounted) setState(() => _year = y);
                                  await _loadMakes();
                                },
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: DropdownButtonFormField<Make>(
                          value: _make,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'Marka',
                            helperText: 'Örn: BMW, Toyota...',
                            suffixIcon: _loadingMakes
                                ? const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          items: _makes
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(m.display),
                                ),
                              )
                              .toList(),
                          onChanged: _loadingMakes
                              ? null
                              : (m) async {
                                  if (mounted) setState(() => _make = m);
                                  await _loadModels();
                                },
                        ),
                      ),
                      SizedBox(
                        width: 260,
                        child: DropdownButtonFormField<Model>(
                          value: _model,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: 'Model',
                            helperText: 'Model seçilince tüketim önerilir.',
                            suffixIcon: (_loadingModels || _loadingTrims)
                                ? const Padding(
                                    padding: EdgeInsets.all(8),
                                    child: SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          items: _models
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(m.name),
                                ),
                              )
                              .toList(),
                          onChanged: (_loadingModels || _loadingTrims)
                              ? null
                              : (m) async {
                                  if (mounted) setState(() => _model = m);
                                  await _applyBestTrimToInputs();
                                },
                        ),
                      ),
                    ],
                  ),
                  if (!_loadingMakes && _makes.isEmpty) _retryBtn(_loadMakes),
                  if (!_loadingModels && _make != null && _models.isEmpty)
                    _retryBtn(_loadModels),
                  const SizedBox(height: 6),
                  const _HintRow(
                    text:
                        'Marka seçildiğinde sağ-üstte logoyu görürsünüz. Model seçerseniz tüketim ve yakıt türü otomatik önerilir.',
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // — HIZLI HESAP
            _Section(
              icon: Icons.flash_on_rounded,
              title: 'Hızlı Hesap',
              subtitle: 'Yeni başlayanlar için önerilir.',
              child: Column(
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: 260,
                        child: TextFormField(
                          controller: _fuelPriceCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Yakıt Fiyatı (TL/L)',
                            helperText: 'Pompa fiyatını yaz. Örn: 45.3',
                            prefixIcon:
                                Icon(Icons.local_gas_station_outlined),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: TextFormField(
                          controller: _oneWayKmCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Tek yön mesafe (km)',
                            helperText:
                                'Örn: 30 km. Gidiş-dönüşü aşağıdan aç.',
                            prefixIcon: Icon(Icons.straighten),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 220,
                        child: SwitchListTile(
                          value: _roundTrip,
                          onChanged: (v) =>
                              setState(() => _roundTrip = v),
                          dense: true,
                          title: const Text('Gidiş-dönüş'),
                          subtitle: Text(
                            'Açık ise mesafe 2× alınır',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: cs.onSurfaceVariant),
                          ),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity:
                              ListTileControlAffinity.leading,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: 240,
                        child: DropdownButtonFormField<FuelType>(
                          value: _fuelType,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Yakıt türü',
                            helperText:
                                'Bilmiyorsanız benzin seçili kalsın.',
                          ),
                          items: FuelType.values
                              .map(
                                (e) => DropdownMenuItem(
                                  value: e,
                                  child: Text(e.label),
                                ),
                              )
                              .toList(),
                          onChanged: (v) =>
                              setState(() => _fuelType = v ?? _fuelType),
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: TextFormField(
                          controller: _consCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Tüketim (L/100km)',
                            helperText:
                                'Bilmiyorsanız 7.5 iyi bir başlangıç.',
                            prefixIcon: Icon(Icons.speed),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: TextFormField(
                          controller: _monthlyKmCtrl,
                          keyboardType:
                              const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Aylık km (opsiyonel)',
                            helperText:
                                'Aylık maliyeti de görmek isterseniz yazın.',
                            prefixIcon:
                                Icon(Icons.calendar_today_outlined),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final v in const [5.5, 6.5, 7.5, 8.5, 10.0])
                          ChoiceChip(
                            label:
                                Text('${v.toStringAsFixed(1)} L/100km'),
                            selected:
                                _consCtrl.text == v.toStringAsFixed(1),
                            onSelected: (_) => setState(
                              () => _consCtrl.text =
                                  v.toStringAsFixed(1),
                            ),
                          ),
                        ActionChip(
                          label: const Text('Bilmiyorum (7.5)'),
                          onPressed: () =>
                              setState(() => _consCtrl.text = '7.5'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  _HintRow(text: _fuelType.hint),
                ],
              ),
            ),

            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _calculate,
                icon: const Icon(Icons.calculate_outlined),
                label: const Text('HESAPLA'),
              ),
            ),

            const SizedBox(height: 12),
            _RoadAnimation(move: _carMove),
            const SizedBox(height: 8),

            if (_report != null) _Results(report: _report!),
            if (_report == null)
              const Padding(
                padding: EdgeInsets.all(24.0),
                child: Text(
                  'Sonuç görmek için "HESAPLA"ya basın.',
                  textAlign: TextAlign.center,
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: _BottomBar(
        bannerAd: _bannerAd,
        isBannerReady: _isBannerReady,
      ),
    );
  }
}

// ==== FOOTER ====
class AppFooter extends StatelessWidget {
  const AppFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(top: BorderSide(color: cs.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Image.asset(
              'assets/logos/logolab.png',
              height: 20,
              fit: BoxFit.contain,
              errorBuilder: (_, __, ___) =>
                  Icon(Icons.person, size: 20, color: cs.primary),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Created: NEO KLOTHO',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

// — Bölüm kabı
class _Section extends StatelessWidget {
  const _Section({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.child,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  height: 38,
                  width: 38,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: cs.onPrimaryContainer),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: t.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: t.textTheme.bodySmall
                              ?.copyWith(color: cs.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _HintRow extends StatelessWidget {
  const _HintRow({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.info_outline, size: 16, color: cs.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 12, color: Colors.black54),
          ),
        ),
      ],
    );
  }
}

// === SONUÇLAR ===
class _Results extends StatelessWidget {
  const _Results({required this.report});
  final FuelReport report;

  @override
  Widget build(BuildContext context) {
    final r = report.result;
    final i = report.inputs;
    final t = Theme.of(context);

    final total = i.distanceKm;
    final pts = List.generate(21, (k) {
      final x = total * (k / 20.0);
      final y = x * r.costPerKmTL;
      return Offset(x, y);
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Özet', style: t.textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _MetricCard(
              icon: Icons.speed,
              title: 'Tüketim',
              value: '${i.lPer100km.toStringAsFixed(1)} L/100km',
            ),
            _MetricCard(
              icon: Icons.straighten,
              title: 'Toplam mesafe',
              value: '${_fmt(i.distanceKm)} km',
            ),
            _MetricCard(
              icon: Icons.local_gas_station_outlined,
              title: 'Seyahat litre',
              value: '${_fmt(r.tripLiters)} L',
            ),
            _MetricCard(
              icon: Icons.payments_outlined,
              title: 'Maliyet / km',
              value: '₺ ${_fmt(r.costPerKmTL)}',
            ),
            _MetricCard(
              icon: Icons.route,
              title: 'Seyahat maliyeti',
              value: '₺ ${_fmt(r.tripCostTL)}',
            ),
            _MetricCard(
              icon: Icons.factory_outlined,
              title: 'CO₂',
              value: '${_fmt(r.tripCO2kg)} kg',
            ),
            if (r.monthlyCostTL != null)
              _MetricCard(
                icon: Icons.calendar_month_outlined,
                title: 'Aylık maliyet',
                value: '₺ ${_fmt(r.monthlyCostTL!)}',
              ),
          ],
        ),
        const SizedBox(height: 16),

        Text('Grafikler', style: t.textTheme.titleLarge),
        const SizedBox(height: 8),

        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              height: 180,
              child: _LineChart(
                points: pts,
                xLabel: 'Mesafe (km)',
                yLabel: 'Maliyet (TL)',
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              height: 180,
              child: _BarChart(
                bars: [
                  BarDatum(label: 'Litre', value: r.tripLiters),
                  BarDatum(label: 'TL', value: r.tripCostTL),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),

        Text('Detaylı Rapor', style: t.textTheme.titleLarge),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kv('Yakıt türü', i.fuelType.label),
                _kv('Yakıt fiyatı', '₺ ${_fmt(i.fuelPriceTLperL)} / L'),
                _kv('Tüketim', '${_fmt(i.lPer100km)} L/100km'),
                _kv('Toplam mesafe', '${_fmt(i.distanceKm)} km'),
                if (i.monthlyKm != null)
                  _kv('Aylık km', '${_fmt(i.monthlyKm!)}'),
                const Divider(),
                _kv('Seyahat yakıtı', '${_fmt(r.tripLiters)} L'),
                _kv('Maliyet / km', '₺ ${_fmt(r.costPerKmTL)}'),
                _kv('Seyahat maliyeti', '₺ ${_fmt(r.tripCostTL)}'),
                if (r.monthlyCostTL != null)
                  _kv('Aylık maliyet', '₺ ${_fmt(r.monthlyCostTL!)}'),
                _kv('CO₂ (seyahat)', '${_fmt(r.tripCO2kg)} kg'),
                const SizedBox(height: 6),
                const _HintRow(
                  text:
                      'CO₂ katsayıları yaklaşık değerlerdir: Benzin 2.31 kg/L, Dizel 2.68 kg/L, LPG 1.51 kg/L.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _kv(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(k)),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                v,
                textAlign: TextAlign.right,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.title,
    required this.value,
  });
  final IconData icon;
  final String title;
  final String value;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 360),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                height: 44,
                width: 44,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: cs.onPrimaryContainer),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.black54,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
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

// === Grafikler ===
class _LineChart extends StatelessWidget {
  const _LineChart({
    required this.points,
    required this.xLabel,
    required this.yLabel,
  });
  final List<Offset> points;
  final String xLabel;
  final String yLabel;
  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _LineChartPainter(
        points: points,
        xLabel: xLabel,
        yLabel: yLabel,
        labelStyle: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({
    required this.points,
    required this.xLabel,
    required this.yLabel,
    this.labelStyle,
  });
  final List<Offset> points;
  final String xLabel, yLabel;
  final TextStyle? labelStyle;
  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final pad = 28.0;
    final plot = Rect.fromLTWH(
      pad,
      8,
      size.width - pad - 8,
      size.height - pad - 16,
    );
    final minX = 0.0, maxX = points.last.dx;
    double minY = 0.0, maxY = 0.0;
    for (final p in points) {
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    if (maxY <= 0) maxY = 1.0;
    double sx(double x) =>
        plot.left + (x - minX) / (maxX == 0 ? 1 : maxX) * plot.width;
    double sy(double y) =>
        plot.bottom - (y - minY) / (maxY - minY + 1e-9) * plot.height;
    final grid = Paint()
      ..color = const Color(0x11000000)
      ..strokeWidth = 1;
    for (int i = 0; i <= 4; i++) {
      final yy = plot.top + i * plot.height / 4;
      canvas.drawLine(Offset(plot.left, yy), Offset(plot.right, yy), grid);
    }
    final axis = Paint()
      ..color = const Color(0x33000000)
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(plot.left, plot.bottom),
      Offset(plot.right, plot.bottom),
      axis,
    );
    canvas.drawLine(
      Offset(plot.left, plot.bottom),
      Offset(plot.left, plot.top),
      axis,
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.blue;
    final path = Path();
    for (int i = 0; i < points.length; i++) {
      final p = Offset(sx(points[i].dx), sy(points[i].dy));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    canvas.drawPath(path, line);
    final tpX = TextPainter(
      text: TextSpan(text: xLabel, style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    tpX.paint(canvas, Offset(plot.center.dx - tpX.width / 2, plot.bottom + 4));
    final tpY = TextPainter(
      text: TextSpan(text: yLabel, style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    tpY.paint(canvas, const Offset(4, 4));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class BarDatum {
  final String label;
  final double value;
  BarDatum({required this.label, required this.value});
}

class _BarChart extends StatelessWidget {
  const _BarChart({required this.bars});
  final List<BarDatum> bars;
  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _BarPainter(bars, Theme.of(context).textTheme.labelSmall),
      );
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.bars, this.labelStyle);
  final List<BarDatum> bars;
  final TextStyle? labelStyle;
  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final pad = 20.0;
    final plot = Rect.fromLTWH(pad, 8, size.width - 2 * pad, size.height - 32);
    final maxV =
        bars.map((b) => b.value.abs()).fold<double>(0, (a, b) => math.max(a, b));
    final bw = plot.width / (bars.length * 2 - 1);
    final axis = Paint()
      ..color = const Color(0x33000000)
      ..strokeWidth = 1.2;
    canvas.drawLine(
      Offset(plot.left, plot.bottom),
      Offset(plot.right, plot.bottom),
      axis,
    );
    for (int i = 0; i < bars.length; i++) {
      final x = plot.left + i * 2 * bw;
      final h = maxV == 0 ? 0 : (bars[i].value / maxV) * plot.height;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x.toDouble(), (plot.bottom - h).toDouble(),
            bw.toDouble(), h.toDouble()),
        const Radius.circular(6),
      );
      final paint = Paint()..color = Colors.blue.withOpacity(0.3 + 0.2 * i);
      canvas.drawRRect(r, paint);
      final tp = TextPainter(
        text: TextSpan(text: bars[i].label, style: labelStyle),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: bw + 12);
      tp.paint(
        canvas,
        Offset(x - 6 + (bw + 12 - tp.width) / 2, plot.bottom + 4),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

// === Hesaplama Modeli ===
enum FuelType { gasoline, diesel, lpg }

extension FuelTypeX on FuelType {
  String get label => switch (this) {
        FuelType.gasoline => 'Benzin',
        FuelType.diesel => 'Dizel',
        FuelType.lpg => 'LPG',
      };
  double get co2KgPerLiter => switch (this) {
        FuelType.gasoline => 2.31,
        FuelType.diesel => 2.68,
        FuelType.lpg => 1.51,
      };
  String get hint => switch (this) {
        FuelType.gasoline =>
          'Kompakt benzinli araçlar çoğunlukla 6.5–8.5 L/100km.',
        FuelType.diesel => 'Dizel araçlar genelde 5.0–7.0 L/100km.',
        FuelType.lpg => 'LPG’de 8.0–10.0 L/100km yaygın.',
      };
  static FuelType fromLabel(String s) {
    final t = s.toLowerCase();
    if (t.contains('diesel') || t.contains('dizel')) return FuelType.diesel;
    if (t.contains('lpg') || t.contains('autogas') || t.contains('gaz')) {
      return FuelType.lpg;
    }
    return FuelType.gasoline;
  }
}

class SimpleInputs {
  final FuelType fuelType;
  final double fuelPriceTLperL;
  final double distanceKm; // toplam (gidiş-dönüş dahil)
  final double lPer100km; // tahmini tüketim
  final double? monthlyKm; // opsiyonel
  const SimpleInputs({
    required this.fuelType,
    required this.fuelPriceTLperL,
    required this.distanceKm,
    required this.lPer100km,
    this.monthlyKm,
  });
}

class FuelCalcResult {
  final double costPerKmTL;
  final double tripLiters;
  final double tripCostTL;
  final double? monthlyCostTL;
  final double tripCO2kg;
  const FuelCalcResult({
    required this.costPerKmTL,
    required this.tripLiters,
    required this.tripCostTL,
    required this.tripCO2kg,
    this.monthlyCostTL,
  });
}

class SimpleCalculator {
  static FuelCalcResult compute(SimpleInputs i) {
    final costPerKm = (i.lPer100km / 100.0) * i.fuelPriceTLperL;
    final liters = i.distanceKm * i.lPer100km / 100.0;
    final tripCost = i.distanceKm * costPerKm;
    final monthly =
        (i.monthlyKm != null && i.monthlyKm! > 0) ? i.monthlyKm! * costPerKm : null;
    final co2 = liters * i.fuelType.co2KgPerLiter;
    return FuelCalcResult(
      costPerKmTL: costPerKm,
      tripLiters: liters,
      tripCostTL: tripCost,
      tripCO2kg: co2,
      monthlyCostTL: monthly,
    );
  }
}

class FuelReport {
  final SimpleInputs inputs;
  final FuelCalcResult result;
  const FuelReport({required this.inputs, required this.result});
}

// — MODELLER & vPIC SERVİS —
class Make {
  final String id;        // vPIC: Make_ID (stringe çevirdik)
  final String display;   // vPIC: Make_Name
  Make({required this.id, required this.display});
}

class Model {
  final String name;
  final String makeId;
  Model({required this.name, required this.makeId});
}

class TrimData {
  final String fuelTypeLabel;
  final double? cityLper100;
  final double? hwyLper100;
  TrimData({required this.fuelTypeLabel, this.cityLper100, this.hwyLper100});
}

class YearRange {
  final int min;
  final int max;
  YearRange(this.min, this.max);
}

/// vPIC tabanlı ücretsiz veri servisi
class VehicleDataService {
  static const _base = 'https://vpic.nhtsa.dot.gov/api/vehicles';
  static const _headers = {
    'Accept': 'application/json',
    'User-Agent': 'FlutterApp/1.0',
  };

  static Future<http.Response> _get(Uri uri) async {
    http.Response? last;
    for (int i = 0; i < 2; i++) {
      try {
        final res = await http
            .get(uri, headers: _headers)
            .timeout(const Duration(seconds: 15));
        return res;
      } catch (e) {
        last = null;
        if (i == 1) rethrow;
      }
    }
    return last!;
  }

  static Future<YearRange> getYears() async {
    final now = DateTime.now().year;
    return YearRange(now - 24, now);
  }

  /// vPIC yıl filtresiyle marka vermez; yaygın binek markaları getiriyoruz.
  static Future<List<Make>> getMakes({required int year}) async {
    final uri = Uri.parse('$_base/GetMakesForVehicleType/car?format=json');
    final res = await _get(uri);
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}');
    }
    final map = json.decode(res.body) as Map<String, dynamic>;
    final list = (map['Results'] as List).cast<Map<String, dynamic>>();
    final makes = list
        .map((m) => Make(
              id: (m['MakeId'] ?? m['Make_ID']).toString(),
              display: (m['MakeName'] ?? m['Make_Name']).toString(),
            ))
        .toList();
    makes.sort((a, b) => a.display.compareTo(b.display));
    return makes;
  }

  static Future<List<Model>> getModels({
    required String makeName,
    int? year,
  }) async {
    final y = year ?? DateTime.now().year;
    // vPIC bu uçta marka adı ister (ID değil)
    final encoded = Uri.encodeComponent(makeName);
    final uri = Uri.parse(
        '$_base/GetModelsForMakeYear/make/$encoded/modelyear/$y?format=json');
    final res = await _get(uri);
    if (res.statusCode != 200) {
      throw HttpException('HTTP ${res.statusCode}');
    }
    final map = json.decode(res.body) as Map<String, dynamic>;
    final list = (map['Results'] as List).cast<Map<String, dynamic>>();
    final models = list
        .map((m) => Model(
              name: (m['Model_Name'] ?? m['ModelName']).toString(),
              makeId: (m['Make_ID'] ?? m['MakeId'] ?? '').toString(),
            ))
        .toList();
    models.sort((a, b) => a.name.compareTo(b.name));
    return models;
  }

  /// vPIC trims/tüketim sağlamaz → boş liste döneriz (UI bu durumu anlatıyor).
  static Future<List<TrimData>> getTrims({
    required String makeId,
    required String modelName,
    int? year,
  }) async {
    return <TrimData>[];
  }
}

// — Alt bar
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    super.key,
    required this.bannerAd,
    required this.isBannerReady,
  });
  final BannerAd? bannerAd;
  final bool isBannerReady;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isBannerReady && bannerAd != null)
            SizedBox(
              height: bannerAd!.size.height.toDouble(),
              child: Center(child: AdWidget(ad: bannerAd!)),
            ),
          const AppFooter(),
        ],
      ),
    );
  }
}

String _fmt(num v) {
  if (v.abs() >= 100) return v.toStringAsFixed(0);
  if (v.abs() >= 10) return v.toStringAsFixed(1);
  return v.toStringAsFixed(2);
}

class AdIds {
  static String get bannerUnitId =>
      Platform.isAndroid
          ? 'ca-app-pub-4870041250013322/1150669171'
          : 'ca-app-pub-3940256099942544/2934735716';
  static String get rewardedInterstitialUnitId =>
      Platform.isAndroid
          ? 'ca-app-pub-4870041250013322/3163083832'
          : 'ca-app-pub-3940256099942544/6978759866';
}

// === Road Animation Widget ===
class _RoadAnimation extends StatelessWidget {
  const _RoadAnimation({required this.move});
  final Animation<double> move;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: AnimatedBuilder(
        animation: move,
        builder: (context, child) {
          final offset = move.value * 180;
          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: 24,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              Positioned(
                left: offset,
                child: Icon(
                  Icons.directions_car,
                  size: 40,
                  color: Colors.blue.shade700,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
