import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_colors.dart';
import '../widgets/custom_header.dart';

class _WalletOrder {
  final String id;
  final String code;
  final String itemsText;
  final String address;
  final String status;
  final int totalEstimation;

  const _WalletOrder({
    required this.id,
    required this.code,
    required this.itemsText,
    required this.address,
    required this.status,
    required this.totalEstimation,
  });
}

class MyWalletScreen extends StatefulWidget {
  final VoidCallback? onNavigateLogin;
  final VoidCallback? onNavigateScan;
  final VoidCallback? onNavigateRewards;
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onUserDataChanged;

  const MyWalletScreen({
    super.key,
    this.onNavigateLogin,
    this.onNavigateScan,
    this.onNavigateRewards,
    this.onHeaderProfilePressed,
    this.onUserDataChanged,
  });

  @override
  State<MyWalletScreen> createState() => _MyWalletScreenState();
}

class _MyWalletScreenState extends State<MyWalletScreen> {
  static const String _apiBase = 'http://localhost:5000/api';

  Map<String, dynamic>? _user;
  List<_WalletOrder> _myOrders = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadCachedThenFetch();
  }

  String _formatItems(dynamic rawItems) {
    if (rawItems is! Map) return '-';
    final parts = <String>[];
    rawItems.forEach((key, val) {
      final qty = double.tryParse(val.toString()) ?? 0;
      if (qty > 0) {
        final cleanQty = qty == qty.roundToDouble()
            ? qty.toInt().toString()
            : qty.toString();
        parts.add('$cleanQty $key');
      }
    });
    return parts.isEmpty ? '-' : parts.join(', ');
  }

  Future<void> _loadCachedThenFetch() async {
    final prefs = await SharedPreferences.getInstance();
    String token =
        prefs.getString('authToken') ?? prefs.getString('token') ?? '';
    final userStr = prefs.getString('user') ?? '';

    Map<String, dynamic>? cachedUser;
    if (userStr.isNotEmpty) {
      try {
        final decoded = jsonDecode(userStr);
        if (decoded is Map<String, dynamic>) {
          cachedUser = decoded;
          if (token.isEmpty && decoded['token'] != null) {
            token = decoded['token'].toString();
          }
        }
      } catch (_) {}
    }

    if (cachedUser != null && mounted) {
      setState(() => _user = cachedUser);
    }

    if (token.isEmpty) {
      if (mounted) {
        setState(() => _loading = false);
        widget.onNavigateLogin?.call();
      }
      return;
    }

    await _loadWalletData(token, prefs);
  }

  Future<void> _loadWalletData(String token, SharedPreferences prefs) async {
    try {
      final responses = await Future.wait([
        http.get(
          Uri.parse('$_apiBase/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        ),
        http.get(
          Uri.parse('$_apiBase/pickups'),
          headers: {'Authorization': 'Bearer $token'},
        ),
      ]);

      if (!mounted) return;

      final profileRes = responses[0];
      final pickupsRes = responses[1];

      if (profileRes.statusCode == 200) {
        try {
          final profileData = jsonDecode(profileRes.body);
          if (profileData is Map<String, dynamic>) {
            setState(() => _user = profileData);
            await prefs.setString('user', jsonEncode(profileData));
            widget.onUserDataChanged?.call();
          }
        } catch (_) {}
      }

      if (pickupsRes.statusCode == 200) {
        try {
          final pickupsData = jsonDecode(pickupsRes.body);
          if (pickupsData is List) {
            final parsedOrders = <_WalletOrder>[];
            for (final raw in pickupsData) {
              if (raw is! Map) continue;
              parsedOrders.add(
                _WalletOrder(
                  id: (raw['id'] ?? raw['_id'] ?? '').toString(),
                  code: (raw['code'] ?? 'ORD').toString(),
                  itemsText: _formatItems(raw['items']),
                  address: (raw['address'] ?? '').toString(),
                  status: (raw['status'] ?? 'Pending').toString(),
                  totalEstimation:
                      int.tryParse((raw['totalEstimation'] ?? 0).toString()) ??
                      0,
                ),
              );
            }
            setState(() => _myOrders = parsedOrders);
          }
        } catch (_) {}
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _user == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            CustomHeader(
              showBackground: true,
              onProfilePressed: widget.onHeaderProfilePressed,
              onUserDataChanged: () {
                _loadCachedThenFetch();
                widget.onUserDataChanged?.call();
              },
            ),
            const Expanded(
              child: Center(
                child: Text(
                  'Loading your EcoPoints wallet...',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 14),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final int availablePoints =
        int.tryParse((_user?['points'] ?? 0).toString()) ?? 0;

    final int pendingPoints = _myOrders
        .where((o) => o.status != 'Completed' && o.status != 'Cancelled')
        .fold<int>(0, (sum, o) => sum + o.totalEstimation);

    final int completedCount = _myOrders
        .where((o) => o.status == 'Completed')
        .length;

    final String userName = (_user?['name'] ?? '').toString();

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          CustomHeader(
            showBackground: true,
            onProfilePressed: widget.onHeaderProfilePressed,
            onUserDataChanged: () {
              _loadCachedThenFetch();
              widget.onUserDataChanged?.call();
            },
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildBanner(userName),
                      const SizedBox(height: 16),
                      _buildStatsGrid(
                        availablePoints: availablePoints,
                        pendingPoints: pendingPoints,
                        completedCount: completedCount,
                      ),
                      const SizedBox(height: 18),
                      _buildOrdersHistoryCard(),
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

  Widget _buildBanner(String userName) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runSpacing: 14,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RichText(
                  text: TextSpan(
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textDark,
                    ),
                    children: [
                      const TextSpan(text: 'My EcoPoints Wallet: '),
                      TextSpan(
                        text: userName,
                        style: const TextStyle(color: AppColors.primary),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Track your earned recycling points, pending pickup rewards, and order history.',
                  style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: widget.onNavigateScan,
                child: const Text(
                  '+ New Pickup',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0F172A),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: widget.onNavigateRewards,
                child: const Text(
                  'Redeem Rewards',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatsGrid({
    required int availablePoints,
    required int pendingPoints,
    required int completedCount,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 760;
        final cards = [
          _statCard(
            icon: Icons.monetization_on_outlined,
            iconBg: AppColors.badgeGreen,
            iconColor: AppColors.primary,
            title: 'Available EcoPoints',
            value: '$availablePoints Pts',
            valueColor: AppColors.primary,
          ),
          _statCard(
            icon: Icons.hourglass_bottom_rounded,
            iconBg: const Color(0xFFFEF3C7),
            iconColor: const Color(0xFFD97706),
            title: 'Pending Pickup Points',
            value: '+$pendingPoints Pts',
            valueColor: AppColors.textDark,
          ),
          _statCard(
            icon: Icons.recycling_rounded,
            iconBg: const Color(0xFFE0F2FE),
            iconColor: const Color(0xFF0284C7),
            title: 'Completed Pickups',
            value: '$completedCount Orders',
            valueColor: AppColors.textDark,
          ),
        ];

        if (isWide) {
          return Row(
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 14),
              Expanded(child: cards[1]),
              const SizedBox(width: 14),
              Expanded(child: cards[2]),
            ],
          );
        }

        return Column(
          children: [
            cards[0],
            const SizedBox(height: 12),
            cards[1],
            const SizedBox(height: 12),
            cards[2],
          ],
        );
      },
    );
  }

  Widget _statCard({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String value,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: valueColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersHistoryCard() {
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
            'My Recycling Orders & Points History',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 14),
          if (_myOrders.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Text(
                "You haven't submitted any pickup requests yet. Start recycling to earn EcoPoints!",
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(AppColors.background),
                columns: const [
                  DataColumn(label: Text('Order Code')),
                  DataColumn(label: Text('Recycled Materials')),
                  DataColumn(label: Text('Address')),
                  DataColumn(label: Text('Status')),
                  DataColumn(label: Text('Points')),
                ],
                rows: _myOrders.map((order) {
                  final bool isCompleted = order.status == 'Completed';
                  return DataRow(
                    cells: [
                      DataCell(
                        Text(
                          order.code,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      DataCell(Text(order.itemsText)),
                      DataCell(
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 260),
                          child: Text(
                            order.address,
                            style: const TextStyle(color: AppColors.textMuted),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      DataCell(
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: isCompleted
                                ? AppColors.badgeGreen
                                : AppColors.background,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            order.status,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isCompleted
                                  ? AppColors.primary
                                  : AppColors.textDark,
                            ),
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          isCompleted
                              ? '+${order.totalEstimation} Pts (Credited)'
                              : '+${order.totalEstimation} Pts (Pending)',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: isCompleted
                                ? AppColors.primary
                                : AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
        ],
      ),
    );
  }
}
