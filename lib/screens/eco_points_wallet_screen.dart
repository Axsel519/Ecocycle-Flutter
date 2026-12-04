import 'package:flutter/material.dart';

import '../core/api_service.dart';
import '../core/app_colors.dart';

class EcoPointsWalletScreen extends StatefulWidget {
  final VoidCallback onNewPickup;
  final VoidCallback onRedeemRewards;
  final VoidCallback onBack;

  const EcoPointsWalletScreen({
    super.key,
    required this.onNewPickup,
    required this.onRedeemRewards,
    required this.onBack,
  });

  @override
  State<EcoPointsWalletScreen> createState() => _EcoPointsWalletScreenState();
}

class _EcoPointsWalletScreenState extends State<EcoPointsWalletScreen> {
  Map<String, dynamic>? _user;

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    final user = await ApiService.getStoredUser();
    if (!mounted) return;
    setState(() => _user = user);
  }

  String get _accountName {
    if (_user == null) return 'Account';
    final firstName = _user!['firstName']?.toString().trim() ?? '';
    final lastName = _user!['lastName']?.toString().trim() ?? '';
    final fullName = '$firstName $lastName'.trim();
    return fullName.isNotEmpty
        ? fullName
        : _user!['name']?.toString() ?? 'Account';
  }

  String get _availablePoints =>
      (_user?['points'] ?? _user?['ecoPoints'])?.toString() ?? '—';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final isWide = constraints.maxWidth >= 760;
                        final heading = Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  onPressed: widget.onBack,
                                  tooltip: 'Back',
                                  icon: const Icon(Icons.arrow_back),
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: RichText(
                                    text: TextSpan(
                                      style: const TextStyle(
                                        fontSize: 22,
                                        fontWeight: FontWeight.w800,
                                        color: AppColors.textDark,
                                      ),
                                      children: [
                                        const TextSpan(
                                          text: 'My Eco Points Wallet: ',
                                        ),
                                        TextSpan(
                                          text: _accountName,
                                          style: const TextStyle(
                                            color: AppColors.primary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Padding(
                              padding: EdgeInsets.only(left: 52, top: 2),
                              child: Text(
                                'Track your earned recycling points, pending pickup rewards, and order history.',
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.4,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                          ],
                        );

                        final actions = Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            ElevatedButton.icon(
                              onPressed: widget.onNewPickup,
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('New Pickup'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF176B45),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 13,
                                ),
                              ),
                            ),
                            ElevatedButton.icon(
                              onPressed: widget.onRedeemRewards,
                              icon: const Icon(Icons.card_giftcard, size: 18),
                              label: const Text('Redeem Rewards'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF202522),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 13,
                                ),
                              ),
                            ),
                          ],
                        );

                        if (isWide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: heading),
                              const SizedBox(width: 20),
                              actions,
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            heading,
                            const SizedBox(height: 16),
                            actions,
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 24),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 760 ? 3 : 1;
                      final gap = 14.0;
                      final width =
                          (constraints.maxWidth - gap * (columns - 1)) /
                          columns;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          SizedBox(
                            width: width,
                            child: _WalletStat(
                              title: 'Available EcoPoints',
                              value: _availablePoints,
                              icon: Icons.attach_money,
                              iconBackground: const Color(0xFFE3FAEF),
                              iconForeground: const Color(0xFF176B45),
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: const _WalletStat(
                              title: 'Pending Pickup Points',
                              value: '—',
                              icon: Icons.hourglass_bottom_rounded,
                              iconBackground: Color(0xFFFFF3D6),
                              iconForeground: Color(0xFF9A6B12),
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: const _WalletStat(
                              title: 'Completed Pickups',
                              value: '—',
                              icon: Icons.recycling_rounded,
                              iconBackground: Color(0xFFE4F2FF),
                              iconForeground: Color(0xFF3477B8),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 28),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Padding(
                          padding: EdgeInsets.fromLTRB(18, 18, 18, 14),
                          child: Text(
                            'My Recycling Orders & Points History',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.textDark,
                            ),
                          ),
                        ),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: DataTable(
                            headingRowColor: WidgetStateProperty.all(
                              const Color(0xFFF4F8F5),
                            ),
                            headingRowHeight: 58,
                            horizontalMargin: 24,
                            columnSpacing: 38,
                            headingTextStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textDark,
                            ),
                            columns: const [
                              DataColumn(
                                label: SizedBox(
                                  width: 120,
                                  child: Text('Order Code'),
                                ),
                              ),
                              DataColumn(
                                label: SizedBox(
                                  width: 180,
                                  child: Text('Recycled Materials'),
                                ),
                              ),
                              DataColumn(
                                label: SizedBox(
                                  width: 240,
                                  child: Text('Address'),
                                ),
                              ),
                              DataColumn(
                                label: SizedBox(
                                  width: 120,
                                  child: Text('Status'),
                                ),
                              ),
                              DataColumn(
                                label: SizedBox(
                                  width: 90,
                                  child: Text('Points'),
                                ),
                              ),
                            ],
                            rows: const [],
                          ),
                        ),
                        const Padding(
                          padding: EdgeInsets.fromLTRB(18, 10, 18, 18),
                          child: Text(
                            'No recycling orders yet.',
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textMuted,
                            ),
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
      ),
    );
  }
}

class _WalletStat extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color iconBackground;
  final Color iconForeground;

  const _WalletStat({
    required this.title,
    required this.value,
    required this.icon,
    required this.iconBackground,
    required this.iconForeground,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: iconBackground,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: iconForeground),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textDark,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
