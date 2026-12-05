import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_colors.dart';
import '../widgets/custom_header.dart';

class _WasteCategory {
  final String id;
  final String name;
  final IconData icon;
  final double pricePerKg;
  final double co2Factor;

  const _WasteCategory({
    required this.id,
    required this.name,
    required this.icon,
    required this.pricePerKg,
    required this.co2Factor,
  });
}

class _AddressSuggestion {
  final String title;
  final String subtitle;
  final String fullLabel;
  final double lat;
  final double lon;

  const _AddressSuggestion({
    required this.title,
    required this.subtitle,
    required this.fullLabel,
    required this.lat,
    required this.lon,
  });
}

class _OrderSummary {
  final double totalWeight;
  final String totalCo2Saved;
  final int treesEquivalent;
  final double subtotalPrice;
  final int pointsToUse;
  final double discountEgp;
  final double finalPayable;
  final int earnedPoints;

  const _OrderSummary({
    required this.totalWeight,
    required this.totalCo2Saved,
    required this.treesEquivalent,
    required this.subtotalPrice,
    required this.pointsToUse,
    required this.discountEgp,
    required this.finalPayable,
    required this.earnedPoints,
  });
}

class CorporateScreen extends StatefulWidget {
  final VoidCallback? onNavigateLogin;
  final VoidCallback? onUnauthorizedHome;
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onUserDataChanged;

  const CorporateScreen({
    super.key,
    this.onNavigateLogin,
    this.onUnauthorizedHome,
    this.onHeaderProfilePressed,
    this.onUserDataChanged,
  });

  @override
  State<CorporateScreen> createState() => _CorporateScreenState();
}

class _CorporateScreenState extends State<CorporateScreen> {
  static const int _pointsPerEgp = 10;
  static const String _apiBase = 'http://localhost:5000/api';

  static const List<_WasteCategory> _wasteCategories = [
    _WasteCategory(
      id: 'plastic',
      name: 'Plastic Waste',
      icon: Icons.water_drop_outlined,
      pricePerKg: 18,
      co2Factor: 2.5,
    ),
    _WasteCategory(
      id: 'paper',
      name: 'Paper & Cardboard',
      icon: Icons.description_outlined,
      pricePerKg: 10,
      co2Factor: 1.8,
    ),
    _WasteCategory(
      id: 'glass',
      name: 'Glass Bottles',
      icon: Icons.local_drink_outlined,
      pricePerKg: 8,
      co2Factor: 0.8,
    ),
    _WasteCategory(
      id: 'cans',
      name: 'Metal & Cans',
      icon: Icons.inventory_2_outlined,
      pricePerKg: 45,
      co2Factor: 3.2,
    ),
  ];

  final MapController _mapController = MapController();
  final TextEditingController _companyNameController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();
  final Map<String, TextEditingController> _qtyControllers = {
    for (final c in _wasteCategories) c.id: TextEditingController(),
  };

  int _availablePoints = 0;
  bool _usePointsDiscount = false;
  LatLng? _coords;
  String _mapStyle = 'street';
  bool _isLocating = false;
  bool _isAuthorized = false;
  bool _checkingAuth = true;

  List<_AddressSuggestion> _suggestions = [];
  bool _isSearchingAddress = false;
  bool _showSuggestions = false;
  Timer? _searchDebounce;
  bool _skipNextSearch = false;

  final Map<String, double> _selectedMaterials = {
    'plastic': 0,
    'paper': 0,
    'glass': 0,
    'cans': 0,
  };

  bool _isSubmitting = false;
  _OrderSummary? _lastOrderSummary;
  bool _showThankYouModal = false;
  bool _showCertificate = false;
  late String _serialNumber;

  @override
  void initState() {
    super.initState();
    _serialNumber = _generateSerial();
    _addressController.addListener(_onAddressChanged);
    _checkAuthorization();
  }

