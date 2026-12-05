import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web/web.dart' as web;

import '../core/app_colors.dart';
import '../widgets/custom_header.dart';

class DashboardScreen extends StatefulWidget {
  final VoidCallback? onScanWaste;
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onUserDataChanged;

  const DashboardScreen({
    super.key,
    this.onScanWaste,
    this.onHeaderProfilePressed,
    this.onUserDataChanged,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const String _apiBase = 'http://localhost:5000/api';

  Map<String, dynamic>? _adminUser;
  String? _authToken;
  String _activeTab = 'pickups';

  bool _loadingPickups = false;
  bool _loadingUsers = false;
  bool _loadingRewards = false;
  bool _isSavingReward = false;

  List _pickupRequests = [];
  List _usersList = [];
  List _rewardsList = [];
  Map<String, dynamic>? _selectedPickupDetails;

  String _pickupSearchQuery = '';
  String _pickupStatusFilter = 'All';
  String _pickupTypeFilter = 'All';

  String _userSearchQuery = '';
  String _userRoleFilter = 'All';

  final TextEditingController _rewardBrandCtrl = TextEditingController();
  final TextEditingController _rewardPointsCtrl = TextEditingController();
  String _rewardCategory = 'Cafe';
  String? _rewardLogoBase64;
  Uint8List? _rewardPreviewBytes;

  @override
  void initState() {
    super.initState();
    _loadAdminAndData();
  }

  @override
  void dispose() {
    _rewardBrandCtrl.dispose();
    _rewardPointsCtrl.dispose();
    super.dispose();
  }

  bool get _isAdmin =>
      (_adminUser?['role']?.toString().toLowerCase() ?? '') == 'admin';

  Future<void> _loadAdminAndData() async {
    final prefs = await SharedPreferences.getInstance();
    final userStr = prefs.getString('user');
    final token = prefs.getString('authToken') ?? prefs.getString('token');

    Map<String, dynamic>? parsedUser;
    if (userStr != null && userStr.isNotEmpty) {
      try {
        final decoded = jsonDecode(userStr);
        if (decoded is Map<String, dynamic>) {
          parsedUser = decoded;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _adminUser = parsedUser;
      _authToken = token;
    });

    if ((parsedUser?['role']?.toString().toLowerCase() ?? '') == 'admin') {
      await _refreshAllAdminData(tokenOverride: token);
    }
  }

  Future<void> _refreshAllAdminData({String? tokenOverride}) async {
    await Future.wait([
      _fetchAllPickups(tokenOverride: tokenOverride),
      _fetchAllUsers(tokenOverride: tokenOverride),
      _fetchAllRewards(),
    ]);
  }

  Map<String, String> _authHeaders({
    String? tokenOverride,
    bool jsonBody = false,
  }) {
    final token = tokenOverride ?? _authToken;
    return {
      if (jsonBody) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  String _entityId(Map item) {
    return (item['id'] ?? item['_id'] ?? '').toString();
  }

  String get _adminFullName {
    if (_adminUser == null) return 'Admin';
    if (_adminUser!['firstName'] != null && _adminUser!['lastName'] != null) {
      return '${_adminUser!['firstName'].toString().trim()} ${_adminUser!['lastName'].toString().trim()}';
    }
    return _adminUser!['name']?.toString() ?? 'Admin';
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError
            ? const Color(0xFFE11D48)
            : const Color(0xFF006847),
      ),
    );
  }

  Future<void> _fetchAllPickups({String? tokenOverride}) async {
    if (!mounted) return;
    setState(() => _loadingPickups = true);
    try {
      final response = await _apiGet(
        '$_apiBase/pickups',
        headers: _authHeaders(tokenOverride: tokenOverride),
      );
      if (response is List) {
        if (!mounted) return;
        setState(() {
          _pickupRequests = response;
        });
      }
    } catch (e) {
      debugPrint('Failed to load pickups: $e');
    } finally {
      if (mounted) setState(() => _loadingPickups = false);
    }
  }

  Future<void> _fetchAllUsers({String? tokenOverride}) async {
    if (!mounted) return;
    setState(() => _loadingUsers = true);
    try {
      final response = await _apiGet(
        '$_apiBase/users',
        headers: _authHeaders(tokenOverride: tokenOverride),
      );
      if (response is List) {
        if (!mounted) return;
        setState(() {
          _usersList = response;
        });
      }
    } catch (e) {
      debugPrint('Failed to load users: $e');
    } finally {
      if (mounted) setState(() => _loadingUsers = false);
    }
  }

  Future<void> _fetchAllRewards() async {
    if (!mounted) return;
    setState(() => _loadingRewards = true);
    try {
      final response = await _apiGet('$_apiBase/rewards');
      if (response is List) {
        if (!mounted) return;
        setState(() {
          _rewardsList = response;
        });
      }
    } catch (e) {
      debugPrint('Failed to load rewards: $e');
    } finally {
      if (mounted) setState(() => _loadingRewards = false);
    }
  }

  Future<void> _handleConfirmPickup(Map req) async {
    final id = _entityId(req);
    try {
      final updated = await _apiPatch(
        '$_apiBase/pickups/$id/confirm',
        headers: _authHeaders(),
      );
      if (updated is Map && updated['message'] == null) {
        setState(() {
          _pickupRequests = _pickupRequests
              .map((item) => _entityId(item) == id ? updated : item)
              .toList();
          if (_selectedPickupDetails != null &&
              _entityId(_selectedPickupDetails!) == id) {
            _selectedPickupDetails = null;
          }
        });
        _showSnack('Request approved! Visible to Delivery team.');
      } else {
        _showSnack(
          updated?['message']?.toString() ?? 'Failed to confirm request',
          isError: true,
        );
      }
    } catch (_) {
      _showSnack('Server connection error.', isError: true);
    }
  }

  Future<void> _handleStatusChange(Map req, String newStatus) async {
    final id = _entityId(req);
    try {
      final updated = await _apiPatch(
        '$_apiBase/pickups/$id/status',
        headers: _authHeaders(jsonBody: true),
        body: {'status': newStatus},
      );
      if (updated is Map && updated['message'] == null) {
        setState(() {
          _pickupRequests = _pickupRequests
              .map((item) => _entityId(item) == id ? updated : item)
              .toList();
          if (_selectedPickupDetails != null &&
              _entityId(_selectedPickupDetails!) == id) {
            _selectedPickupDetails = null;
          }
        });
      } else {
        _showSnack(
          updated?['message']?.toString() ?? 'Failed to update status',
          isError: true,
        );
      }
    } catch (_) {
      _showSnack('Server connection error.', isError: true);
    }
  }

  Future<void> _handleAdjustPoints(Map user, int amount) async {
    final userId = _entityId(user);
    try {
      final updatedUser = await _apiPatch(
        '$_apiBase/users/$userId/points',
        headers: _authHeaders(jsonBody: true),
        body: {'amount': amount},
      );
      if (updatedUser is Map && updatedUser['message'] == null) {
        setState(() {
          _usersList = _usersList.map((u) {
            if (_entityId(u) != userId) return u;
            return {
              ...u,
              ...updatedUser,
              'address': updatedUser['address'] ?? u['address'],
              'nationalId': updatedUser['nationalId'] ?? u['nationalId'],
              'phone': updatedUser['phone'] ?? u['phone'],
            };
          }).toList();
        });
      } else {
        _showSnack(
          updatedUser?['message']?.toString() ?? 'Failed to update points',
          isError: true,
        );
      }
    } catch (_) {
      _showSnack('Server connection error.', isError: true);
    }
  }

  Future<void> _pickRewardImage() async {
    final picker = ImagePicker();
    final XFile? picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );
    if (picked == null) return;
    final bytes = await picked.readAsBytes();
    final ext = picked.path.split('.').last.toLowerCase();
    final mime = ext == 'png' ? 'image/png' : 'image/jpeg';
    if (!mounted) return;
    setState(() {
      _rewardPreviewBytes = bytes;
      _rewardLogoBase64 = 'data:$mime;base64,${base64Encode(bytes)}';
    });
  }

  Future<void> _handleAddReward() async {
    final alt = _rewardBrandCtrl.text.trim();
    final points = int.tryParse(_rewardPointsCtrl.text.trim());
    if (alt.isEmpty || points == null || points <= 0) {
      _showSnack('Please enter valid brand name and points.', isError: true);
      return;
    }
    if (_rewardLogoBase64 == null) {
      _showSnack('Please select a brand logo image.', isError: true);
      return;
    }

    setState(() => _isSavingReward = true);
    try {
      final created = await _apiPost(
        '$_apiBase/rewards',
        headers: _authHeaders(jsonBody: true),
        body: {
          'alt': alt,
          'points': points,
          'category': _rewardCategory,
          'logo': _rewardLogoBase64,
        },
      );
      if (created is Map && created['message'] == null) {
        setState(() {
          _rewardsList = [created, ..._rewardsList];
          _rewardBrandCtrl.clear();
          _rewardPointsCtrl.clear();
          _rewardCategory = 'Cafe';
          _rewardLogoBase64 = null;
          _rewardPreviewBytes = null;
        });
        _showSnack('Reward added to store!');
      } else {
        _showSnack(
          created?['message']?.toString() ?? 'Failed to add reward',
          isError: true,
        );
      }
    } catch (_) {
      _showSnack('Server connection error.', isError: true);
    } finally {
      if (mounted) setState(() => _isSavingReward = false);
    }
  }

  Future<void> _handleDeleteReward(Map reward) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Reward'),
        content: const Text('Are you sure you want to delete this reward?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: Color(0xFFE11D48)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final id = _entityId(reward);
    try {
      final ok = await _apiDelete(
        '$_apiBase/rewards/$id',
        headers: _authHeaders(),
      );
      if (ok) {
        setState(() {
          _rewardsList = _rewardsList.where((r) => _entityId(r) != id).toList();
        });
      } else {
        _showSnack('Failed to delete reward', isError: true);
      }
    } catch (_) {
      _showSnack('Server connection error.', isError: true);
    }
  }

  String _formatItemsSummary(dynamic itemsObj) {
    if (itemsObj is! Map) return 'No items';
    final entries = itemsObj.entries.where((e) {
      final qty = num.tryParse(e.value.toString()) ?? 0;
      return qty > 0;
    }).toList();
    if (entries.isEmpty) return 'No items';
    return entries.map((e) => '${e.value} ${e.key}').join(', ');
  }

  String _formatPickupSchedule(Map? req) {
    final schedule = req?['schedule'];
    if (schedule == null) return 'Immediate / Not Scheduled';
    if (schedule is String && schedule.isNotEmpty) return schedule;
    if (schedule is Map) {
      final parts = [
        schedule['date']?.toString(),
        (schedule['time'] ?? schedule['slot'])?.toString(),
      ].where((s) => s != null && s.isNotEmpty).toList();
      if (parts.isNotEmpty) return parts.join(' • ');
    }
    return 'Immediate / Not Scheduled';
  }

  List get _filteredPickups {
    return _pickupRequests.where((req) {
      final status = req['status']?.toString() ?? '';
      final matchesStatus =
          _pickupStatusFilter == 'All' || status == _pickupStatusFilter;

      final reqType = req['source'] == 'company' ? 'company' : 'personal';
      final matchesType =
          _pickupTypeFilter == 'All' || reqType == _pickupTypeFilter;

      final q = _pickupSearchQuery.trim().toLowerCase();
      if (q.isEmpty) return matchesStatus && matchesType;

      final matchesSearch =
          (req['code']?.toString().toLowerCase().contains(q) ?? false) ||
          (req['requesterName']?.toString().toLowerCase().contains(q) ??
              false) ||
          (req['requesterPhone']?.toString().toLowerCase().contains(q) ??
              false) ||
          (req['address']?.toString().toLowerCase().contains(q) ?? false);

      return matchesStatus && matchesType && matchesSearch;
    }).toList();
  }

  List get _filteredUsers {
    return _usersList.where((u) {
      final role = u['role']?.toString() ?? '';
      final matchesRole = _userRoleFilter == 'All' || role == _userRoleFilter;

      final q = _userSearchQuery.trim().toLowerCase();
      if (q.isEmpty) return matchesRole;

      final matchesSearch =
          (u['nationalId']?.toString().toLowerCase().contains(q) ?? false) ||
          (u['name']?.toString().toLowerCase().contains(q) ?? false) ||
          (u['email']?.toString().toLowerCase().contains(q) ?? false) ||
          (u['phone']?.toString().toLowerCase().contains(q) ?? false);

      return matchesRole && matchesSearch;
    }).toList();
  }

  List get _topCouriersList {
    final couriers = _usersList.where((u) => u['role'] == 'delivery').map((
      driver,
    ) {
      final driverId = _entityId(driver);
      final completedTrips = _pickupRequests.where((req) {
        return req['status'] == 'Completed' &&
            (req['completedBy']?.toString() ?? '') == driverId;
      }).length;
      return {...driver, 'completedTrips': completedTrips};
    }).toList();

    couriers.sort((a, b) {
      final ptsA = int.tryParse(a['points']?.toString() ?? '0') ?? 0;
      final ptsB = int.tryParse(b['points']?.toString() ?? '0') ?? 0;
      return ptsB.compareTo(ptsA);
    });
    return couriers;
  }

  @override
  Widget build(BuildContext context) {
    final int userPoints =
        int.tryParse(_adminUser?['points']?.toString() ?? '') ?? 2450;
    const int recycledCount = 38;
    const int pendingPickups = 1;

    final int awaitingCount = _pickupRequests
        .where((p) => p['status'] == 'Awaiting Admin')
        .length;
    final int activeDeliveryCount = _pickupRequests
        .where((p) => p['status'] == 'Pending' || p['status'] == 'In Progress')
        .length;
    final int completedCount = _pickupRequests
        .where((p) => p['status'] == 'Completed')
        .length;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          Column(
            children: [
              CustomHeader(
                showBackground: true,
                onProfilePressed: widget.onHeaderProfilePressed,
                onUserDataChanged: () {
                  _loadAdminAndData();
                  widget.onUserDataChanged?.call();
                },
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeroCard(userPoints, recycledCount, pendingPickups),
                      if (_isAdmin) ...[
                        const SizedBox(height: 16),
                        _buildAdminTabs(),
                        const SizedBox(height: 16),
                        _buildAdminStatsGrid(
                          awaitingCount: awaitingCount,
                          activeDeliveryCount: activeDeliveryCount,
                          completedCount: completedCount,
                        ),
                        const SizedBox(height: 16),
                        if (_activeTab == 'pickups') _buildPickupsSection(),
                        if (_activeTab == 'users') _buildUsersSection(),
                        if (_activeTab == 'rewards') _buildRewardsSection(),
                        if (_activeTab == 'leaderboard')
                          _buildLeaderboardSection(),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (_selectedPickupDetails != null) _buildPickupDetailsModal(),
        ],
      ),
    );
  }

  Widget _buildHeroCard(int userPoints, int recycledCount, int pendingPickups) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                    children: [
                      const TextSpan(text: 'Welcome back, '),
                      TextSpan(
                        text: _adminFullName,
                        style: const TextStyle(color: Color(0xFF006847)),
                      ),
                      const TextSpan(text: '! 👋'),
                    ],
                  ),
                ),
              ),
              if (_isAdmin)
                IconButton(
                  onPressed: () => _refreshAllAdminData(),
                  icon: const Icon(Icons.refresh, color: Color(0xFF006847)),
                  tooltip: 'Refresh All Data',
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _isAdmin
                ? 'Admin Control Panel: Approve pickups, manage users & EcoPoints, and configure Rewards.'
                : 'Track your recycling impact, manage pickups, and check your earned rewards.',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textMuted,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: widget.onScanWaste,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF006847),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: const StadiumBorder(),
              ),
              child: const Text(
                'Scan New Waste 📸',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdminTabs() {
    final tabs = [
      ('pickups', 'Pickups (${_pickupRequests.length})'),
      ('users', 'Users (${_usersList.length})'),
      ('rewards', 'Rewards (${_rewardsList.length})'),
      ('leaderboard', 'Couriers (${_topCouriersList.length})'),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: tabs.map((t) {
          final isSelected = _activeTab == t.$1;
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: Text(
                t.$2,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: isSelected ? Colors.white : const Color(0xFF0F172A),
                ),
              ),
              selected: isSelected,
              selectedColor: const Color(0xFF006847),
              backgroundColor: Colors.white,
              onSelected: (_) => setState(() => _activeTab = t.$1),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildAdminStatsGrid({
    required int awaitingCount,
    required int activeDeliveryCount,
    required int completedCount,
  }) {
    return Row(
      children: [
        _buildStatCard(
          icon: Icons.hourglass_bottom,
          title: 'Awaiting Approval',
          value: '$awaitingCount Req',
        ),
        const SizedBox(width: 10),
        _buildStatCard(
          icon: Icons.two_wheeler,
          title: 'With Delivery',
          value: '$activeDeliveryCount Active',
        ),
        const SizedBox(width: 10),
        _buildStatCard(
          icon: Icons.check_circle_outline,
          title: 'Completed',
          value: '$completedCount Done',
        ),
      ],
    );
  }

  Widget _buildPickupsSection() {
    final list = _filteredPickups;
    return _sectionContainer(
      title: 'Pickup Requests (${list.length})',
      child: Column(
        children: [
          TextField(
            decoration: InputDecoration(
              hintText: 'Search by Code, Name, Phone, Address...',
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: _pickupSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _pickupSearchQuery = ''),
                    )
                  : null,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onChanged: (v) => setState(() => _pickupSearchQuery = v),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _pickupTypeFilter,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Type',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Types')),
                    DropdownMenuItem(
                      value: 'personal',
                      child: Text('Personal'),
                    ),
                    DropdownMenuItem(value: 'company', child: Text('Company')),
                  ],
                  onChanged: (v) =>
                      setState(() => _pickupTypeFilter = v ?? 'All'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _pickupStatusFilter,
                  isDense: true,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'All', child: Text('All Statuses')),
                    DropdownMenuItem(
                      value: 'Awaiting Admin',
                      child: Text('Awaiting Admin'),
                    ),
                    DropdownMenuItem(value: 'Pending', child: Text('Pending')),
                    DropdownMenuItem(
                      value: 'In Progress',
                      child: Text('In Progress'),
                    ),
                    DropdownMenuItem(
                      value: 'Completed',
                      child: Text('Completed'),
                    ),
                    DropdownMenuItem(
                      value: 'Cancelled',
                      child: Text('Cancelled'),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _pickupStatusFilter = v ?? 'All'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_loadingPickups)
            const Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            )
          else if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No pickup requests match your filter.'),
            )
          else
            ...list.map((req) {
              final status = req['status']?.toString() ?? 'Pending';
              final isAwaiting = status == 'Awaiting Admin';
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${req['code'] ?? '-'} • ${req['requesterName'] ?? '-'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                          ),
                        ),
                        _badge(
                          status,
                          isPositive: status == 'Completed' || isAwaiting,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${req['requesterPhone'] ?? '-'} • ${req['address'] ?? '-'}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Materials: ${_formatItemsSummary(req['items'])}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed: () =>
                              setState(() => _selectedPickupDetails = req),
                          child: const Text(
                            'Details',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                        if (isAwaiting) ...[
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF006847),
                              foregroundColor: Colors.white,
                            ),
                            onPressed: () => _handleConfirmPickup(req),
                            child: const Text(
                              'Approve',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                          OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFFE11D48),
                            ),
                            onPressed: () =>
                                _handleStatusChange(req, 'Cancelled'),
                            child: const Text(
                              'Reject',
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                        ] else
                          DropdownButton<String>(
                            value:
                                [
                                  'Pending',
                                  'In Progress',
                                  'Completed',
                                  'Cancelled',
                                ].contains(status)
                                ? status
                                : 'Pending',
                            isDense: true,
                            items: const [
                              DropdownMenuItem(
                                value: 'Pending',
                                child: Text('Pending'),
                              ),
                              DropdownMenuItem(
                                value: 'In Progress',
                                child: Text('In Progress'),
                              ),
                              DropdownMenuItem(
                                value: 'Completed',
                                child: Text('Completed'),
                              ),
                              DropdownMenuItem(
                                value: 'Cancelled',
                                child: Text('Cancelled'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) _handleStatusChange(req, val);
                            },
                          ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildUsersSection() {
    final list = _filteredUsers;
    return _sectionContainer(
      title: 'Registered Users & EcoPoints (${list.length})',
      child: Column(
        children: [
          TextField(
            decoration: InputDecoration(
              hintText: 'Search by National ID, Name, Phone, Email...',
              prefixIcon: const Icon(Icons.search, size: 18),
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onChanged: (v) => setState(() => _userSearchQuery = v),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _userRoleFilter,
            isDense: true,
            decoration: const InputDecoration(
              labelText: 'Role Filter',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'All', child: Text('All Roles')),
              DropdownMenuItem(value: 'user', child: Text('Personal (User)')),
              DropdownMenuItem(value: 'company', child: Text('Company')),
              DropdownMenuItem(value: 'delivery', child: Text('Delivery')),
              DropdownMenuItem(value: 'admin', child: Text('Admin')),
            ],
            onChanged: (v) => setState(() => _userRoleFilter = v ?? 'All'),
          ),
          const SizedBox(height: 12),
          if (_loadingUsers)
            const Padding(
              padding: EdgeInsets.all(20),
              child: CircularProgressIndicator(),
            )
          else if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No users match your search or filter.'),
            )
          else
            ...list.map((u) {
              final pts = int.tryParse(u['points']?.toString() ?? '0') ?? 0;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${u['name'] ?? '-'} (${u['role'] ?? '-'})',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          Text(
                            '${u['phone'] ?? '-'} • ID: ${u['nationalId'] ?? '-'}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppColors.textMuted,
                            ),
                          ),
                          Text(
                            '$pts Pts',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF006847),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      children: [
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF006847),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => _handleAdjustPoints(u, 100),
                          child: const Text(
                            '+100',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFE11D48),
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => _handleAdjustPoints(u, -100),
                          child: const Text(
                            '-100',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildRewardsSection() {
    return _sectionContainer(
      title: 'Manage Rewards (${_rewardsList.length})',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _rewardBrandCtrl,
            decoration: const InputDecoration(
              labelText: 'Brand / Partner Name',
              hintText: 'e.g., Costa Coffee',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _rewardPointsCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Required Points',
              hintText: 'e.g., 1500',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: _rewardCategory,
            decoration: const InputDecoration(
              labelText: 'Category',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'Cafe', child: Text('Cafe')),
              DropdownMenuItem(value: 'Restaurant', child: Text('Restaurant')),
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
            onChanged: (v) => setState(() => _rewardCategory = v ?? 'Cafe'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: _pickRewardImage,
                icon: const Icon(Icons.image_outlined),
                label: const Text('Choose Logo'),
              ),
              const SizedBox(width: 12),
              if (_rewardPreviewBytes != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    _rewardPreviewBytes!,
                    width: 44,
                    height: 44,
                    fit: BoxFit.cover,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF006847),
                foregroundColor: Colors.white,
              ),
              onPressed: _isSavingReward ? null : _handleAddReward,
              child: Text(
                _isSavingReward ? 'Uploading...' : '+ Add Reward to Store',
              ),
            ),
          ),
          const Divider(height: 24),
          if (_loadingRewards)
            const Center(child: CircularProgressIndicator())
          else
            ..._rewardsList.map((item) {
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  item['alt']?.toString() ?? '-',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                subtitle: Text(
                  '${item['category'] ?? '-'} • ${item['points'] ?? 0} Pts',
                ),
                trailing: IconButton(
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Color(0xFFE11D48),
                  ),
                  onPressed: () => _handleDeleteReward(item),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildLeaderboardSection() {
    final couriers = _topCouriersList;
    return _sectionContainer(
      title: 'Top Couriers Leaderboard (${couriers.length})',
      child: _loadingUsers
          ? const Center(child: CircularProgressIndicator())
          : couriers.isEmpty
          ? const Text('No delivery couriers registered yet.')
          : Column(
              children: List.generate(couriers.length, (index) {
                final driver = couriers[index];
                final medal = index == 0
                    ? '🥇'
                    : index == 1
                    ? '🥈'
                    : index == 2
                    ? '🥉'
                    : '#${index + 1}';
                final pts =
                    int.tryParse(driver['points']?.toString() ?? '0') ?? 0;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: index == 0
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Row(
                    children: [
                      Text(medal, style: const TextStyle(fontSize: 18)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              driver['name']?.toString() ?? '-',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              '${driver['completedTrips']} Pickups • $pts Pts',
                              style: const TextStyle(
                                fontSize: 11,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF006847),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => _handleAdjustPoints(driver, 100),
                        child: const Text(
                          '+100 Bonus',
                          style: TextStyle(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
    );
  }

  Widget _buildPickupDetailsModal() {
    final req = _selectedPickupDetails!;
    return GestureDetector(
      onTap: () => setState(() => _selectedPickupDetails = null),
      child: Container(
        color: Colors.black54,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: GestureDetector(
          onTap: () {},
          child: Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 540),
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Pickup ${req['code'] ?? ''}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      IconButton(
                        onPressed: () =>
                            setState(() => _selectedPickupDetails = null),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  Text('Schedule: ${_formatPickupSchedule(req)}'),
                  const SizedBox(height: 8),
                  Text(
                    'Requester: ${req['requesterName'] ?? '-'} (${req['requesterPhone'] ?? '-'})',
                  ),
                  const SizedBox(height: 6),
                  Text('Address: ${req['address'] ?? '-'}'),
                  const SizedBox(height: 6),
                  Text('Materials: ${_formatItemsSummary(req['items'])}'),
                  const SizedBox(height: 6),
                  Text(
                    'Estimated EcoPoints: +${req['totalEstimation'] ?? 0} Pts',
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () =>
                            setState(() => _selectedPickupDetails = null),
                        child: const Text('Close'),
                      ),
                      if (req['status'] == 'Awaiting Admin') ...[
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () =>
                              _handleStatusChange(req, 'Cancelled'),
                          child: const Text('Reject'),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF006847),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => _handleConfirmPickup(req),
                          child: const Text('Approve'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionContainer({required String title, required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const Divider(color: AppColors.border),
          child,
        ],
      ),
    );
  }

  Widget _badge(String text, {required bool isPositive}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: isPositive ? AppColors.badgeGreen : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: isPositive ? const Color(0xFF006847) : const Color(0xFF475569),
        ),
      ),
    );
  }

  Widget _buildStatCard({
    required IconData icon,
    required String title,
    required String value,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.badgeGreen,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: const Color(0xFF006847), size: 22),
            ),
            const SizedBox(height: 8),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              style: const TextStyle(
                fontSize: 10,
                color: AppColors.textMuted,
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
            ),
          ],
        ),
      ),
    );
  }

  Future<dynamic> _apiGet(String url, {Map<String, String>? headers}) async {
    final res = await _xhrRequest('GET', url, headers: headers);
    if (res == null || res.$1 < 200 || res.$1 >= 300) return null;
    return jsonDecode(res.$2);
  }

  Future<dynamic> _apiPost(
    String url, {
    Map<String, String>? headers,
    Map<String, dynamic>? body,
  }) async {
    final res = await _xhrRequest('POST', url, headers: headers, body: body);
    if (res == null) return null;
    return jsonDecode(res.$2);
  }

  Future<dynamic> _apiPatch(
    String url, {
    Map<String, String>? headers,
    Map<String, dynamic>? body,
  }) async {
    final res = await _xhrRequest('PATCH', url, headers: headers, body: body);
    if (res == null) return null;
    return jsonDecode(res.$2);
  }

  Future<bool> _apiDelete(String url, {Map<String, String>? headers}) async {
    final res = await _xhrRequest('DELETE', url, headers: headers);
    return res != null && res.$1 >= 200 && res.$1 < 300;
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
    } catch (e) {
      debugPrint('XHR error ($method $url): $e');
      if (!completer.isCompleted) completer.complete(null);
    }
    return completer.future;
  }
}
