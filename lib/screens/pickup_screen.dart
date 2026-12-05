import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../core/app_colors.dart';
import '../widgets/custom_header.dart';

class _WasteItemConfig {
  final String id;
  final String label;
  final double unitPrice;
  final IconData icon;

  const _WasteItemConfig({
    required this.id,
    required this.label,
    required this.unitPrice,
    required this.icon,
  });
}

const double _kPointsPerEgp = 10.0;
const String _kApiBase = 'http://localhost:5000/api';

const List<_WasteItemConfig> _kWasteItems = [
  _WasteItemConfig(
    id: 'paper',
    label: 'Paper',
    unitPrice: 0.02, // 0.2 Pts/unit
    icon: Icons.description_outlined,
  ),
  _WasteItemConfig(
    id: 'Cardboard',
    label: 'Cardboard',
    unitPrice: 1.2, // 12 Pts/unit
    icon: Icons.inventory_2_outlined,
  ),
  _WasteItemConfig(
    id: 'cans',
    label: 'Cans',
    unitPrice: 0.25, // 2.5 Pts/unit
    icon: Icons.local_drink_outlined,
  ),
  _WasteItemConfig(
    id: 'plastic',
    label: 'Plastic Containers',
    unitPrice: 0.2, // 2 Pts/unit
    icon: Icons.water_drop_outlined,
  ),
];

class PickupScreen extends StatefulWidget {
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onUserDataChanged;
  final VoidCallback? onLogoutPressed;
  final Map<String, dynamic>? scannedItem;
  final VoidCallback? onNavigateToLogin;
  final VoidCallback? onBackToHome;

  const PickupScreen({
    super.key,
    this.onHeaderProfilePressed,
    this.onUserDataChanged,
    this.onLogoutPressed,
    this.scannedItem,
    this.onNavigateToLogin,
    this.onBackToHome,
  });

  @override
  State<PickupScreen> createState() => _PickupScreenState();
}