  String _generateSerial() {
    final num = 100000 + Random().nextInt(900000);
    return 'ECO-$num';
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _addressController.removeListener(_onAddressChanged);
    _mapController.dispose();
    _companyNameController.dispose();
    _addressController.dispose();
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _checkAuthorization() async {
    final prefs = await SharedPreferences.getInstance();
    final token =
        prefs.getString('authToken') ?? prefs.getString('token') ?? '';
    final userStr = prefs.getString('user') ?? '';

    if (token.isEmpty || userStr.isEmpty) {
      if (mounted) {
        setState(() => _checkingAuth = false);
        widget.onNavigateLogin?.call();
      }
      return;
    }

    Map<String, dynamic>? storedUser;
    try {
      final decoded = jsonDecode(userStr);
      if (decoded is Map<String, dynamic>) {
        storedUser = decoded;
      }
    } catch (_) {}

    if (storedUser == null) {
      if (mounted) {
        setState(() => _checkingAuth = false);
        widget.onNavigateLogin?.call();
      }
      return;
    }

    final role = (storedUser['role'] ?? '').toString().toLowerCase();
    if (role != 'admin' && role != 'company') {
      if (mounted) {
        setState(() => _checkingAuth = false);
        widget.onUnauthorizedHome?.call();
      }
      return;
    }

    final name = (storedUser['companyName'] ?? storedUser['name'] ?? '')
        .toString();
    final pts = int.tryParse((storedUser['points'] ?? 0).toString()) ?? 0;

    if (mounted) {
      setState(() {
        _isAuthorized = true;
        _checkingAuth = false;
        if (_companyNameController.text.isEmpty) {
          _companyNameController.text = name;
        }
        _availablePoints = pts;
      });
    }

    try {
      final res = await http.get(
        Uri.parse('$_apiBase/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200 && mounted) {
        final fresh = jsonDecode(res.body);
        if (fresh is Map<String, dynamic> && fresh['points'] != null) {
          final freshPts = int.tryParse(fresh['points'].toString());
          if (freshPts != null) {
            setState(() => _availablePoints = freshPts);
            await prefs.setString('user', jsonEncode(fresh));
          }
        }
      }
    } catch (_) {}
  }

  void _onAddressChanged() {
    if (_skipNextSearch) {
      _skipNextSearch = false;
      return;
    }

    _searchDebounce?.cancel();
    final query = _addressController.text.trim();
    if (query.length < 2) {
      setState(() {
        _suggestions = [];
        _showSuggestions = false;
      });
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      _searchAddresses(query);
    });
  }

  Future<void> _searchAddresses(String query) async {
    if (!mounted) return;
    setState(() => _isSearchingAddress = true);

    try {
      final photonUri = Uri.parse(
        'https://photon.komoot.io/api/?q=${Uri.encodeComponent(query)}&lat=30.0444&lon=31.2357&limit=6',
      );
      final nominatimUri = Uri.parse(
        'https://nominatim.openstreetmap.org/search?format=json&q=${Uri.encodeComponent(query)}&countrycodes=eg&addressdetails=1&limit=6&accept-language=ar,en',
      );

      final responses = await Future.wait([
        http
            .get(photonUri, headers: {'User-Agent': 'EcoCycleApp/1.0'})
            .timeout(const Duration(seconds: 6))
            .catchError((_) => http.Response('{}', 500)),
        http
            .get(nominatimUri, headers: {'User-Agent': 'EcoCycleApp/1.0'})
            .timeout(const Duration(seconds: 6))
            .catchError((_) => http.Response('[]', 500)),
      ]);

      if (!mounted) return;

      final merged = <_AddressSuggestion>[];
      final seen = <String>{};

      if (responses[0].statusCode == 200) {
        final photonJson = jsonDecode(responses[0].body);
        final features = photonJson is Map
            ? (photonJson['features'] as List? ?? [])
            : [];
        for (final feat in features) {
          if (feat is! Map) continue;
          final props = feat['properties'] is Map
              ? feat['properties'] as Map
              : const {};
          final geom = feat['geometry'] is Map
              ? feat['geometry'] as Map
              : const {};
          final coordsList = geom['coordinates'] as List? ?? [];
          if (coordsList.length < 2) continue;

          final lon = double.tryParse(coordsList[0].toString());
          final lat = double.tryParse(coordsList[1].toString());
          if (lat == null || lon == null) continue;
          if (lat < 22 || lat > 31.8 || lon < 24.5 || lon > 37.0) continue;

          final key = '${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)}';
          if (seen.contains(key)) continue;
          seen.add(key);

          final title = (props['name'] ?? props['street'] ?? '').toString();
          final subParts = <String>[
            if ((props['street'] ?? '').toString().isNotEmpty &&
                props['street'].toString() != title)
              props['street'].toString(),
            if ((props['district'] ?? props['suburb'] ?? '')
                .toString()
                .isNotEmpty)
              (props['district'] ?? props['suburb']).toString(),
            if ((props['city'] ?? props['state'] ?? '').toString().isNotEmpty)
              (props['city'] ?? props['state']).toString(),
          ];

          final fullLabel = [
            title,
            ...subParts,
          ].where((s) => s.isNotEmpty).join('، ');
          if (fullLabel.isEmpty) continue;

          merged.add(
            _AddressSuggestion(
              title: title.isNotEmpty
                  ? title
                  : (subParts.isNotEmpty ? subParts.first : query),
              subtitle: subParts.join('، '),
              fullLabel: fullLabel,
              lat: lat,
              lon: lon,
            ),
          );
        }
      }

      if (responses[1].statusCode == 200) {
        final nomList = jsonDecode(responses[1].body);
        if (nomList is List) {
          for (final item in nomList) {
            if (item is! Map) continue;
            final lat = double.tryParse((item['lat'] ?? '').toString());
            final lon = double.tryParse((item['lon'] ?? '').toString());
            if (lat == null || lon == null) continue;

            final key = '${lat.toStringAsFixed(4)},${lon.toStringAsFixed(4)}';
            if (seen.contains(key)) continue;
            seen.add(key);

            final display = (item['display_name'] ?? '').toString();
            final parts = display.contains('،')
                ? display.split('،')
                : display.split(',');

            merged.add(
              _AddressSuggestion(
                title: parts.isNotEmpty ? parts.first.trim() : display,
                subtitle: parts.length > 1
                    ? parts.skip(1).take(3).join('، ').trim()
                    : '',
                fullLabel: display,
                lat: lat,
                lon: lon,
              ),
            );
          }
        }
      }

      setState(() {
        _suggestions = merged.take(7).toList();
        _showSuggestions = _suggestions.isNotEmpty;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isSearchingAddress = false);
    }
  }

  void _selectSuggestion(_AddressSuggestion place) {
    final target = LatLng(place.lat, place.lon);
    _skipNextSearch = true;
    setState(() {
      _addressController.text = place.fullLabel;
      _coords = target;
      _showSuggestions = false;
      _suggestions = [];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        _mapController.move(target, 17);
      } catch (_) {}
    });
  }

  Future<void> _fetchAddressFromCoords(double lat, double lng) async {
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&zoom=18&addressdetails=1&accept-language=ar,en',
      );
      final res = await http
          .get(uri, headers: {'User-Agent': 'EcoCycleApp/1.0'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        final display = data is Map ? data['display_name']?.toString() : null;
        if (display != null && display.isNotEmpty) {
          _skipNextSearch = true;
          setState(() => _addressController.text = display);
        }
      }
    } catch (_) {}
  }

