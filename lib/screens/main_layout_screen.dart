import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_colors.dart';
import '../widgets/eco_bot_widget.dart';
import 'home_screen.dart';
import 'pickup_screen.dart';
import 'scan_screen.dart';
import 'rewards_screen.dart';
import 'dashboard_screen.dart';
import 'login_screen.dart';
import 'register_screen.dart';
import 'corporate_screen.dart';
import 'delivery_dashboard_screen.dart';
import 'my_wallet_screen.dart';

class _NavTabEntry {
  final int pageIndex;
  final BottomNavigationBarItem item;

  const _NavTabEntry({required this.pageIndex, required this.item});
}

class MainLayoutScreen extends StatefulWidget {
  const MainLayoutScreen({super.key});

  @override
  State<MainLayoutScreen> createState() => _MainLayoutScreenState();
}

class _MainLayoutScreenState extends State<MainLayoutScreen> {
  int _currentPageIndex = 0;
  String _authScreen = '';
  bool _showWallet = false;
  String _userRole = 'user';
  Map<String, dynamic>? _pendingScannedItem;

  @override
  void initState() {
    super.initState();
    _checkRole();
  }

  Future<void> _checkRole() async {
    final prefs = await SharedPreferences.getInstance();
    final userStr = prefs.getString('user');
    if (userStr != null && userStr.isNotEmpty) {
      try {
        final decoded = jsonDecode(userStr);
        if (!mounted) return;
        final role = decoded is Map
            ? (decoded['role'] ?? 'user').toString().toLowerCase()
            : 'user';
        setState(() => _userRole = role);
        return;
      } catch (_) {}
    }

    if (mounted) {
      setState(() => _userRole = 'user');
    }
  }

  void _goToPage(int pageIndex) {
    setState(() {
      _currentPageIndex = pageIndex;
      _authScreen = '';
      _showWallet = false;
    });
  }

  void _handleSchedulePickupWithItem(Map<String, dynamic> scannedItem) {
    setState(() {
      _pendingScannedItem = Map<String, dynamic>.from(scannedItem);
      _currentPageIndex = 1; // الانتقال إلى PickupScreen
      _authScreen = '';
      _showWallet = false;
    });
  }

  void _openLogin() => setState(() {
    _authScreen = 'login';
    _showWallet = false;
  });

  void _openRegister() => setState(() {
    _authScreen = 'register';
    _showWallet = false;
  });

  void _closeAuth() => setState(() => _authScreen = '');

  void _openWalletFromHeader() {
    setState(() {
      _showWallet = true;
      _authScreen = '';
    });
  }

  void _closeWallet() => setState(() => _showWallet = false);

