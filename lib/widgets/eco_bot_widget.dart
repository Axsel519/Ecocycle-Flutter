import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_colors.dart';

// عدّل الـ Base URL حسب بيئة التشغيل:
// Web / iOS Simulator: http://localhost:5000/ai/chat
// Android Emulator: http://10.0.2.2:5000/ai/chat
// Real Device: http://<YOUR_PC_IP>:5000/ai/chat
const String kEcoBotApiUrl = 'http://localhost:5000/api/ai/chat';
const String kEcoBotAvatarAsset = 'images/EcoBot.jpg';

class _BotMessage {
  final String id;
  final String sender; // 'bot' | 'user'
  final String text;

  const _BotMessage({
    required this.id,
    required this.sender,
    required this.text,
  });
}

class _BotLocale {
  final String welcome;
  final List<String> suggestions;
  final String placeholder;
  final String error;
  final String switchBtn;

  const _BotLocale({
    required this.welcome,
    required this.suggestions,
    required this.placeholder,
    required this.error,
    required this.switchBtn,
  });
}

class EcoBotWidget extends StatefulWidget {
  const EcoBotWidget({super.key});

  @override
  State<EcoBotWidget> createState() => _EcoBotWidgetState();
}

class _EcoBotWidgetState extends State<EcoBotWidget> {
  static const Map<String, _BotLocale> _locales = {
    'en': _BotLocale(
      welcome: "Welcome to EcoBot! 🌱 I'm your EcoCycle Assistant.\nAsk me about your EcoPoints balance, recent pickup orders, available rewards, or material rates!",
      suggestions: [
        'What is my points balance?',
        'Status of my last order?',
        'What rewards can I redeem?',
        'Cardboard & cans rates?',
      ],
      placeholder: 'Type your question here...',
      error: "Sorry, couldn't connect to the server right now. Please make sure the backend is running.",
      switchBtn: 'عربي',
    ),
    'ar': _BotLocale(
      welcome: 'أهلاً بك في EcoBot! 🌱 أنا مساعدك الذكي في EcoCycle.\nاسألني عن رصيد نقاطك، حالة طلباتك، الجوائز المتاحة، أو أسعار الخامات وطريقة حساب النقاط!',
      suggestions: [
        'كام رصيد نقاطي دلوقتي؟',
        'إيه حالة آخر طلب ليا؟',
        'أقدر أستبدل نقاطي بإيه؟',
        'إيه أسعار الكرتون والكانز؟',
      ],
      placeholder: 'اكتب سؤالك هنا...',
      error: 'عذراً، تعذر الاتصال بالسيرفر حالياً. تأكد أن الباك إند يعمل ثم حاول مرة أخرى.',
      switchBtn: 'EN',
    ),
  };

  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  String _lang = 'en';
  bool _isOpen = false;
  bool _loading = false;
  late List<_BotMessage> _messages;

