import 'package:flutter/material.dart';

import '../core/api_service.dart';
import '../widgets/eco_bot_avatar.dart';

class EcoBotAssistantScreen extends StatefulWidget {
  final VoidCallback onClose;

  const EcoBotAssistantScreen({super.key, required this.onClose});

  @override
  State<EcoBotAssistantScreen> createState() => _EcoBotAssistantScreenState();
}

class _EcoBotAssistantScreenState extends State<EcoBotAssistantScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<_ChatMessage> _messages = [];
  Map<String, dynamic>? _user;
  bool _isArabic = false;

  String _text(String english, String arabic) => _isArabic ? arabic : english;

  List<String> get _suggestions => [
    _text('What is my points balance?', 'كم رصيد نقاطي؟'),
    _text('Status of my last order?', 'ما حالة آخر طلب؟'),
    _text('What rewards can I redeem?', 'ما المكافآت التي يمكنني استبدالها؟'),
    _text('Cardboard & cans rates?', 'ما أسعار الكرتون والعلب؟'),
  ];

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadUser() async {
    final user = await ApiService.getStoredUser();
    if (!mounted) return;
    setState(() => _user = user);
  }

  void _sendMessage([String? suggestion]) {
    final message = (suggestion ?? _messageController.text).trim();
    if (message.isEmpty) return;

    setState(() {
      _messages.add(_ChatMessage(message, isUser: true));
      _messages.add(_ChatMessage(_replyTo(message), isUser: false));
      _messageController.clear();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _replyTo(String message) {
    final query = message.toLowerCase();
    final points = _user?['points'] ?? _user?['ecoPoints'];

    if (_containsAny(query, ['point', 'balance', 'نقاط', 'رصيد'])) {
      if (points == null) {
        return _text(
          'Your EcoPoints balance will appear when account data is connected.',
          'سيظهر رصيد نقاط EcoPoints عند ربط بيانات الحساب.',
        );
      }
      return _text(
        'Your EcoPoints balance is $points.',
        'رصيدك من نقاط EcoPoints هو $points.',
      );
    }
    if (_containsAny(query, ['order', 'pickup', 'status', 'طلب', 'استلام'])) {
      return _text(
        'Order status will appear here when pickup history is connected.',
        'ستظهر حالة الطلب هنا عند ربط سجل عمليات الاستلام.',
      );
    }
    if (_containsAny(query, ['reward', 'redeem', 'مكافأة', 'المكافآت'])) {
      return _text(
        'Browse the Rewards screen to see available redemption options.',
        'تصفح شاشة المكافآت لمعرفة خيارات الاستبدال المتاحة.',
      );
    }
    if (_containsAny(query, [
      'cardboard',
      'can',
      'rate',
      'material',
      'كرتون',
      'علب',
    ])) {
      return _text(
        'Material rates will appear here when recycling rate data is connected.',
        'ستظهر أسعار المواد هنا عند ربط بيانات أسعار إعادة التدوير.',
      );
    }
    return _text(
      'I can help with EcoPoints, pickup orders, rewards, and recycling rates. Live assistant responses will be available when connected.',
      'يمكنني مساعدتك في نقاط EcoPoints وطلبات الاستلام والمكافآت وأسعار إعادة التدوير. ستتوفر الردود المباشرة عند الاتصال بالخدمة.',
    );
  }

  bool _containsAny(String text, List<String> terms) =>
      terms.any(text.contains);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 18),
              children: [
                _buildAssistantMessage(
                  _text(
                    "Welcome to EcoBot! 🌱 I'm your EcoCycle Assistant.\nAsk me about your EcoPoints balance, recent pickup orders, available rewards, or material rates!",
                    'مرحباً بك في EcoBot! 🌱 أنا مساعد EcoCycle.\nاسألني عن رصيد نقاطك أو طلبات الاستلام أو المكافآت أو أسعار المواد!',
                  ),
                ),
                if (_messages.isEmpty) ...[
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final suggestion in _suggestions)
                        _buildSuggestion(suggestion),
                    ],
                  ),
                ],
                if (_messages.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  for (final message in _messages)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: message.isUser
                          ? _buildUserMessage(message.text)
                          : _buildAssistantMessage(message.text),
                    ),
                ],
              ],
            ),
          ),
          _buildComposer(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF08694D), Color(0xFF0D7657)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 66,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                const EcoBotAvatar(size: 42, showOnlineIndicator: true),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _text('EcoBot Assistant', 'مساعد EcoBot'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                              color: Color(0xFF9AF0BE),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _text('Ready to help', 'جاهز للمساعدة'),
                            style: const TextStyle(
                              color: Color(0xFFD8F3E5),
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                OutlinedButton(
                  onPressed: () => setState(() => _isArabic = !_isArabic),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0x668AD5B1)),
                    minimumSize: const Size(44, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                  child: Text(_isArabic ? 'EN' : 'عربي'),
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: widget.onClose,
                  tooltip: _text('Close assistant', 'إغلاق المساعد'),
                  icon: const Icon(Icons.close, color: Colors.white, size: 20),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                    minimumSize: const Size(36, 36),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAssistantMessage(String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const EcoBotAvatar(size: 26, showOnlineIndicator: false),
        const SizedBox(width: 10),
        Flexible(
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * 0.76,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(15),
                topRight: Radius.circular(15),
                bottomRight: Radius.circular(15),
              ),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.025),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Text(
              text,
              style: const TextStyle(
                color: Color(0xFF3B4750),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildUserMessage(String text) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: const BoxDecoration(
          color: Color(0xFF0D7657),
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(15),
            topRight: Radius.circular(15),
            bottomLeft: Radius.circular(15),
          ),
        ),
        child: Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            height: 1.4,
          ),
        ),
      ),
    );
  }

  Widget _buildSuggestion(String text) {
    return Material(
      color: const Color(0xFFF2FBF6),
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        onTap: () => _sendMessage(text),
        borderRadius: BorderRadius.circular(22),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0xFFD4F0E1)),
          ),
          child: Text(
            text,
            style: const TextStyle(
              color: Color(0xFF457A63),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildComposer() {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE5E9EC))),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _messageController,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendMessage(),
                decoration: InputDecoration(
                  hintText: _text(
                    'Type your question here...',
                    'اكتب سؤالك هنا...',
                  ),
                  hintStyle: const TextStyle(
                    color: Color(0xFF8A9399),
                    fontSize: 13,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(color: Color(0xFFD8DEE2)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(
                      color: Color(0xFF75B99A),
                      width: 1.3,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 9),
            SizedBox(
              width: 42,
              height: 42,
              child: Material(
                color: const Color(0xFF98A7B8),
                shape: const CircleBorder(),
                child: IconButton(
                  onPressed: _sendMessage,
                  tooltip: _text('Send message', 'إرسال الرسالة'),
                  icon: const Icon(
                    Icons.send_rounded,
                    size: 19,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatMessage {
  final String text;
  final bool isUser;

  const _ChatMessage(this.text, {required this.isUser});
}