  @override
  Widget build(BuildContext context) {
    final bool isAdmin = _userRole == 'admin';
    final bool isCompanyOrAdmin = _userRole == 'company' || isAdmin;
    final bool isDeliveryOrAdmin = _userRole == 'delivery' || isAdmin;

    final List<Widget> pages = [
      // 0: Home
      HomeScreen(
        onScanPressed: () => _goToPage(2),
        onPickupPressed: () => _goToPage(1),
        onProfilePressed: _openWalletFromHeader,
        onUserDataChanged: _checkRole,
      ),
      // 1: Pickup (مخفية من الشريط السفلي ومتاحة من Home و Scan)
      PickupScreen(
        scannedItem: _pendingScannedItem,
        onHeaderProfilePressed: _openWalletFromHeader,
        onUserDataChanged: _checkRole,
        onNavigateToLogin: _openLogin,
        onBackToHome: () => _goToPage(0),
      ),
      // 2: Scan
      ScanScreen(
        onHeaderProfilePressed: _openWalletFromHeader,
        onUserDataChanged: _checkRole,
        onSchedulePickupWithItem: _handleSchedulePickupWithItem,
        onNavigateToPickup: () => _goToPage(1),
      ),
      // 3: Rewards
      RewardsScreen(
        onHeaderProfilePressed: _openWalletFromHeader,
        onUserDataChanged: _checkRole,
      ),
    ];

    final List<_NavTabEntry> navEntries = [
      const _NavTabEntry(
        pageIndex: 0,
        item: BottomNavigationBarItem(
          icon: Icon(Icons.home_outlined),
          activeIcon: Icon(Icons.home),
          label: 'Home',
        ),
      ),
      const _NavTabEntry(
        pageIndex: 2,
        item: BottomNavigationBarItem(
          icon: Icon(Icons.qr_code_scanner, size: 28),
          label: 'Scan',
        ),
      ),
      const _NavTabEntry(
        pageIndex: 3,
        item: BottomNavigationBarItem(
          icon: Icon(Icons.card_giftcard_outlined),
          activeIcon: Icon(Icons.card_giftcard),
          label: 'Rewards',
        ),
      ),
    ];

    if (isCompanyOrAdmin) {
      final int corpIndex = pages.length;
      pages.add(
        CorporateScreen(
          onNavigateLogin: _openLogin,
          onUnauthorizedHome: () => _goToPage(0),
          onHeaderProfilePressed: _openWalletFromHeader,
          onUserDataChanged: _checkRole,
        ),
      );
      navEntries.add(
        _NavTabEntry(
          pageIndex: corpIndex,
          item: const BottomNavigationBarItem(
            icon: Icon(Icons.business_outlined),
            activeIcon: Icon(Icons.business),
            label: 'Corporate',
          ),
        ),
      );
    }

    if (isDeliveryOrAdmin) {
      final int deliveryIndex = pages.length;
      pages.add(
        DeliveryDashboardScreen(
          onNavigateLogin: _openLogin,
          onUnauthorizedHome: () => _goToPage(0),
          onHeaderProfilePressed: _openWalletFromHeader,
          onUserDataChanged: _checkRole,
        ),
      );
      navEntries.add(
        _NavTabEntry(
          pageIndex: deliveryIndex,
          item: const BottomNavigationBarItem(
            icon: Icon(Icons.delivery_dining_outlined),
            activeIcon: Icon(Icons.delivery_dining),
            label: 'Delivery',
          ),
        ),
      );
    }

    if (isAdmin) {
      final int dashboardIndex = pages.length;
      pages.add(
        DashboardScreen(
          onScanWaste: () => _goToPage(2),
          onHeaderProfilePressed: _openWalletFromHeader,
          onUserDataChanged: _checkRole,
        ),
      );
      navEntries.add(
        _NavTabEntry(
          pageIndex: dashboardIndex,
          item: const BottomNavigationBarItem(
            icon: Icon(Icons.dashboard_outlined),
            activeIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
        ),
      );
    }

    Widget currentBody;
    if (_authScreen == 'login') {
      currentBody = LoginScreen(
        onHeaderProfilePressed: _openLogin,
        onNavigateToRegister: _openRegister,
        onLoginSuccess: () {
          _checkRole();
          _closeAuth();
          _goToPage(0);
        },
      );
    } else if (_authScreen == 'register') {
      currentBody = RegisterScreen(
        onHeaderProfilePressed: _openLogin,
        onNavigateToLogin: _openLogin,
        onRegisterSuccess: () {
          _checkRole();
          _closeAuth();
          _goToPage(0);
        },
      );
    } else if (_showWallet) {
      currentBody = MyWalletScreen(
        onNavigateLogin: _openLogin,
        onNavigateScan: () {
          _closeWallet();
          _goToPage(2);
        },
        onNavigateRewards: () {
          _closeWallet();
          _goToPage(3);
        },
        onHeaderProfilePressed: _openWalletFromHeader,
        onUserDataChanged: _checkRole,
      );
    } else {
      final int safePageIndex = _currentPageIndex >= pages.length
          ? 0
          : _currentPageIndex;
      currentBody = IndexedStack(index: safePageIndex, children: pages);
    }

    final int matchedNavIndex = navEntries.indexWhere(
      (e) => e.pageIndex == _currentPageIndex,
    );
    final int safeNavIndex = matchedNavIndex >= 0 ? matchedNavIndex : 0;

    return Scaffold(
      body: Stack(children: [currentBody, const EcoBotWidget()]),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 10,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: BottomNavigationBar(
          currentIndex: safeNavIndex,
          onTap: (navIdx) => _goToPage(navEntries[navIdx].pageIndex),
          type: BottomNavigationBarType.fixed,
          backgroundColor: Colors.white,
          selectedItemColor: AppColors.primary,
          unselectedItemColor: AppColors.textMuted,
          selectedLabelStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 11,
          ),
          unselectedLabelStyle: const TextStyle(fontSize: 11),
          elevation: 0,
          items: navEntries.map((e) => e.item).toList(),
        ),
      ),
    );
  }
}