  @override
  void initState() {
    super.initState();
    _messages = [
      _BotMessage(id: '1', sender: 'bot', text: _locales['en']!.welcome),
    ];
    _inputController.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _hasArabic(String text) => RegExp(r'[\u0600-\u06FF]').hasMatch(text);

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent + 120,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    });
  }

  void _toggleLanguage() {
    final targetLang = _lang == 'en' ? 'ar' : 'en';
    setState(() {
      _lang = targetLang;
      if (_messages.length == 1) {
        _messages = [
          _BotMessage(
            id: '1',
            sender: 'bot',
            text: _locales[targetLang]!.welcome,
          ),
        ];
      }
    });
    _scrollToBottom();
  }

  Future<String> _fetchBotReply(String text, List<_BotMessage> history) async {
    final prefs = await SharedPreferences.getInstance();
    final token =
        prefs.getString('authToken') ?? prefs.getString('token') ?? '';

    final headers = <String, String>{
      'Content-Type': 'application/json',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };

    final response = await http
        .post(
          Uri.parse(kEcoBotApiUrl),
          headers: headers,
          body: jsonEncode({
            'message': text,
            'history': history
                .map((m) => {'sender': m.sender, 'text': m.text})
                .toList(),
          }),
        )
        .timeout(const Duration(seconds: 20));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('Request failed with status ${response.statusCode}');
    }

    final decoded = jsonDecode(response.body);
    if (decoded is Map && decoded['reply'] != null) {
      return decoded['reply'].toString();
    }
    return _locales[_lang]!.error;
  }

  Future<void> _sendMessage(String rawText) async {
    final cleanText = rawText.trim();
    if (cleanText.isEmpty || _loading) return;

    final userMsg = _BotMessage(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      sender: 'user',
      text: cleanText,
    );

    final nextHistory = [..._messages, userMsg];

    setState(() {
      _messages = nextHistory;
      _loading = true;
    });
    _inputController.clear();
    _scrollToBottom();

    try {
      final reply = await _fetchBotReply(cleanText, nextHistory);
      if (!mounted) return;
      setState(() {
        _messages = [
          ..._messages,
          _BotMessage(
            id: '${DateTime.now().millisecondsSinceEpoch}_bot',
            sender: 'bot',
            text: reply,
          ),
        ];
      });
    } catch (e) {
      debugPrint('Chat error: $e');
      if (!mounted) return;
      setState(() {
        _messages = [
          ..._messages,
          _BotMessage(
            id: '${DateTime.now().millisecondsSinceEpoch}_err',
            sender: 'bot',
            text: _locales[_lang]!.error,
          ),
        ];
      });
    } finally {
      if (mounted) {
        setState(() => _loading = false);
        _scrollToBottom();
      }
    }
  }

  Widget _buildAvatar({required double size}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.badgeGreen,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        kEcoBotAvatarAsset,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Icon(
          Icons.smart_toy_rounded,
          size: size * 0.58,
          color: AppColors.primary,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentLocale = _locales[_lang]!;
    final isArUi = _lang == 'ar';
    final canSend = _inputController.text.trim().isNotEmpty && !_loading;
    final screenHeight = MediaQuery.of(context).size.height;
    final maxPopupHeight = math.max(160.0, math.min(440.0, screenHeight - 185));

    return SafeArea(
      child: Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isOpen)
                Container(
                  constraints: BoxConstraints(
                    maxWidth: 380,
                    maxHeight: maxPopupHeight,
                  ),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppColors.border),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.14),
                        blurRadius: 20,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Header
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        color: AppColors.primary,
                        child: Row(
                          children: [
                            _buildAvatar(size: 36),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'EcoBot Assistant',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  Text(
                                    '● Online',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Color(0xFFA7F3D0),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed: _toggleLanguage,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white,
                                backgroundColor: Colors.white.withValues(
                                  alpha: 0.16,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: Text(
                                currentLocale.switchBtn,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              onPressed: () => setState(() => _isOpen = false),
                              icon: const Icon(
                                Icons.close,
                                color: Colors.white,
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                            ),
                          ],
                        ),
                      ),

                      // Messages body
                      Flexible(
                        child: Container(
                          color: const Color(0xFFF8FAFC),
                          child: ListView(
                            controller: _scrollController,
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(10),
                            children: [
                              for (final msg in _messages) ...[
                                _buildMessageRow(msg),
                                const SizedBox(height: 8),
                              ],
                              if (_messages.length == 1 && !_loading)
                                Directionality(
                                  textDirection: isArUi
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                                  child: Padding(
                                    padding: const EdgeInsets.only(
                                      top: 2,
                                      bottom: 6,
                                    ),
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: currentLocale.suggestions
                                          .map(
                                            (s) => ActionChip(
                                              label: Text(
                                                s,
                                                style: const TextStyle(
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              backgroundColor: Colors.white,
                                              side: const BorderSide(
                                                color: AppColors.border,
                                              ),
                                              onPressed: () => _sendMessage(s),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                ),
                              if (_loading)
                                Row(
                                  children: [
                                    _buildAvatar(size: 28),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: AppColors.border,
                                        ),
                                      ),
                                      child: const SizedBox(
                                        width: 36,
                                        height: 16,
                                        child: Center(
                                          child: LinearProgressIndicator(
                                            color: AppColors.primary,
                                            backgroundColor:
                                                AppColors.badgeGreen,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),

                      // Input footer
                      Container(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(
                            top: BorderSide(color: AppColors.border),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _inputController,
                                textDirection: isArUi
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                textInputAction: TextInputAction.send,
                                onSubmitted: (v) => _sendMessage(v),
                                decoration: InputDecoration(
                                  hintText: currentLocale.placeholder,
                                  hintStyle: const TextStyle(fontSize: 13),
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              onPressed: canSend
                                  ? () => _sendMessage(_inputController.text)
                                  : null,
                              style: IconButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.send_rounded, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

              // Floating trigger button
              GestureDetector(
                onTap: () {
                  setState(() => _isOpen = !_isOpen);
                  if (!_isOpen) return;
                  _scrollToBottom();
                },
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: _buildAvatar(size: 56),
                    ),
                    Positioned(
                      right: 1,
                      bottom: 1,
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          color: Colors.greenAccent.shade700,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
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
    );
  }

  Widget _buildMessageRow(_BotMessage msg) {
    final isUser = msg.sender == 'user';
    final isRtl = _hasArabic(msg.text);

    return Directionality(
      textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
      child: Row(
        mainAxisAlignment: isUser
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (!isUser) ...[_buildAvatar(size: 28), const SizedBox(width: 8)],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              decoration: BoxDecoration(
                color: isUser ? AppColors.primary : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: isUser ? null : Border.all(color: AppColors.border),
              ),
              child: Text(
                msg.text,
                style: TextStyle(
                  color: isUser ? Colors.white : AppColors.textDark,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
