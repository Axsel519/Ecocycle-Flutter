import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../core/app_colors.dart';
import '../widgets/custom_header.dart';

class _DeliveryOrder {
  final String id;
  final String code;
  final String status;
  final String requesterName;
  final String? requesterPhone;
  final String address;
  final double? lat;
  final double? lng;
  final String itemsText;
  final String scheduleText;
  final String source;
  final int totalEstimation;
  final double totalPrice;
  final bool isMasked;

  const _DeliveryOrder({
    required this.id,
    required this.code,
    required this.status,
    required this.requesterName,
    required this.requesterPhone,
    required this.address,
    required this.lat,
    required this.lng,
    required this.itemsText,
    required this.scheduleText,
    required this.source,
    required this.totalEstimation,
    required this.totalPrice,
    required this.isMasked,
  });

  _DeliveryOrder copyWith({
    String? status,
    String? requesterName,
    String? requesterPhone,
    String? address,
    double? lat,
    double? lng,
    bool? isMasked,
  }) {
    return _DeliveryOrder(
      id: id,
      code: code,
      status: status ?? this.status,
      requesterName: requesterName ?? this.requesterName,
      requesterPhone: requesterPhone ?? this.requesterPhone,
      address: address ?? this.address,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      itemsText: itemsText,
      scheduleText: scheduleText,
      source: source,
      totalEstimation: totalEstimation,
      totalPrice: totalPrice,
      isMasked: isMasked ?? this.isMasked,
    );
  }
}

class DeliveryDashboardScreen extends StatefulWidget {
  final VoidCallback? onNavigateLogin;
  final VoidCallback? onUnauthorizedHome;
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onUserDataChanged;

  const DeliveryDashboardScreen({
    super.key,
    this.onNavigateLogin,
    this.onUnauthorizedHome,
    this.onHeaderProfilePressed,
    this.onUserDataChanged,
  });

  @override
  State<DeliveryDashboardScreen> createState() =>
      _DeliveryDashboardScreenState();
}

class _DeliveryDashboardScreenState extends State<DeliveryDashboardScreen> {
  static const int _pointsPerEgp = 10;
  static const int _privacyHideDelaySeconds = 20;
  static const String _apiBase = 'http://localhost:5000/api';

  final MapController _mapController = MapController();

  Map<String, dynamic>? _currentDriver;
  int _driverPoints = 0;
  List<_DeliveryOrder> _orders = [];
  String? _selectedOrderId;
  String _filterStatus = 'All';
  bool _loading = true;
  bool _isAuthorized = false;
  String _mapType = 'street';
  final Map<String, int> _privacyTimers = {};
  Timer? _privacyTicker;

  @override
  void initState() {
    super.initState();
    _initSession();
  }

