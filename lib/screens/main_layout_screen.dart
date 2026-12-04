import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import 'home_screen.dart';
import 'pickup_screen.dart';
import 'scan_screen.dart';
import 'rewards_screen.dart';
import 'eco_points_wallet_screen.dart';
import 'eco_bot_assistant_screen.dart';
import 'dashboard_screen.dart';
import 'delivery_dashboard_screen.dart';
import 'login_screen.dart';
import 'register_screen.dart';
import '../widgets/eco_bot_avatar.dart';

class MainLayoutScreen extends StatefulWidget {
  const MainLayoutScreen({super.key});

  @override
  State<MainLayoutScreen> createState() => _MainLayoutScreenState();
}

class _MainLayoutScreenState extends State<MainLayoutScreen> {
  int _currentIndex = 0;
  String _authScreen = '';
  bool _showPickup = false;
  bool _showWallet = false;
  bool _showAssistant = false;
  int _walletReturnIndex = 0;
  bool _walletReturnToPickup = false;

  void _onTabTapped(int index) {
    setState(() {
      _currentIndex = index;
      _authScreen = '';
      _showPickup = false;
      _showWallet = false;
      _showAssistant = false;
    });
  }

  void _openPickup() {
    setState(() {
      _currentIndex = 1;
      _showPickup = true;
      _showWallet = false;
      _showAssistant = false;
      _authScreen = '';
    });
  }

  void _openWallet() {
    setState(() {
      _walletReturnIndex = _currentIndex;
      _walletReturnToPickup = _showPickup;
      _showWallet = true;
      _showPickup = false;
      _showAssistant = false;
      _authScreen = '';
    });
  }

  void _closeWallet() {
    setState(() {
      _showWallet = false;
      _currentIndex = _walletReturnIndex;
      _showPickup = _walletReturnToPickup;
    });
  }

  void _openAssistant() => setState(() => _showAssistant = true);
  void _closeAssistant() => setState(() => _showAssistant = false);

  void _openLogin() => setState(() => _authScreen = 'login');
  void _openRegister() => setState(() => _authScreen = 'register');
  void _closeAuth() => setState(() => _authScreen = '');

  @override
  Widget build(BuildContext context) {
    Widget currentBody;
    if (_authScreen == 'login') {
      currentBody = LoginScreen(
        onHeaderProfilePressed: _openLogin,
        onNavigateToRegister: _openRegister,
        onLoginSuccess: () {
          _closeAuth();
          _onTabTapped(0);
        },
      );
    } else if (_authScreen == 'register') {
      currentBody = RegisterScreen(
        onHeaderProfilePressed: _openLogin,
        onNavigateToLogin: _openLogin,
        onRegisterSuccess: () {
          _closeAuth();
          _onTabTapped(0);
        },
      );
    } else {
      final List<Widget> pages = [
        HomeScreen(
          onScanPressed: () => _onTabTapped(1),
          onPickupPressed: () => _onTabTapped(1),
          onProfilePressed: _openLogin,
          onEcoPointsDetailsPressed: _openWallet,
        ),
        ScanScreen(
          onHeaderProfilePressed: _openLogin,
          onPickupPressed: _openPickup,
          onEcoPointsDetailsPressed: _openWallet,
        ),
        RewardsScreen(
          onHeaderProfilePressed: _openLogin,
          onEcoPointsDetailsPressed: _openWallet,
        ),
        DashboardScreen(
          onScanWaste: () => _onTabTapped(1),
          onHeaderProfilePressed: _openLogin,
          onEcoPointsDetailsPressed: _openWallet,
        ),
        const DeliveryDashboardScreen(),
      ];

      currentBody = _showAssistant
          ? EcoBotAssistantScreen(onClose: _closeAssistant)
          : _showWallet
          ? EcoPointsWalletScreen(
              onBack: _closeWallet,
              onNewPickup: _openPickup,
              onRedeemRewards: () => _onTabTapped(2),
            )
          : _showPickup
          ? PickupScreen(
              onHeaderProfilePressed: _openLogin,
              onEcoPointsDetailsPressed: _openWallet,
            )
          : IndexedStack(index: _currentIndex, children: pages);
    }

    return Scaffold(
      body: currentBody,
      floatingActionButton: _authScreen.isEmpty && !_showAssistant
          ? FloatingActionButton(
              onPressed: _openAssistant,
              tooltip: 'EcoBot Assistant',
              backgroundColor: Colors.white,
              foregroundColor: AppColors.primary,
              child: const EcoBotAvatar(size: 48, showOnlineIndicator: true),
            )
          : null,
      bottomNavigationBar: _authScreen.isNotEmpty || _showAssistant
          ? null
          : Container(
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
                currentIndex: _currentIndex,
                onTap: _onTabTapped,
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
                items: [
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.home_outlined),
                    activeIcon: Icon(Icons.home),
                    label: 'Home',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.qr_code_scanner, size: 28),
                    label: 'Scan',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.card_giftcard_outlined),
                    activeIcon: Icon(Icons.card_giftcard),
                    label: 'Rewards',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.dashboard_outlined),
                    activeIcon: Icon(Icons.dashboard),
                    label: 'Dashboard',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.local_shipping_outlined),
                    activeIcon: Icon(Icons.local_shipping),
                    label: 'Delivery',
                  ),
                ],
              ),
            ),
    );
  }
}