  void _handleMapSelect(double lat, double lng) {
    final target = LatLng(lat, lng);
    setState(() {
      _coords = target;
      _showSuggestions = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        _mapController.move(target, 17);
      } catch (_) {}
    });
    _fetchAddressFromCoords(lat, lng);
  }

  Future<void> _detectCurrentLocation() async {
    setState(() => _isLocating = true);
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        _showSnack(
          'Unable to detect your location automatically. Please enable GPS or search for your address.',
        );
        return;
      }

      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        _showSnack(
          'Unable to detect your location automatically. Please allow Location permission or search for your address.',
        );
        return;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      if (!mounted) return;
      _handleMapSelect(pos.latitude, pos.longitude);
    } catch (_) {
      if (mounted) {
        _showSnack(
          'Unable to detect your location automatically. Please allow Location permission or search for your address.',
        );
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  void _clearLocation() {
    _skipNextSearch = true;
    setState(() {
      _addressController.clear();
      _coords = null;
      _suggestions = [];
      _showSuggestions = false;
    });
  }

  void _handleQuantityChange(String id, String raw) {
    final parsed = double.tryParse(raw) ?? 0;
    final clean = max(0.0, parsed);
    setState(() {
      _selectedMaterials[id] = clean;
    });
  }

  _OrderSummary _computeSummary() {
    double totalWeight = 0;
    double totalCo2 = 0;
    double rawSubtotal = 0;

    for (final cat in _wasteCategories) {
      final weight = _selectedMaterials[cat.id] ?? 0;
      totalWeight += weight;
      totalCo2 += weight * cat.co2Factor;
      rawSubtotal += weight * cat.pricePerKg;
    }

    final subtotalPrice = double.parse(rawSubtotal.toStringAsFixed(2));
    final treesEquivalent = (totalCo2 / 21).round();
    final earnedPoints = (subtotalPrice * _pointsPerEgp).round();

    int pointsToUse = 0;
    double discountEgp = 0;

    if (_usePointsDiscount &&
        _availablePoints >= _pointsPerEgp &&
        subtotalPrice > 0) {
      final maxBillPoints = (subtotalPrice * _pointsPerEgp).floor();
      final usable = min(_availablePoints, maxBillPoints);
      pointsToUse = (usable ~/ _pointsPerEgp) * _pointsPerEgp;
      discountEgp = pointsToUse / _pointsPerEgp;
    }

    final finalPayable = double.parse(
      max(0.0, subtotalPrice - discountEgp).toStringAsFixed(2),
    );

    return _OrderSummary(
      totalWeight: totalWeight,
      totalCo2Saved: totalCo2.toStringAsFixed(1),
      treesEquivalent: treesEquivalent,
      subtotalPrice: subtotalPrice,
      pointsToUse: pointsToUse,
      discountEgp: discountEgp,
      finalPayable: finalPayable,
      earnedPoints: earnedPoints,
    );
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _handleSubmitOrder(_OrderSummary currentSummary) async {
    if (_companyNameController.text.trim().isEmpty) {
      _showSnack('Please enter your Company / Organization Name.');
      return;
    }

    if (_coords == null || _addressController.text.trim().isEmpty) {
      _showSnack(
        'Please pin your exact company location on the map (via Search, GPS, or clicking the map) before submitting.',
      );
      return;
    }

    if (currentSummary.totalWeight <= 0) {
      _showSnack('Please enter quantities for at least one material (in kg).');
      return;
    }

    final prefs = await SharedPreferences.getInstance();
    final token =
        prefs.getString('authToken') ?? prefs.getString('token') ?? '';
    if (token.isEmpty) {
      _showSnack('Session expired. Please login again.');
      widget.onNavigateLogin?.call();
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final res = await http.post(
        Uri.parse('$_apiBase/pickups'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'address': _addressController.text.trim(),
          'latitude': _coords!.latitude,
          'longitude': _coords!.longitude,
          'pickupType': 'company',
          'items': _selectedMaterials,
          'totalEstimation': currentSummary.earnedPoints,
          'totalPrice': currentSummary.subtotalPrice,
          'pointsUsed': currentSummary.pointsToUse,
          'discountAmount': currentSummary.discountEgp,
          'finalPrice': currentSummary.finalPayable,
        }),
      );

      if (!mounted) return;

      if (res.statusCode < 200 || res.statusCode >= 300) {
        String errMsg = 'Failed to submit corporate pickup request.';
        try {
          final errJson = jsonDecode(res.body);
          if (errJson is Map && errJson['message'] != null) {
            errMsg = errJson['message'].toString();
          }
        } catch (_) {}
        _showSnack(errMsg);
        return;
      }

      final nextBalance = currentSummary.pointsToUse > 0
          ? max(0, _availablePoints - currentSummary.pointsToUse)
          : _availablePoints;

      setState(() {
        _lastOrderSummary = currentSummary;
        _showThankYouModal = true;
        _availablePoints = nextBalance;
        _usePointsDiscount = false;
        for (final key in _selectedMaterials.keys) {
          _selectedMaterials[key] = 0;
        }
        for (final ctrl in _qtyControllers.values) {
          ctrl.clear();
        }
      });

      if (currentSummary.pointsToUse > 0) {
        final userStr = prefs.getString('user');
        if (userStr != null && userStr.isNotEmpty) {
          try {
            final parsedUser = jsonDecode(userStr);
            if (parsedUser is Map<String, dynamic>) {
              parsedUser['points'] = nextBalance;
              await prefs.setString('user', jsonEncode(parsedUser));
            }
          } catch (_) {}
        }
      }
      widget.onUserDataChanged?.call();
    } catch (_) {
      _showSnack('Server connection error.');
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _resetOrderFlow() {
    setState(() {
      _showThankYouModal = false;
      _showCertificate = false;
      _lastOrderSummary = null;
      _serialNumber = _generateSerial();
    });
  }

  void _showCertificateDialog(_OrderSummary summaryToShow) {
    final orgName = _companyNameController.text.trim().isEmpty
        ? 'Eco Partner Organization'
        : _companyNameController.text.trim();
    final now = DateTime.now();
    final dateStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.primary, width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Image.asset(
                      'images/Ecocycle.png',
                      height: 36,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.eco_rounded,
                        color: AppColors.primary,
                        size: 32,
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'ECOCYCLE B2B INVOICE & ESG CERTIFICATE',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                    letterSpacing: 0.6,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                const Text(
                  'CERTIFICATE & PURCHASE SUMMARY',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textDark,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                const Text(
                  'SUSTAINABLE PROCUREMENT & CARBON OFFSET RECOGNITION',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                const Text(
                  'Issued to',
                  style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
                const SizedBox(height: 4),
                Text(
                  orgName,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: AppColors.primaryDark,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 10),
                Text(
                  'for purchasing ${summaryToShow.totalWeight} kg of recycled materials '
                  '(Total Paid: ${summaryToShow.finalPayable} EGP), '
                  'preventing ${summaryToShow.totalCo2Saved} kg of CO₂ emissions.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textDark,
                    height: 1.5,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 18),
                const Divider(color: AppColors.border),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'EcoCycle Operations',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textDark,
                          ),
                        ),
                        Text(
                          'Authorized Signature',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'Date: $dateStr',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textDark,
                          ),
                        ),
                        Text(
                          'Serial: $_serialNumber',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _resetOrderFlow();
                    },
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: const Text('Done & Start New Order'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_checkingAuth) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    if (!_isAuthorized) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: SizedBox.shrink(),
      );
    }

    final summary = _computeSummary();
    final activeSummary = _lastOrderSummary ?? summary;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          CustomHeader(
            showBackground: true,
            onProfilePressed: widget.onHeaderProfilePressed,
            onUserDataChanged: () {
              _checkAuthorization();
              widget.onUserDataChanged?.call();
            },
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1150),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildBanner(summary),
                      const SizedBox(height: 16),
                      _buildCompanyInfoAndMapCard(),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth >= 880;
                          if (isWide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: _buildOrderFormCard(summary),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  flex: 2,
                                  child: _buildImpactCard(
                                    summary,
                                    activeSummary,
                                  ),
                                ),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              _buildOrderFormCard(summary),
                              const SizedBox(height: 16),
                              _buildImpactCard(summary, activeSummary),
                            ],
                          );
                        },
                      ),
                      if (_showThankYouModal && _lastOrderSummary != null) ...[
                        const SizedBox(height: 18),
                        _buildThankYouBanner(_lastOrderSummary!),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBanner(_OrderSummary summary) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF065F46), Color(0xFF059669)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runSpacing: 14,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'B2B & ENTERPRISE PORTAL',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Corporate Sustainability & Bulk Purchasing',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Purchase sorted recyclable materials by the kilogram, redeem your EcoPoints for instant invoice discounts (10 Pts = 1 EGP), and earn new points on every completed order.',
                  style: TextStyle(
                    color: Color(0xFFECFDF5),
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _bannerStatBox('Total Weight', '${summary.totalWeight} kg'),
              const SizedBox(width: 10),
              _bannerStatBox(
                'Net Payable',
                '${summary.finalPayable} EGP',
                highlight: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bannerStatBox(String label, String val, {bool highlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? Colors.white : Colors.white.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: highlight ? AppColors.textMuted : const Color(0xFFD1FAE5),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            val,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
              color: highlight ? AppColors.primary : Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompanyInfoAndMapCard() {
    final tileUrl = _mapStyle == 'satellite'
        ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
        : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 760;
              final nameField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.business_rounded,
                        size: 17,
                        color: AppColors.primary,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Company / Organization Name:',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textDark,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _companyNameController,
                    decoration: InputDecoration(
                      hintText: 'Enter company name...',
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.background,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ],
              );

              final addressField = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.location_on_rounded,
                        size: 17,
                        color: AppColors.primary,
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Company Delivery Location (Search, GPS, or Click Map):',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _addressController,
                          decoration: InputDecoration(
                            hintText: 'Search for a location...',
                            isDense: true,
                            filled: true,
                            fillColor: AppColors.background,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            suffixIcon: _isSearchingAddress
                                ? const Padding(
                                    padding: EdgeInsets.all(10),
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                  )
                                : (_addressController.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(
                                            Icons.close,
                                            size: 18,
                                          ),
                                          onPressed: _clearLocation,
                                        )
                                      : null),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                        onPressed: _isLocating ? null : _detectCurrentLocation,
                        icon: const Icon(Icons.my_location, size: 17),
                        label: Text(
                          _isLocating ? 'Locating...' : 'Use My GPS',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                  if (_showSuggestions && _suggestions.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 200),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: _suggestions.length,
                        separatorBuilder: (_, _) =>
                            const Divider(height: 1, color: AppColors.border),
                        itemBuilder: (_, idx) {
                          final s = _suggestions[idx];
                          return ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.location_on_outlined,
                              color: AppColors.primary,
                              size: 18,
                            ),
                            title: Text(
                              s.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                            subtitle: s.subtitle.isNotEmpty
                                ? Text(
                                    s.subtitle,
                                    style: const TextStyle(fontSize: 11),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  )
                                : null,
                            onTap: () => _selectSuggestion(s),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              );

              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: nameField),
                    const SizedBox(width: 14),
                    Expanded(child: addressField),
                  ],
                );
              }
              return Column(
                children: [nameField, const SizedBox(height: 12), addressField],
              );
            },
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                _coords != null
                    ? '✓ Pinned (${_coords!.latitude.toStringAsFixed(5)}, ${_coords!.longitude.toStringAsFixed(5)}) — Click anywhere on map to adjust:'
                    : 'No location pinned yet — search above, click "Use My GPS", or click on the map:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _coords != null
                      ? AppColors.primary
                      : AppColors.textMuted,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _mapStyleBtn('Map', 'street'),
                  const SizedBox(width: 6),
                  _mapStyleBtn('Satellite', 'satellite'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            height: 260,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _coords != null ? AppColors.primary : AppColors.border,
                width: _coords != null ? 1.8 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _coords ?? const LatLng(26.8206, 30.8025),
                initialZoom: _coords != null ? 16 : 6,
                onTap: (_, pt) => _handleMapSelect(pt.latitude, pt.longitude),
              ),
              children: [
                TileLayer(
                  urlTemplate: tileUrl,
                  userAgentPackageName: 'com.ecocycle.app',
                ),
                if (_coords != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _coords!,
                        width: 44,
                        height: 44,
                        child: const Icon(
                          Icons.location_pin,
                          color: Colors.red,
                          size: 42,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapStyleBtn(String label, String style) {
    final active = _mapStyle == style;
    return GestureDetector(
      onTap: () => setState(() => _mapStyle = style),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: active ? Colors.white : AppColors.textDark,
          ),
        ),
      ),
    );
  }

  Widget _buildOrderFormCard(_OrderSummary summary) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Order Recyclable Materials (By Kg)',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 14),
          for (final cat in _wasteCategories) _buildMaterialRow(cat),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Subtotal (${summary.totalWeight} kg):',
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${summary.subtotalPrice} EGP',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Checkbox(
                      value: _usePointsDiscount,
                      activeColor: AppColors.primary,
                      onChanged:
                          (_availablePoints >= _pointsPerEgp &&
                              summary.subtotalPrice > 0)
                          ? (v) =>
                                setState(() => _usePointsDiscount = v ?? false)
                          : null,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Redeem EcoPoints for Instant Discount',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Your Balance: $_availablePoints Pts (10 Pts = 1 EGP)',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_usePointsDiscount && summary.discountEgp > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.badgeGreen,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '-${summary.discountEgp} EGP',
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                  ],
                ),
                const Divider(color: AppColors.border),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Total Amount Due:',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            '+ You will earn ${summary.earnedPoints} EcoPoints (10 Pts = 1 EGP)',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${summary.finalPayable} EGP',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _isSubmitting
                  ? null
                  : () => _handleSubmitOrder(summary),
              icon: const Icon(Icons.check_circle_outline, size: 20),
              label: Text(
                _isSubmitting
                    ? 'Submitting Order...'
                    : 'Confirm Order (${summary.finalPayable} EGP)',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMaterialRow(_WasteCategory cat) {
    final qty = _selectedMaterials[cat.id] ?? 0;
    final rowTotal = qty * cat.pricePerKg;
    final ptsPerKg = (cat.pricePerKg * _pointsPerEgp).round();
    final rowPts = (rowTotal * _pointsPerEgp).round();

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppColors.badgeGreen,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(cat.icon, color: AppColors.primary, size: 22),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  cat.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: AppColors.textDark,
                  ),
                ),
                Text(
                  '${cat.pricePerKg} EGP = +$ptsPerKg Pts / kg',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.textMuted,
                  ),
                ),
                if (qty > 0)
                  Text(
                    'Subtotal: $rowTotal EGP (+$rowPts Pts)',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 78,
            child: TextField(
              controller: _qtyControllers[cat.id],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textAlign: TextAlign.center,
              onChanged: (v) => _handleQuantityChange(cat.id, v),
              decoration: InputDecoration(
                hintText: '0',
                suffixText: 'kg',
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 9,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImpactCard(
    _OrderSummary liveSummary,
    _OrderSummary activeSummary,
  ) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Environmental Impact & Rewards',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 14),
          _metricTile(
            Icons.monetization_on_outlined,
            '+${liveSummary.earnedPoints} Pts',
            'EcoPoints Earned (10 Pts = 1 EGP)',
          ),
          const SizedBox(height: 10),
          _metricTile(
            Icons.cloud_done_outlined,
            '${liveSummary.totalCo2Saved} kg',
            'CO₂ Emissions Prevented',
          ),
          const SizedBox(height: 10),
          _metricTile(
            Icons.park_outlined,
            '${liveSummary.treesEquivalent} Trees',
            'Equivalent Annual Absorption',
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _showCertificate
                  ? AppColors.badgeGreen
                  : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                Icon(
                  _showCertificate
                      ? Icons.verified_rounded
                      : Icons.lock_outline,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    _showCertificate
                        ? 'Your EcoCycle Invoice & ESG Certificate is unlocked!'
                        : 'Confirm a bulk purchase order to unlock your official EcoCycle Invoice & ESG Certificate.',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_showCertificate) ...[
            const SizedBox(height: 10),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _showCertificateDialog(activeSummary),
              icon: const Icon(Icons.workspace_premium_outlined, size: 18),
              label: const Text('View Official ESG Certificate'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metricTile(IconData icon, String title, String subtitle) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.badgeGreen,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.primary, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textDark,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThankYouBanner(_OrderSummary orderSummary) {
    final org = _companyNameController.text.trim().isEmpty
        ? 'your company'
        : _companyNameController.text.trim();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.primary, width: 1.5),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            color: AppColors.primary,
            size: 40,
          ),
          const SizedBox(height: 8),
          const Text(
            'Thank You for Your Order!',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w900,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Your bulk recycling purchase for $org has been submitted and is awaiting Admin approval before dispatch.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          Text(
            'Net Payable: ${orderSummary.finalPayable} EGP  •  Pending Points: +${orderSummary.earnedPoints} Pts',
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  setState(() => _showCertificate = true);
                  _showCertificateDialog(orderSummary);
                },
                icon: const Icon(Icons.description_outlined, size: 18),
                label: const Text('Download & View Official Certificate'),
              ),
              OutlinedButton(
                onPressed: _resetOrderFlow,
                child: const Text('Done & Start New Order'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
