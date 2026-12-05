import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../core/app_colors.dart';
import '../widgets/custom_header.dart';

typedef RewardItem = Map<String, dynamic>;

class RewardsScreen extends StatefulWidget {
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onUserDataChanged;
  final VoidCallback? onNavigateToLogin;
  final VoidCallback? onNavigateToPickup;

  const RewardsScreen({
    super.key,
    this.onHeaderProfilePressed,
    this.onUserDataChanged,
    this.onNavigateToLogin,
    this.onNavigateToPickup,
  });

  @override
  State<RewardsScreen> createState() => _RewardsScreenState();
}

class _RewardsScreenState extends State<RewardsScreen> {
  static const double _pointsPerEgp = 10.0;
  static const String _apiBase = 'http://localhost:5000/api';

  final TextEditingController _searchCtrl = TextEditingController();

  List<RewardItem> _rewards = [];
  bool _loading = true;
  String _selectedCategory = 'All';
  String _sortBy = 'default';
  String _searchQuery = '';
  RewardItem? _user;

  RewardItem? _confirmModalReward;
  bool _isRedeeming = false;
  RewardItem? _voucherModalData;
  bool _copiedCode = false;
  RewardItem? _statusNotice;

  @override
  void initState() {
    super.initState();
    _initData();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initData() async {
    final prefs = await SharedPreferences.getInstance();
    final storedUser = prefs.getString('user');
    final token = prefs.getString('authToken') ?? prefs.getString('token');

    if (storedUser != null && storedUser.isNotEmpty) {
      try {
        final decoded = jsonDecode(storedUser);
        if (decoded is Map && mounted) {
          setState(() => _user = Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }

    if (token != null && token.isNotEmpty) {
      _refreshFreshUser(token);
    }

    await _fetchRewards();
  }

  Future<void> _refreshFreshUser(String token) async {
    try {
      final res = await _xhrRequest(
        'GET',
        '$_apiBase/auth/me',
        headers: {'Authorization': 'Bearer $token'},
      );
      if (res != null && res.$1 >= 200 && res.$1 < 300) {
        final fresh = jsonDecode(res.$2);
        if (fresh is Map && mounted) {
          final freshMap = Map<String, dynamic>.from(fresh);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('user', jsonEncode(freshMap));
          setState(() => _user = freshMap);
          widget.onUserDataChanged?.call();
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchRewards() async {
    if (!mounted) return;
    setState(() => _loading = true);

    try {
      final res = await _xhrRequest('GET', '$_apiBase/rewards');
      if (!mounted) return;
      if (res != null && res.$1 >= 200 && res.$1 < 300) {
        final decoded = jsonDecode(res.$2);
        if (decoded is List) {
          setState(() {
            _rewards = decoded
                .whereType()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          });
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double get _userBalance {
    final raw = _user?['points'];
    if (raw == null) return 0.0;
    return double.tryParse(raw.toString()) ?? 0.0;
  }

  String _formatPts(num value) {
    final d = value.toDouble();
    if (d == d.roundToDouble()) {
      return d.toInt().toString();
    }
    return d.toString();
  }

  Future<void> _openRedeemConfirmation(RewardItem reward) async {
    setState(() => _statusNotice = null);

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('authToken') ?? prefs.getString('token');

    if (token == null || token.isEmpty || _user == null) {
      setState(() {
        _statusNotice = {
          'type': 'warning',
          'title': 'Login Required',
          'text': 'Please log in first to redeem your EcoPoints!',
          'actionType': 'login',
          'actionLabel': 'Go to Login',
        };
      });
      return;
    }

    final reqPoints = double.tryParse(reward['points']?.toString() ?? '0') ?? 0;
    if (_userBalance < reqPoints) {
      final needed = reqPoints - _userBalance;
      setState(() {
        _statusNotice = {
          'type': 'error',
          'title': 'Insufficient EcoPoints',
          'text':
              'You need ${_formatPts(needed)} more Pts to redeem ${reward['alt'] ?? 'this reward'}. Schedule a pickup to earn more points!',
          'actionType': 'pickup',
          'actionLabel': 'Earn More Points',
        };
      });
      return;
    }

    setState(() => _confirmModalReward = reward);
  }

  Future<void> _executeRedeem() async {
    if (_confirmModalReward == null) return;

    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString('authToken') ?? prefs.getString('token');
    if (token == null || token.isEmpty) {
      setState(() => _confirmModalReward = null);
      widget.onNavigateToLogin?.call();
      return;
    }

    final reward = _confirmModalReward!;
    final rewardId = reward['id']?.toString() ?? '';

    setState(() => _isRedeeming = true);

    try {
      final res = await _xhrRequest(
        'POST',
        '$_apiBase/rewards/$rewardId/redeem',
        headers: {'Authorization': 'Bearer $token'},
      );

      if (!mounted) return;

      if (res == null) {
        setState(() {
          _isRedeeming = false;
          _confirmModalReward = null;
          _statusNotice = {
            'type': 'error',
            'title': 'Connection Error',
            'text': 'Cannot connect to server. Please make sure the backend is running.',
          };
        });
        return;
      }

      dynamic data;
      try {
        data = jsonDecode(res.$2);
      } catch (_) {
        data = null;
      }

      if (res.$1 < 200 || res.$1 >= 300 || data is! Map) {
        final msg = data is Map ? data['message'] : null;
        final formatted = msg is List
            ? msg.join(', ')
            : (msg?.toString() ?? 'Failed to redeem reward.');
        setState(() {
          _isRedeeming = false;
          _confirmModalReward = null;
          _statusNotice = {
            'type': 'error',
            'title': 'Redemption Failed',
            'text': formatted,
          };
        });
        return;
      }

      final dataMap = Map<String, dynamic>.from(data);
      final remainingPoints = dataMap['remainingPoints'] ?? _userBalance;
      final updatedUser = <String, dynamic>{
        ...?_user,
        'points': remainingPoints,
      };
      await prefs.setString('user', jsonEncode(updatedUser));
      widget.onUserDataChanged?.call();

      if (!mounted) return;
      setState(() {
        _user = updatedUser;
        _isRedeeming = false;
        _confirmModalReward = null;
        _copiedCode = false;
        _voucherModalData = {
          'brandName': reward['alt']?.toString() ?? '',
          'brandLogo': reward['logo']?.toString() ?? '',
          'category': reward['category']?.toString() ?? '',
          'pointsSpent': reward['points'] ?? 0,
          'voucherCode': dataMap['voucherCode']?.toString() ?? '',
          'remainingPoints': remainingPoints,
          'message':
              dataMap['message']?.toString() ??
              'Your discount voucher is ready to use!',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isRedeeming = false;
        _confirmModalReward = null;
        _statusNotice = {
          'type': 'error',
          'title': 'Connection Error',
          'text': 'Cannot connect to server. Please make sure the backend is running.',
        };
      });
    }
  }

  Future<void> _copyVoucherCode(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (!mounted) return;
      setState(() => _copiedCode = true);
      Future.delayed(const Duration(milliseconds: 2500), () {
        if (mounted) setState(() => _copiedCode = false);
      });
    } catch (_) {}
  }

  List<RewardItem> get _filteredRewards {
    final list = _rewards.where((item) {
      final cat = item['category']?.toString() ?? '';
      final alt = item['alt']?.toString().toLowerCase() ?? '';
      final matchesCat = _selectedCategory == 'All' || cat == _selectedCategory;
      final matchesSearch = alt.contains(_searchQuery.trim().toLowerCase());
      return matchesCat && matchesSearch;
    }).toList();

    if (_sortBy == 'low') {
      list.sort((a, b) {
        final pa = double.tryParse(a['points']?.toString() ?? '0') ?? 0;
        final pb = double.tryParse(b['points']?.toString() ?? '0') ?? 0;
        return pa.compareTo(pb);
      });
    } else if (_sortBy == 'high') {
      list.sort((a, b) {
        final pa = double.tryParse(a['points']?.toString() ?? '0') ?? 0;
        final pb = double.tryParse(b['points']?.toString() ?? '0') ?? 0;
        return pb.compareTo(pa);
      });
    }

    return list;
  }

  Future<(int, String)?> _xhrRequest(
    String method,
    String url, {
    Map<String, String>? headers,
    RewardItem? body,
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

  @override
  Widget build(BuildContext context) {
    final double screenWidth = MediaQuery.of(context).size.width;
    final bool isSmallScreen = screenWidth < 360;
    final int crossAxisCount = screenWidth >= 900
        ? 4
        : (screenWidth >= 560 ? 3 : 2);

    final balanceInEgp = double.parse(
      (_userBalance / _pointsPerEgp).toStringAsFixed(2),
    );
    final items = _filteredRewards;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          CustomHeader(
            showBackground: true,
            onProfilePressed: widget.onHeaderProfilePressed,
            onUserDataChanged: widget.onUserDataChanged,
          ),
          Expanded(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1120),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isSmallScreen ? 12 : 20,
                      vertical: 18,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        RichText(
                          textAlign: TextAlign.center,
                          text: TextSpan(
                            style: TextStyle(
                              fontSize: isSmallScreen ? 19 : 24,
                              fontWeight: FontWeight.w900,
                              color: AppColors.textDark,
                            ),
                            children: const [
                              TextSpan(
                                text: 'ECOCYCLE ',
                                style: TextStyle(color: Color(0xFF006847)),
                              ),
                              TextSpan(text: 'REWARDS PORTAL'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (_user != null) _buildBalanceBanner(balanceInEgp),
                        if (_statusNotice != null) _buildStatusNotice(),
                        _buildHeroGrid(screenWidth),
                        const SizedBox(height: 18),
                        _buildFilterBar(isSmallScreen),
                        const SizedBox(height: 18),
                        if (_loading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 32),
                            child: Center(
                              child: Text(
                                'Loading available rewards...',
                                style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          )
                        else if (items.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 32),
                            child: Center(
                              child: Text(
                                'No rewards found matching your criteria.',
                                style: TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          )
                        else
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: items.length,
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: crossAxisCount,
                                  crossAxisSpacing: 14,
                                  mainAxisSpacing: 14,
                                  childAspectRatio: isSmallScreen ? 0.78 : 0.85,
                                ),
                            itemBuilder: (context, index) =>
                                _buildRewardCard(items[index]),
                          ),
                        if (_confirmModalReward != null)
                          _buildConfirmCard(_confirmModalReward!),
                        if (_voucherModalData != null)
                          _buildVoucherCard(_voucherModalData!),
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

  Widget _buildBalanceBanner(double balanceInEgp) {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.badgeGreen,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: const Color(0xFF006847).withValues(alpha: 0.25),
          ),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            const Icon(
              Icons.account_balance_wallet_outlined,
              size: 18,
              color: Color(0xFF006847),
            ),
            Text(
              'Your Current Balance: ${_formatPts(_userBalance)} EcoPoints (= $balanceInEgp EGP)',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF006847),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusNotice() {
    final notice = _statusNotice!;
    final isError = notice['type'] == 'error';
    final bgColor = isError ? const Color(0xFFFFE4E6) : const Color(0xFFFEF3C7);
    final fgColor = isError ? const Color(0xFFE11D48) : const Color(0xFF92400E);
    final actionType = notice['actionType']?.toString();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isError ? Icons.error_outline : Icons.info_outline,
                color: fgColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      notice['title']?.toString() ?? '',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: fgColor,
                      ),
                    ),
                    Text(
                      notice['text']?.toString() ?? '',
                      style: TextStyle(fontSize: 12, color: fgColor),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (notice['actionLabel'] != null)
                ElevatedButton(
                  onPressed: () {
                    setState(() => _statusNotice = null);
                    if (actionType == 'login') {
                      widget.onNavigateToLogin?.call();
                    } else if (actionType == 'pickup') {
                      widget.onNavigateToPickup?.call();
                    }
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF006847),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  child: Text(notice['actionLabel'].toString()),
                ),
              IconButton(
                icon: Icon(Icons.close, size: 18, color: fgColor),
                onPressed: () => setState(() => _statusNotice = null),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeroGrid(double screenWidth) {
    final cards = [
      (
        'EXCLUSIVE DISCOUNTS',
        'Convert your earned EcoPoints into instant discount vouchers at leading cafes and restaurants.',
        Icons.local_offer_outlined,
      ),
      (
        'RECYCLE & EARN',
        'Every bottle, can, and cardboard box you recycle adds real points directly to your wallet.',
        Icons.recycling,
      ),
      (
        'SUSTAINABLE PARTNERS',
        'Shop from eco-conscious brands supporting a cleaner environment across Egypt.',
        Icons.eco_outlined,
      ),
    ];

    if (screenWidth >= 760) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: cards
            .map(
              (c) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: _heroCardBox(c.$1, c.$2, c.$3),
                ),
              ),
            )
            .toList(),
      );
    }

    return Column(
      children: cards
          .map(
            (c) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _heroCardBox(c.$1, c.$2, c.$3),
            ),
          )
          .toList(),
    );
  }

  Widget _heroCardBox(String title, String desc, IconData icon) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.badgeGreen,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFF006847), size: 24),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            desc,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar(bool isSmallScreen) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              const Text(
                'FILTER BY:',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                ),
              ),
              DropdownButton<String>(
                value: _selectedCategory,
                isDense: true,
                items: const [
                  DropdownMenuItem(value: 'All', child: Text('All Categories')),
                  DropdownMenuItem(value: 'Cafe', child: Text('Cafe')),
                  DropdownMenuItem(
                    value: 'Restaurant',
                    child: Text('Restaurant'),
                  ),
                  DropdownMenuItem(value: 'Sports', child: Text('Sports')),
                  DropdownMenuItem(
                    value: 'Electronics',
                    child: Text('Electronics'),
                  ),
                  DropdownMenuItem(
                    value: 'Supermarket',
                    child: Text('Supermarket'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCategory = val);
                },
              ),
              DropdownButton<String>(
                value: _sortBy,
                isDense: true,
                items: const [
                  DropdownMenuItem(
                    value: 'default',
                    child: Text('Sort by Points'),
                  ),
                  DropdownMenuItem(
                    value: 'low',
                    child: Text('Lowest Points First'),
                  ),
                  DropdownMenuItem(
                    value: 'high',
                    child: Text('Highest Points First'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setState(() => _sortBy = val);
                },
              ),
            ],
          ),
          SizedBox(
            width: isSmallScreen ? double.infinity : 220,
            child: TextField(
              controller: _searchCtrl,
              style: const TextStyle(fontSize: 12.5),
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: 'Search partner brand...',
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 18),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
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

  Widget _buildRewardCard(RewardItem item) {
    final title = item['alt']?.toString() ?? 'Reward';
    final logo = item['logo']?.toString() ?? '';
    final points = double.tryParse(item['points']?.toString() ?? '0') ?? 0;
    final canAfford = _user == null || _userBalance >= points;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            height: 64,
            width: double.infinity,
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.badgeGreen,
              borderRadius: BorderRadius.circular(10),
            ),
            child: logo.isNotEmpty
                ? Image.network(
                    logo,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.card_giftcard,
                      color: Color(0xFF006847),
                      size: 30,
                    ),
                  )
                : const Icon(
                    Icons.card_giftcard,
                    color: Color(0xFF006847),
                    size: 30,
                  ),
          ),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              color: AppColors.textDark,
            ),
          ),
          Text(
            '${_formatPts(points)} PTS',
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              color: Color(0xFF006847),
              fontSize: 13,
            ),
          ),
          SizedBox(
            width: double.infinity,
            height: 34,
            child: ElevatedButton(
              onPressed: () => _openRedeemConfirmation(item),
              style: ElevatedButton.styleFrom(
                backgroundColor: canAfford
                    ? const Color(0xFF006847)
                    : Colors.grey.shade500,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: EdgeInsets.zero,
              ),
              child: Text(
                canAfford ? 'REDEEM' : 'NEED MORE PTS',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmCard(RewardItem reward) {
    final reqPts = double.tryParse(reward['points']?.toString() ?? '0') ?? 0;
    final afterPts = (_userBalance - reqPts).clamp(0, double.infinity);

    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF006847), width: 1.5),
      ),
      child: Column(
        children: [
          const Text(
            'CONFIRM REWARD REDEMPTION',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Color(0xFF006847),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            reward['alt']?.toString() ?? '',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Text(
            'Redeem ${_formatPts(reqPts)} EcoPoints to generate an instant discount voucher code?',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Text(
                  'Current: ${_formatPts(_userBalance)} Pts',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                Text(
                  'After: ${_formatPts(afterPts)} Pts',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    color: Color(0xFF006847),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _isRedeeming
                      ? null
                      : () => setState(() => _confirmModalReward = null),
                  child: const Text('Cancel'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton(
                  onPressed: _isRedeeming ? null : _executeRedeem,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF006847),
                    foregroundColor: Colors.white,
                  ),
                  child: Text(
                    _isRedeeming ? 'Generating Code...' : 'Confirm & Get Code',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVoucherCard(RewardItem data) {
    final code = data['voucherCode']?.toString() ?? '';
    final spent = double.tryParse(data['pointsSpent']?.toString() ?? '0') ?? 0;
    final remaining =
        double.tryParse(data['remainingPoints']?.toString() ?? '0') ?? 0;

    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF006847), width: 1.5),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.confirmation_number_outlined,
            color: Color(0xFF006847),
            size: 36,
          ),
          const SizedBox(height: 6),
          const Text(
            'ECOCYCLE OFFICIAL REWARD VOUCHER',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF006847),
            ),
          ),
          Text(
            data['brandName']?.toString() ?? '',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            data['message']?.toString() ?? '',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: SelectableText(
                    code,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _copyVoucherCode(code),
                  icon: Icon(_copiedCode ? Icons.check : Icons.copy, size: 16),
                  label: Text(
                    _copiedCode ? 'Copied!' : 'Copy Code',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              Text(
                'Redeemed: -${_formatPts(spent)} Pts',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFE11D48),
                ),
              ),
              Text(
                'Remaining: ${_formatPts(remaining)} Pts',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF006847),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () => setState(() => _voucherModalData = null),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF006847),
                foregroundColor: Colors.white,
              ),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
    );
  }
}