  @override
  void dispose() {
    _privacyTicker?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  String _formatSchedule(Map<dynamic, dynamic> item) {
    final schedule = item['schedule'];
    if (schedule is String && schedule.trim().isNotEmpty) {
      return schedule.trim();
    }
    if (schedule is Map) {
      final date = (schedule['date'] ?? '').toString().trim();
      final slot = (schedule['time'] ?? schedule['slot'] ?? '')
          .toString()
          .trim();
      final parts = [date, slot].where((p) => p.isNotEmpty).toList();
      if (parts.isNotEmpty) return parts.join(' • ');
    }

    final createdAt = (item['createdAt'] ?? '').toString();
    if (createdAt.isNotEmpty) {
      final dt = DateTime.tryParse(createdAt);
      if (dt != null) {
        final local = dt.toLocal();
        final dd = local.day.toString().padLeft(2, '0');
        final mm = local.month.toString().padLeft(2, '0');
        final hh = local.hour.toString().padLeft(2, '0');
        final min = local.minute.toString().padLeft(2, '0');
        return 'Submitted: $dd/$mm/${local.year} $hh:$min';
      }
    }

    return 'As soon as possible';
  }

  String _formatItemsText(dynamic rawItems) {
    if (rawItems is! Map) return '';
    final parts = <String>[];
    rawItems.forEach((key, val) {
      final numVal = double.tryParse(val.toString()) ?? 0;
      if (numVal > 0) {
        final cleanQty = numVal == numVal.roundToDouble()
            ? numVal.toInt().toString()
            : numVal.toString();
        parts.add('$cleanQty $key');
      }
    });
    return parts.join(', ');
  }

  _DeliveryOrder _maskOrder(_DeliveryOrder order) {
    return order.copyWith(
      isMasked: true,
      requesterName: 'Client Data Protected',
      requesterPhone: null,
      address: 'Address hidden for customer privacy',
      lat: null,
      lng: null,
    );
  }

  int _calculateDriverBonus(_DeliveryOrder order) {
    final basePts = order.totalEstimation > 0
        ? order.totalEstimation
        : (order.totalPrice * _pointsPerEgp).round();
    final tenPercent = (basePts * 0.1).round();
    return max(5 * _pointsPerEgp, tenPercent);
  }

  double _pointsToEgp(int pts) =>
      double.parse((pts / _pointsPerEgp).toStringAsFixed(2));

  Future<void> _initSession() async {
    final prefs = await SharedPreferences.getInstance();
    String token =
        prefs.getString('authToken') ?? prefs.getString('token') ?? '';
    final userStr = prefs.getString('user') ?? '';

    Map<String, dynamic>? parsedUser;
    if (userStr.isNotEmpty) {
      try {
        final decoded = jsonDecode(userStr);
        if (decoded is Map<String, dynamic>) {
          parsedUser = decoded;
          if (token.isEmpty && decoded['token'] != null) {
            token = decoded['token'].toString();
          }
        }
      } catch (_) {}
    }

    if (token.isEmpty || parsedUser == null) {
      if (mounted) {
        setState(() => _loading = false);
        widget.onNavigateLogin?.call();
      }
      return;
    }

    final role = (parsedUser['role'] ?? '').toString().toLowerCase();
    if (role != 'delivery' && role != 'admin') {
      if (mounted) {
        setState(() => _loading = false);
        widget.onUnauthorizedHome?.call();
      }
      return;
    }

    final initPts = int.tryParse((parsedUser['points'] ?? 0).toString()) ?? 0;
    if (mounted) {
      setState(() {
        _isAuthorized = true;
        _currentDriver = parsedUser;
        _driverPoints = initPts;
      });
    }

    try {
      final meRes = await http.get(
        Uri.parse('$_apiBase/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (meRes.statusCode == 200 && mounted) {
        final fresh = jsonDecode(meRes.body);
        if (fresh is Map<String, dynamic>) {
          final freshPts = int.tryParse((fresh['points'] ?? 0).toString()) ?? 0;
          setState(() {
            _currentDriver = fresh;
            _driverPoints = freshPts;
          });
          await prefs.setString('user', jsonEncode(fresh));
          parsedUser = fresh;
        }
      }
    } catch (_) {}

    await _fetchOrders(token, parsedUser!);
  }

  Future<void> _fetchOrders(
    String token,
    Map<String, dynamic> driverObj,
  ) async {
    try {
      final res = await http.get(
        Uri.parse('$_apiBase/pickups'),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res.statusCode == 200 && mounted) {
        final decoded = jsonDecode(res.body);
        if (decoded is List) {
          final driverId = (driverObj['id'] ?? driverObj['_id'] ?? '')
              .toString();
          final isAdmin =
              (driverObj['role'] ?? '').toString().toLowerCase() == 'admin';

          final formatted = <_DeliveryOrder>[];
          for (final raw in decoded) {
            if (raw is! Map) continue;
            final status = (raw['status'] ?? 'Pending').toString();
            final ownerId = (raw['assignedDriver'] ?? '').toString();

            if (!isAdmin && status != 'Pending') {
              if (ownerId.isNotEmpty && ownerId != driverId) continue;
            }

            final lat =
                double.tryParse((raw['latitude'] ?? '').toString()) ?? 30.0444;
            final lng =
                double.tryParse((raw['longitude'] ?? '').toString()) ?? 31.2357;

            final order = _DeliveryOrder(
              id: (raw['id'] ?? raw['_id'] ?? '').toString(),
              code: (raw['code'] ?? 'ORD').toString(),
              status: status,
              requesterName: (raw['requesterName'] ?? 'Customer').toString(),
              requesterPhone: raw['requesterPhone']?.toString(),
              address: (raw['address'] ?? '').toString(),
              lat: lat,
              lng: lng,
              itemsText: _formatItemsText(raw['items']),
              scheduleText: _formatSchedule(raw),
              source: (raw['pickupType'] ?? raw['source'] ?? 'personal')
                  .toString(),
              totalEstimation:
                  int.tryParse((raw['totalEstimation'] ?? 0).toString()) ?? 0,
              totalPrice:
                  double.tryParse((raw['totalPrice'] ?? 0).toString()) ?? 0,
              isMasked: false,
            );

            if (!isAdmin && status == 'Completed') {
              formatted.add(_maskOrder(order));
            } else {
              formatted.add(order);
            }
          }

          setState(() {
            _orders = formatted;
            if (formatted.isNotEmpty && _selectedOrderId == null) {
              _selectedOrderId = formatted.first.id;
            }
          });
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _startPrivacyTimer(String orderId) {
    _privacyTimers[orderId] = _privacyHideDelaySeconds;
    _privacyTicker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final expired = <String>[];
      setState(() {
        final keys = _privacyTimers.keys.toList();
        for (final k in keys) {
          final next = (_privacyTimers[k] ?? 1) - 1;
          if (next <= 0) {
            _privacyTimers.remove(k);
            expired.add(k);
          } else {
            _privacyTimers[k] = next;
          }
        }
        if (expired.isNotEmpty) {
          _orders = _orders
              .map((o) => expired.contains(o.id) ? _maskOrder(o) : o)
              .toList();
        }
      });
      if (_privacyTimers.isEmpty) {
        _privacyTicker?.cancel();
        _privacyTicker = null;
      }
    });
  }

  void _hideOrderImmediately(String orderId) {
    setState(() {
      _privacyTimers.remove(orderId);
      _orders = _orders
          .map((o) => o.id == orderId ? _maskOrder(o) : o)
          .toList();
    });
    if (_privacyTimers.isEmpty) {
      _privacyTicker?.cancel();
      _privacyTicker = null;
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _handleStatusChange(
    _DeliveryOrder target,
    String newStatus,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    String token =
        prefs.getString('authToken') ?? prefs.getString('token') ?? '';
    final userStr = prefs.getString('user') ?? '';

    Map<String, dynamic>? parsedUser;
    if (userStr.isNotEmpty) {
      try {
        final d = jsonDecode(userStr);
        if (d is Map<String, dynamic>) {
          parsedUser = d;
          if (token.isEmpty && d['token'] != null) {
            token = d['token'].toString();
          }
        }
      } catch (_) {}
    }

    final driverId =
        (_currentDriver?['id'] ??
                _currentDriver?['_id'] ??
                parsedUser?['id'] ??
                parsedUser?['_id'] ??
                '')
            .toString();
    final driverName = (_currentDriver?['name'] ?? parsedUser?['name'] ?? '')
        .toString();
    final driverRole = (_currentDriver?['role'] ?? parsedUser?['role'] ?? '')
        .toString()
        .toLowerCase();

    try {
      final res = await http.patch(
        Uri.parse('$_apiBase/pickups/${target.id}/status'),
        headers: {
          'Content-Type': 'application/json',
          if (token.isNotEmpty) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'status': newStatus}),
      );

      if (!mounted) return;

      Map<dynamic, dynamic> updatedJson = const {};
      try {
        final d = jsonDecode(res.body);
        if (d is Map) updatedJson = d;
      } catch (_) {}

      if (res.statusCode < 200 || res.statusCode >= 300) {
        final serverMsg = updatedJson['message']?.toString();
        _showSnack(
          (serverMsg != null && serverMsg.isNotEmpty)
              ? serverMsg
              : 'Failed to update status (${res.statusCode})',
        );
        return;
      }

      setState(() {
        _orders = _orders
            .map((o) => o.id == target.id ? o.copyWith(status: newStatus) : o)
            .toList();
      });

      if (newStatus == 'Completed' &&
          target.status != 'Completed' &&
          driverRole == 'delivery') {
        _startPrivacyTimer(target.id);

        final earnedBonus =
            int.tryParse((updatedJson['driverBonus'] ?? '').toString()) ??
            _calculateDriverBonus(target);
        final newTotal =
            int.tryParse((updatedJson['driverPoints'] ?? '').toString()) ??
            (_driverPoints + earnedBonus);

        setState(() => _driverPoints = newTotal);

        if (updatedJson['driverPoints'] == null && driverId.isNotEmpty) {
          http
              .patch(
                Uri.parse('$_apiBase/users/$driverId/points'),
                headers: {
                  'Content-Type': 'application/json',
                  if (token.isNotEmpty) 'Authorization': 'Bearer $token',
                },
                body: jsonEncode({'amount': earnedBonus}),
              )
              .catchError((_) => http.Response('', 500));
        }

        if (parsedUser != null) {
          parsedUser['points'] = newTotal;
          await prefs.setString('user', jsonEncode(parsedUser));
        }

        widget.onUserDataChanged?.call();
        _showSnack(
          'Great job $driverName! You earned +$earnedBonus Driver EcoPoints (= ${_pointsToEgp(earnedBonus)} EGP). Customer details auto-hide in $_privacyHideDelaySeconds seconds.',
        );
      }
    } catch (_) {
      _showSnack('Server connection error.');
    }
  }

  Future<void> _launchExternal(String rawUrl) async {
    web.window.open(rawUrl, '_blank');
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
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

    final filteredOrders = _filterStatus == 'All'
        ? _orders
        : _orders.where((o) => o.status == _filterStatus).toList();

    final pendingCount = _orders.where((o) => o.status == 'Pending').length;
    final completedCount = _orders.where((o) => o.status == 'Completed').length;

    _DeliveryOrder? selectedOrder;
    for (final o in _orders) {
      if (o.id == _selectedOrderId) {
        selectedOrder = o;
        break;
      }
    }
    selectedOrder ??= filteredOrders.isNotEmpty ? filteredOrders.first : null;

    final driverName = (_currentDriver?['name'] ?? 'EcoCourier').toString();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          CustomHeader(
            showBackground: true,
            onProfilePressed: widget.onHeaderProfilePressed,
            onUserDataChanged: () {
              _initSession();
              widget.onUserDataChanged?.call();
            },
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildBanner(
                        driverName: driverName,
                        pendingCount: pendingCount,
                        completedCount: completedCount,
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isWide = constraints.maxWidth >= 900;
                          if (isWide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: _buildOrdersListCard(filteredOrders),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  flex: 7,
                                  child: _buildOrderDetailsCard(selectedOrder),
                                ),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              _buildOrdersListCard(filteredOrders),
                              const SizedBox(height: 16),
                              _buildOrderDetailsCard(selectedOrder),
                            ],
                          );
                        },
                      ),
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

  Widget _buildBanner({
    required String driverName,
    required int pendingCount,
    required int completedCount,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F172A), Color(0xFF059669)],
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
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'COURIER & LOGISTICS PORTAL',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Welcome, $driverName',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Complete pickups to earn personal Driver EcoPoints (10 Pts = 1 EGP) and climb the courier leaderboard.',
                  style: TextStyle(color: Color(0xFFE2E8F0), fontSize: 13),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _statBox('Available Pickups', '$pendingCount'),
              _statBox('My Completed', '$completedCount'),
              _statBox(
                'My EcoPoints (${_pointsToEgp(_driverPoints)} EGP)',
                '$_driverPoints',
                highlight: true,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statBox(String title, String value, {bool highlight = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: highlight ? Colors.white : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: highlight ? AppColors.textMuted : const Color(0xFFCBD5E1),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: highlight ? AppColors.primary : Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersListCard(List<_DeliveryOrder> filteredOrders) {
    const statuses = ['All', 'Pending', 'In Progress', 'Completed'];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Assigned Pickups (${filteredOrders.length})',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: statuses.map((st) {
                final active = _filterStatus == st;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(st, style: const TextStyle(fontSize: 11.5)),
                    selected: active,
                    selectedColor: AppColors.primary,
                    labelStyle: TextStyle(
                      color: active ? Colors.white : AppColors.textDark,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => setState(() => _filterStatus = st),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 12),
          if (filteredOrders.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Text(
                'No orders found for this status.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textMuted),
              ),
            )
          else
            for (final order in filteredOrders) _buildOrderTile(order),
        ],
      ),
    );
  }

  Widget _buildOrderTile(_DeliveryOrder order) {
    final isSelected = order.id == _selectedOrderId;
    final bonus = _calculateDriverBonus(order);
    final timerSec = _privacyTimers[order.id];

    return GestureDetector(
      onTap: () {
        setState(() => _selectedOrderId = order.id);
        if (!order.isMasked && order.lat != null && order.lng != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            try {
              _mapController.move(LatLng(order.lat!, order.lng!), 15);
            } catch (_) {}
          });
        }
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFF0FDF4) : AppColors.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isSelected ? AppColors.primary : AppColors.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  order.code,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                    color: AppColors.primaryDark,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.badgeGreen,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    order.status,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              order.requesterName,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
                color: AppColors.textDark,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              order.address,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (!order.isMasked) ...[
              const SizedBox(height: 3),
              Text(
                order.scheduleText,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.textMuted,
                ),
              ),
            ],
            if (timerSec != null && timerSec > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Hiding customer details in ${timerSec}s...',
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.error,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    order.isMasked
                        ? 'Completed Pickup'
                        : (order.itemsText.isEmpty
                              ? 'Recyclables'
                              : order.itemsText),
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  '+$bonus Pts (${_pointsToEgp(bonus)} EGP)',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderDetailsCard(_DeliveryOrder? order) {
    if (order == null) {
      return Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: const Center(
          child: Text(
            'Select a pickup order to view map and customer details',
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
      );
    }

    if (order.isMasked) {
      final bonus = _calculateDriverBonus(order);
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            const Icon(
              Icons.shield_rounded,
              size: 46,
              color: AppColors.primary,
            ),
            const SizedBox(height: 10),
            Text(
              '${order.code} • COMPLETED',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Customer Details Hidden for Data Privacy',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: AppColors.textDark,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Customer name, phone number, address, and map location are hidden once an order is confirmed collected.',
              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.badgeGreen,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'Your Reward Credited: +$bonus Driver Pts (${_pointsToEgp(bonus)} EGP)',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.primaryDark,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final bonus = _calculateDriverBonus(order);
    final timerSec = _privacyTimers[order.id];
    final centerPt = LatLng(order.lat ?? 30.0444, order.lng ?? 31.2357);
    final tileUrl = _mapType == 'satellite'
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
          if (timerSec != null && timerSec > 0) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Privacy Protection: Auto-hiding in ${timerSec}s',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _hideOrderImmediately(order.id),
                    child: const Text('Hide Now'),
                  ),
                ],
              ),
            ),
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    order.requesterName,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textDark,
                    ),
                  ),
                  Text(
                    '${order.code} • ${order.source == 'company' ? 'Corporate Bulk' : 'Personal Pickup'} • Reward: +$bonus Pts (${_pointsToEgp(bonus)} EGP)',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (order.requesterPhone != null &&
                      order.requesterPhone!.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () =>
                          _launchExternal('tel:${order.requesterPhone}'),
                      icon: const Icon(Icons.phone, size: 16),
                      label: const Text('Call'),
                    ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => _launchExternal(
                      'https://www.google.com/maps/dir/?api=1&destination=${centerPt.latitude},${centerPt.longitude}',
                    ),
                    icon: const Icon(Icons.directions, size: 16),
                    label: const Text('Google Maps'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Pickup Address: ${order.address}',
            style: const TextStyle(fontSize: 13, color: AppColors.textDark),
          ),
          const SizedBox(height: 4),
          Text(
            'Materials to Collect: ${order.itemsText}',
            style: const TextStyle(fontSize: 13, color: AppColors.textDark),
          ),
          const SizedBox(height: 4),
          Text(
            'Preferred Date & Time: ${order.scheduleText}',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(height: 14),
          if (order.status == 'Pending')
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _handleStatusChange(order, 'In Progress'),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Start Pickup Trip'),
            ),
          if (order.status == 'In Progress')
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryDark,
                foregroundColor: Colors.white,
              ),
              onPressed: () => _handleStatusChange(order, 'Completed'),
              icon: const Icon(Icons.check_circle_rounded),
              label: Text('Confirm Collected (+$bonus Pts)'),
            ),
          if (order.status == 'Completed')
            const Text(
              '✓ Order Completed',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              ChoiceChip(
                label: const Text('Map'),
                selected: _mapType == 'street',
                onSelected: (_) => setState(() => _mapType = 'street'),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Satellite'),
                selected: _mapType == 'satellite',
                onSelected: (_) => setState(() => _mapType = 'satellite'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            height: 240,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            clipBehavior: Clip.antiAlias,
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(initialCenter: centerPt, initialZoom: 14),
              children: [
                TileLayer(
                  urlTemplate: tileUrl,
                  userAgentPackageName: 'com.ecocycle.app',
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: centerPt,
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
}
