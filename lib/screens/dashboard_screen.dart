import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/api_service.dart';
import '../widgets/custom_header.dart';

class DashboardScreen extends StatefulWidget {
  final VoidCallback? onScanWaste;
  final VoidCallback? onHeaderProfilePressed;
  final VoidCallback? onUserDataChanged;
  final VoidCallback? onEcoPointsDetailsPressed;

  const DashboardScreen({
    super.key,
    this.onScanWaste,
    this.onHeaderProfilePressed,
    this.onUserDataChanged,
    this.onEcoPointsDetailsPressed,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic>? _adminUser;
  final TextEditingController _requestSearchController =
      TextEditingController();
  final GlobalKey _pickupSectionKey = GlobalKey();
  String _requestSearch = '';
  String _requestTypeFilter = 'All types';
  String _requestStatusFilter = 'All statuses';
  final List<Map<String, String>> _pickupRequests = [];

  @override
  void initState() {
    super.initState();
    _loadAdmin();
  }

  Future<void> _loadAdmin() async {
    final user = await ApiService.getStoredUser();
    if (!mounted) return;
    setState(() => _adminUser = user);
  }

  List<Map<String, String>> get _filteredPickupRequests {
    final query = _requestSearch.trim().toLowerCase();
    return _pickupRequests.where((request) {
      final matchesQuery =
          query.isEmpty ||
          request.values.any((value) => value.toLowerCase().contains(query));
      final matchesType =
          _requestTypeFilter == 'All types' ||
          request['type'] == _requestTypeFilter;
      final matchesStatus =
          _requestStatusFilter == 'All statuses' ||
          request['status'] == _requestStatusFilter;
      return matchesQuery && matchesType && matchesStatus;
    }).toList();
  }

  void _updateRequestStatus(Map<String, String> request, String status) {
    setState(() => request['status'] = status);
  }

  @override
  void dispose() {
    _requestSearchController.dispose();
    super.dispose();
  }

  void _showAdminPanel(String title) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textDark,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'This section will show live server data when the backend is connected.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String get _adminFullName {
    if (_adminUser == null) return "Admin";
    if (_adminUser!['firstName'] != null && _adminUser!['lastName'] != null) {
      return '${_adminUser!['firstName'].toString().trim()} ${_adminUser!['lastName'].toString().trim()}';
    }
    return _adminUser!['name'] ?? 'Admin';
  }

  @override
  Widget build(BuildContext context) {
    final userPoints = _adminUser?['points']?.toString() ?? '—';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          CustomHeader(
            showBackground: true,
            onProfilePressed: widget.onHeaderProfilePressed,
            onEcoPointsDetailsPressed: widget.onEcoPointsDetailsPressed,
            onUserDataChanged: () {
              _loadAdmin();
              if (widget.onUserDataChanged != null) widget.onUserDataChanged!();
            },
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RichText(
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
                                style: const TextStyle(
                                  color: Color(0xFF006847),
                                ),
                              ),
                              const TextSpan(text: '! 👋'),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Track your recycling impact, manage pickups, and check your earned rewards.',
                          style: TextStyle(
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
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _buildStatCard(
                        icon: Icons.park_outlined,
                        title: 'Total EcoPoints',
                        value: userPoints,
                      ),
                      const SizedBox(width: 10),
                      _buildStatCard(
                        icon: Icons.recycling,
                        title: 'Items Recycled',
                        value: '—',
                      ),
                      const SizedBox(width: 10),
                      _buildStatCard(
                        icon: Icons.local_shipping_outlined,
                        title: 'Pending Pickups',
                        value: '—',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildAdminTools(),
                  const SizedBox(height: 16),
                  _buildPickupRequestsSection(),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAdminTools() {
    const tools = [
      (
        title: 'Pickup requests',
        subtitle: 'Review and track orders',
        icon: Icons.receipt_long_outlined,
      ),
      (
        title: 'Users & points',
        subtitle: 'Members and balances',
        icon: Icons.people_outline,
      ),
      (
        title: 'Manage rewards',
        subtitle: 'Offers and redemptions',
        icon: Icons.card_giftcard_outlined,
      ),
      (
        title: 'Top couriers',
        subtitle: 'Courier leaderboard',
        icon: Icons.leaderboard_outlined,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Dashboard tools',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textDark,
            ),
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final itemWidth = ((constraints.maxWidth - 10) / 2).clamp(
              145.0,
              320.0,
            );
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: tools.map((tool) {
                return SizedBox(
                  width: itemWidth,
                  child: Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () {
                        if (tool.title == 'Pickup requests') {
                          final sectionContext =
                              _pickupSectionKey.currentContext;
                          if (sectionContext != null) {
                            Scrollable.ensureVisible(
                              sectionContext,
                              duration: const Duration(milliseconds: 250),
                            );
                          }
                          return;
                        }
                        _showAdminPanel(tool.title);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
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
                              child: Icon(
                                tool.icon,
                                color: AppColors.primary,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tool.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.textDark,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    tool.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildPickupRequestsSection() {
    final requests = _filteredPickupRequests;
    const types = ['All types', 'Home Pickup', 'Community Bin', 'Delivery'];
    const statuses = [
      'All statuses',
      'Pending',
      'Approved',
      'In Progress',
      'Completed',
      'Cancelled',
    ];

    return Container(
      key: _pickupSectionKey,
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pickup Requests & Delivery Tracking',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Live pickup requests will appear here when the backend is connected.',
            style: TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _requestSearchController,
            onChanged: (value) => setState(() => _requestSearch = value),
            decoration: InputDecoration(
              hintText: 'Search code, customer, material, address, status...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _requestSearch.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      onPressed: () {
                        _requestSearchController.clear();
                        setState(() => _requestSearch = '');
                      },
                      icon: const Icon(Icons.close),
                    ),
              isDense: true,
              filled: true,
              fillColor: AppColors.background,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: AppColors.border),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  initialValue: _requestTypeFilter,
                  isExpanded: true,
                  decoration: _filterDecoration('Order type'),
                  items: types
                      .map(
                        (type) => DropdownMenuItem(
                          value: type,
                          child: Text(type, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _requestTypeFilter = value);
                    }
                  },
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  initialValue: _requestStatusFilter,
                  isExpanded: true,
                  decoration: _filterDecoration('Order status'),
                  items: statuses
                      .map(
                        (status) => DropdownMenuItem(
                          value: status,
                          child: Text(status, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value != null) {
                      setState(() => _requestStatusFilter = value);
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Pickup requests',
            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
          const SizedBox(height: 6),
          if (requests.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No pickup requests available.',
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowColor: WidgetStateProperty.all(
                  const Color(0xFFF1F5F9),
                ),
                columnSpacing: 14,
                horizontalMargin: 10,
                columns: const [
                  DataColumn(label: SizedBox(width: 78, child: Text('Code'))),
                  DataColumn(
                    label: SizedBox(width: 120, child: Text('Requests')),
                  ),
                  DataColumn(label: SizedBox(width: 105, child: Text('Type'))),
                  DataColumn(
                    label: SizedBox(width: 165, child: Text('Materials')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 175, child: Text('Address')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 110, child: Text('Status')),
                  ),
                  DataColumn(
                    label: SizedBox(width: 112, child: Text('Admin actions')),
                  ),
                ],
                rows: requests.map((request) {
                  final status = request['status']!;
                  final nextStatus = switch (status) {
                    'Pending' => 'Approved',
                    'Approved' => 'In Progress',
                    'In Progress' => 'Completed',
                    _ => null,
                  };
                  return DataRow(
                    cells: [
                      DataCell(_requestCell(request['code']!, bold: true)),
                      DataCell(_requestCell(request['request']!)),
                      DataCell(_requestCell(request['type']!)),
                      DataCell(_requestCell(request['materials']!)),
                      DataCell(_requestCell(request['address']!)),
                      DataCell(_buildRequestStatus(status)),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: nextStatus == null
                                  ? 'No further status'
                                  : status == 'Pending'
                                  ? 'Approve request'
                                  : 'Advance to $nextStatus',
                              visualDensity: VisualDensity.compact,
                              onPressed: nextStatus == null
                                  ? null
                                  : () => _updateRequestStatus(
                                      request,
                                      nextStatus,
                                    ),
                              icon: Icon(
                                status == 'Pending'
                                    ? Icons.check_circle_outline
                                    : Icons.task_alt,
                                color: AppColors.primary,
                                size: 20,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Cancel request',
                              visualDensity: VisualDensity.compact,
                              onPressed:
                                  status == 'Completed' || status == 'Cancelled'
                                  ? null
                                  : () => _updateRequestStatus(
                                      request,
                                      'Cancelled',
                                    ),
                              icon: const Icon(
                                Icons.cancel_outlined,
                                color: AppColors.error,
                                size: 20,
                              ),
                            ),
                          ],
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

  InputDecoration _filterDecoration(String label) {
    return InputDecoration(
      labelText: label,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: AppColors.border),
      ),
    );
  }

  Widget _requestCell(String value, {bool bold = false}) {
    return SizedBox(
      width: 165,
      child: Text(
        value,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
          color: AppColors.textDark,
        ),
      ),
    );
  }

  Widget _buildRequestStatus(String status) {
    final color = switch (status) {
      'Completed' => AppColors.primary,
      'In Progress' || 'Approved' => const Color(0xFFB45309),
      'Cancelled' => AppColors.error,
      _ => const Color(0xFF475569),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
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
                fontSize: 15,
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
}