class _PickupScreenState extends State<PickupScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _addressCtrl = TextEditingController(
    text: 'Cairo, Egypt',
  );
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _dateCtrl = TextEditingController();
  final TextEditingController _timeCtrl = TextEditingController();

  LatLng _selectedLocation = const LatLng(30.0444, 31.2357);
  String _pickupType = 'home';
  String _mapLayer = 'street'; // 'street' or 'satellite'

  bool _isLocating = false;
  bool _isSearchingMap = false;
  bool _isSubmitting = false;
  String? _errorMsg;
  Map<String, dynamic>? _scannedBanner;

  final Map<String, int> _quantities = {
    'paper': 0,
    'Cardboard': 0,
    'cans': 0,
    'plastic': 0,
  };

  @override
  void initState() {
    super.initState();
    _applyScannedItem(widget.scannedItem);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _getCurrentLocation(silent: true);
    });
  }

  @override
  void didUpdateWidget(covariant PickupScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.scannedItem != oldWidget.scannedItem &&
        widget.scannedItem != null) {
      _applyScannedItem(widget.scannedItem);
    }
  }

  void _applyScannedItem(Map<String, dynamic>? item) {
    if (item == null) return;

    final rawItems = item['items'];
    if (rawItems is Map && rawItems.isNotEmpty) {
      setState(() {
        rawItems.forEach((rawKey, rawVal) {
          final matchedKey = _quantities.keys.firstWhere(
            (k) => k.toLowerCase() == rawKey.toString().trim().toLowerCase(),
            orElse: () => '',
          );
          if (matchedKey.isNotEmpty) {
            final parsed = double.tryParse(rawVal?.toString() ?? '0') ?? 0;
            final qty = parsed.round();
            if (qty > 0) {
              _quantities[matchedKey] = qty;
            }
          }
        });
        _scannedBanner = item;
      });
      return;
    }

    final rawId = (item['id'] ?? '').toString().trim();
    if (rawId.isEmpty) return;

    final matchedKey = _quantities.keys.firstWhere(
      (k) => k.toLowerCase() == rawId.toLowerCase(),
      orElse: () => '',
    );

    if (matchedKey.isNotEmpty) {
      final parsedDouble = double.tryParse(item['quantity']?.toString() ?? '1');
      final qty = parsedDouble != null ? parsedDouble.round() : 1;
      setState(() {
        _quantities[matchedKey] = qty < 1 ? 1 : qty;
        _scannedBanner = item;
      });
    }
  }

  @override
  void dispose() {
    _addressCtrl.dispose();
    _searchCtrl.dispose();
    _dateCtrl.dispose();
    _timeCtrl.dispose();
    _mapController.dispose();
    super.dispose();
  }

  double get _rawTotalEgp {
    return _kWasteItems.fold(0.0, (sum, item) {
      final qty = _quantities[item.id] ?? 0;
      return sum + (qty * item.unitPrice);
    });
  }

  double get _totalEgp => double.parse(_rawTotalEgp.toStringAsFixed(3));

  double get _totalPoints =>
      double.parse((_rawTotalEgp * _kPointsPerEgp).toStringAsFixed(2));

  String get _formattedPoints {
    final pts = _totalPoints;
    if (pts == pts.roundToDouble()) {
      return pts.toInt().toString();
    }
    return pts.toString();
  }

  void _updateQuantity(String id, int delta) {
    setState(() {
      final current = _quantities[id] ?? 0;
      _quantities[id] = (current + delta).clamp(0, 999);
    });
  }

  Future<void> _fetchAddressFromCoords(double lat, double lng) async {
    try {
      final url =
          'https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng&accept-language=en,ar';
      final res = await _xhrRequest('GET', url);
      if (res != null && res.$1 >= 200 && res.$1 < 300) {
        final decoded = jsonDecode(res.$2);
        final displayName = decoded is Map
            ? decoded['display_name']?.toString()
            : null;
        if (displayName != null && displayName.isNotEmpty && mounted) {
          setState(() {
            _addressCtrl.text = displayName;
          });
        }
      }
    } catch (_) {}
  }

  void _moveMapTo(double lat, double lng, {double zoom = 15.5}) {
    final newPos = LatLng(lat, lng);
    setState(() {
      _selectedLocation = newPos;
    });
    try {
      _mapController.move(newPos, zoom);
    } catch (_) {}
    _fetchAddressFromCoords(lat, lng);
  }

  Future<void> _getCurrentLocation({bool silent = false}) async {
    if (!mounted) return;
    setState(() {
      _isLocating = true;
      if (!silent) _errorMsg = null;
    });

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (!mounted) return;
        setState(() => _isLocating = false);
        if (!silent) {
          setState(() {
            _errorMsg = 'Please enable GPS / Location services.';
          });
        }
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          if (!mounted) return;
          setState(() => _isLocating = false);
          if (!silent) {
            setState(() {
              _errorMsg = 'Location permission denied.';
            });
          }
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        setState(() => _isLocating = false);
        if (!silent) {
          setState(() {
            _errorMsg = 'Location permissions are permanently denied.';
          });
        }
        return;
      }

      final Position pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      if (!mounted) return;
      setState(() => _isLocating = false);
      _moveMapTo(pos.latitude, pos.longitude, zoom: 16.0);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLocating = false;
        if (!silent) {
          _errorMsg = 'Unable to access GPS. Please search your area on the map or pick a point.';
        }
      });
    }
  }

  Future<void> _handleMapSearch() async {
    final query = _searchCtrl.text.trim();
    if (query.isEmpty || _isSearchingMap) return;

    final coordMatch = RegExp(r'^(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)$')
        .firstMatch(query);
    if (coordMatch != null) {
      final lat = double.tryParse(coordMatch.group(1)!);
      final lng = double.tryParse(coordMatch.group(2)!);
      if (lat != null &&
          lng != null &&
          lat >= -90 &&
          lat <= 90 &&
          lng >= -180 &&
          lng <= 180) {
        setState(() => _errorMsg = null);
        _moveMapTo(lat, lng, zoom: 16.0);
        return;
      }
    }

    setState(() {
      _isSearchingMap = true;
      _errorMsg = null;
    });

    try {
      final url =
          'https://nominatim.openstreetmap.org/search?format=json&q=${Uri.encodeComponent(query)}&limit=1';
      final res = await _xhrRequest('GET', url);
      if (!mounted) return;

      if (res != null && res.$1 >= 200 && res.$1 < 300) {
        final decoded = jsonDecode(res.$2);
        if (decoded is List && decoded.isNotEmpty) {
          final first = decoded.first;
          final lat = double.tryParse(first['lat']?.toString() ?? '');
          final lon = double.tryParse(first['lon']?.toString() ?? '');
          if (lat != null && lon != null) {
            _moveMapTo(lat, lon, zoom: 15.0);
            final displayName = first['display_name']?.toString();
            if (displayName != null && displayName.isNotEmpty) {
              setState(() => _addressCtrl.text = displayName);
            }
            return;
          }
        }
      }

      setState(() {
        _errorMsg =
            'Location "$query" not found. Try a nearby street or district name.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMsg = 'Failed to search location. Please try again.';
      });
    } finally {
      if (mounted) setState(() => _isSearchingMap = false);
    }
  }

  Future<void> _handleSubmit() async {
    setState(() => _errorMsg = null);

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('authToken') ?? prefs.getString('token');

    if (token == null || token.isEmpty) {
      setState(() {
        _errorMsg = 'You must be logged in first to submit a pickup order.';
      });
      if (widget.onNavigateToLogin != null) {
        Future.delayed(const Duration(milliseconds: 1200), () {
          if (mounted) widget.onNavigateToLogin!();
        });
      }
      return;
    }

    if (_addressCtrl.text.trim().isEmpty) {
      setState(() {
        _errorMsg = 'Please enter or select your pickup address on the map.';
      });
      return;
    }

    if (_totalPoints <= 0) {
      setState(() {
        _errorMsg =
            'Please select at least one recyclable item before submitting.';
      });
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final res = await _xhrRequest(
        'POST',
        '$_kApiBase/pickups',
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: {
          'address': _addressCtrl.text.trim(),
          'latitude': _selectedLocation.latitude,
          'longitude': _selectedLocation.longitude,
          'pickupType': _pickupType,
          'schedule': {
            'date': _dateCtrl.text.trim(),
            'time': _timeCtrl.text.trim(),
          },
          'items': _quantities,
          'totalPrice': _totalEgp,
          'totalEstimation': _totalPoints,
        },
      );

      if (!mounted) return;

      if (res == null) {
        setState(() {
          _errorMsg = 'Cannot connect to server (Port 5000). Please make sure the backend is running.';
        });
        return;
      }

      dynamic data;
      try {
        data = jsonDecode(res.$2);
      } catch (_) {
        data = null;
      }

      if (res.$1 < 200 || res.$1 >= 300) {
        final msg = data is Map ? data['message'] : null;
        final formatted = msg is List
            ? msg.join(', ')
            : (msg?.toString() ?? 'Failed to submit pickup order.');
        setState(() => _errorMsg = formatted);
        return;
      }

      final code = (data is Map ? data['code'] : null)?.toString() ?? 'REQ-NEW';
      await _showThankYouDialog(
        code: code,
        pointsText: _formattedPoints,
        egpValue: _totalEgp,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMsg = 'Cannot connect to server (Port 5000). Please make sure the backend is running.';
      });
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _showThankYouDialog({
    required String code,
    required String pointsText,
    required double egpValue,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.check_circle, color: Color(0xFF006847), size: 56),
            const SizedBox(height: 12),
            const Text(
              'Thank You from EcoCycle!',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Your recycling pickup request has been received and sent to the EcoCycle Admin Team for review and courier dispatch.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: [
                  Text(
                    'ORDER CODE: $code',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'ESTIMATED REWARD: +$pointsText Pts ($egpValue EGP)',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                      color: Color(0xFF006847),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                Navigator.pop(ctx);
                widget.onBackToHome?.call();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF006847),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Text(
                'Back to Home',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<(int, String)?> _xhrRequest(
    String method,
    String url, {
    Map<String, String>? headers,
    Map<String, dynamic>? body,
  }) {
    final completer = Completer<(int, String)?>();
    try {
      final xhr = web.XMLHttpRequest();
      xhr.open(method, url);
      headers?.forEach((k, v) {
        xhr.setRequestHeader(k, v);
      });

      late final JSFunction onLoadEndFn;
      late final JSFunction onErrorFn;

      onLoadEndFn = ((web.Event _) {
        xhr.removeEventListener('loadend', onLoadEndFn);
        xhr.removeEventListener('error', onErrorFn);
        if (!completer.isCompleted) {
          completer.complete((xhr.status, xhr.responseText));
        }
      }).toJS;

      onErrorFn = ((web.Event _) {
        xhr.removeEventListener('loadend', onLoadEndFn);
        xhr.removeEventListener('error', onErrorFn);
        if (!completer.isCompleted) {
          completer.complete(null);
        }
      }).toJS;

      xhr.addEventListener('loadend', onLoadEndFn);
      xhr.addEventListener('error', onErrorFn);

      if (body != null) {
        xhr.send(jsonEncode(body).toJS);
      } else {
        xhr.send();
      }
    } catch (_) {
      if (!completer.isCompleted) completer.complete(null);
    }
    return completer.future;
  }

  String get _tileUrl {
    if (_mapLayer == 'satellite') {
      return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';
    }
    return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  }

  @override
  Widget build(BuildContext context) {
    final double screenWidth = MediaQuery.of(context).size.width;
    final bool isSmallScreen = screenWidth < 360;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          CustomHeader(
            showBackground: true,
            onProfilePressed: widget.onHeaderProfilePressed,
            onUserDataChanged: widget.onUserDataChanged,
            onLogoutPressed: widget.onLogoutPressed,
          ),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isSmallScreen ? 12 : 18,
                      vertical: 16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RichText(
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: isSmallScreen ? 20 : 24,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textDark,
                              letterSpacing: -0.5,
                            ),
                            children: const [
                              TextSpan(text: 'SCHEDULE A '),
                              TextSpan(
                                text: 'PICKUP',
                                style: TextStyle(color: Color(0xFF006847)),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _buildMapCard(isSmallScreen),
                        const SizedBox(height: 16),
                        if (_scannedBanner != null) _buildScannedBanner(),
                        if (_errorMsg != null && _errorMsg!.isNotEmpty)
                          _buildErrorBanner(),
                        _buildFormCard(isSmallScreen),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMapCard(bool isSmallScreen) {
    return Container(
      height: isSmallScreen ? 230 : 270,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _selectedLocation,
                initialZoom: 13.0,
                onTap: (_, point) {
                  setState(() => _selectedLocation = point);
                  _fetchAddressFromCoords(point.latitude, point.longitude);
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: _tileUrl,
                  userAgentPackageName: 'com.example.ecocycle_app',
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: _selectedLocation,
                      width: 44,
                      height: 44,
                      child: const Icon(
                        Icons.location_on,
                        color: AppColors.error,
                        size: 40,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            Positioned(
              top: 10,
              left: 10,
              right: 10,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  SizedBox(
                    width: isSmallScreen ? 180 : 230,
                    child: Material(
                      elevation: 2,
                      borderRadius: BorderRadius.circular(10),
                      child: TextField(
                        controller: _searchCtrl,
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          hintText: 'Search area or lat, lng...',
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          suffixIcon: IconButton(
                            icon: _isSearchingMap
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.search, size: 18),
                            onPressed: _handleMapSearch,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (_) => _handleMapSearch(),
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 6,
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _layerToggleBtn('Map', 'street'),
                        _layerToggleBtn('Satellite', 'satellite'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              bottom: 10,
              left: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  '${_selectedLocation.latitude.toStringAsFixed(4)}, ${_selectedLocation.longitude.toStringAsFixed(4)}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textDark,
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 10,
              right: 10,
              child: FloatingActionButton.small(
                onPressed: _isLocating ? null : () => _getCurrentLocation(),
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF006847),
                elevation: 3,
                child: _isLocating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Color(0xFF006847),
                        ),
                      )
                    : const Icon(Icons.my_location, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _layerToggleBtn(String label, String layerKey) {
    final active = _mapLayer == layerKey;
    return InkWell(
      onTap: () => setState(() => _mapLayer = layerKey),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF006847) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: active ? Colors.white : AppColors.textDark,
          ),
        ),
      ),
    );
  }

  Widget _buildScannedBanner() {
    final hasMultiItems =
        _scannedBanner?['items'] is Map &&
        (_scannedBanner!['items'] as Map).length > 1;
    final qty = _scannedBanner?['quantity'] ?? 1;
    final label = _scannedBanner?['label'] ?? '';
    final summaryText = hasMultiItems
        ? 'Auto-filled from AI Scanner: $label'
        : 'Auto-filled from AI Scanner: ${qty}x $label';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.badgeGreen,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.memory, color: Color(0xFF006847), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              summaryText,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFF006847),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 16),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () => setState(() => _scannedBanner = null),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFE4E6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFE11D48), size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMsg!,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Color(0xFFE11D48),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormCard(bool isSmallScreen) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(isSmallScreen ? 14 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Pickup Address',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: AppColors.textDark,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _isLocating ? null : () => _getCurrentLocation(),
                icon: const Icon(Icons.gps_fixed, size: 15),
                label: Text(
                  _isLocating ? 'Locating...' : 'Auto-fill with GPS',
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
          TextField(
            controller: _addressCtrl,
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Click on the map or use GPS...',
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Pickup Location Type',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Home Pickup')),
                  selected: _pickupType == 'home',
                  selectedColor: AppColors.badgeGreen,
                  onSelected: (_) => setState(() => _pickupType = 'home'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ChoiceChip(
                  label: const Center(child: Text('Office / Store')),
                  selected: _pickupType == 'office',
                  selectedColor: AppColors.badgeGreen,
                  onSelected: (_) => setState(() => _pickupType = 'office'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Preferred Date & Time',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _dateCtrl,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: 'YYYY-MM-DD',
                    prefixIcon: const Icon(Icons.calendar_today, size: 16),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _timeCtrl,
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    hintText: 'HH:MM',
                    prefixIcon: const Icon(Icons.access_time, size: 16),
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Select Recyclable Items',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 14.5,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 10),
          ..._kWasteItems.map((item) {
            final qty = _quantities[item.id] ?? 0;
            final ptsPerUnit = double.parse(
              (item.unitPrice * _kPointsPerEgp).toStringAsFixed(2),
            );
            final multiMap = _scannedBanner?['items'];
            final isHighlighted = multiMap is Map
                ? multiMap.keys.any(
                    (k) => k.toString().toLowerCase() == item.id.toLowerCase(),
                  )
                : (_scannedBanner?['id']?.toString().toLowerCase() ?? '') ==
                      item.id.toLowerCase();

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isHighlighted ? const Color(0xFFECFDF5) : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isHighlighted
                      ? const Color(0xFF006847)
                      : AppColors.border,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.badgeGreen,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      item.icon,
                      color: const Color(0xFF006847),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: AppColors.textDark,
                          ),
                        ),
                        Text(
                          '(${item.unitPrice} EGP = $ptsPerUnit Pts/unit)',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(
                          Icons.remove_circle_outline,
                          color: Color(0xFF006847),
                          size: 22,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () => _updateQuantity(item.id, -1),
                      ),
                      SizedBox(
                        width: 30,
                        child: Text(
                          '$qty',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.add_circle_outline,
                          color: Color(0xFF006847),
                          size: 22,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: () => _updateQuantity(item.id, 1),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.badgeGreen,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Estimated EcoPoints (10 Pts = 1 EGP • Value: $_totalEgp EGP):',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                      color: AppColors.textDark,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$_formattedPoints Pts',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF006847),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _isSubmitting ? null : _handleSubmit,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF006847),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                _isSubmitting ? 'SENDING ORDER...' : 'SUBMIT PICKUP REQUEST',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
