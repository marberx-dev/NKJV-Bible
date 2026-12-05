import 'dart:async';
import 'dart:convert';

import 'package:biblebookapp/view/screens/dashboard/constants.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _bookSvg =
    '<svg viewBox="0 0 24 24" fill="none" stroke="#FBE9C6" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 6.8C10.3 5.1 7.5 4.6 4 4.6v13.2c3.5 0 6.3.5 8 2.2 1.7-1.7 4.5-2.2 8-2.2V4.6c-3.5 0-6.3.5-8 2.2z"/><path d="M12 6.8v13.2"/></svg>';
const String _praySvg =
    '<svg viewBox="0 0 24 24" fill="none" stroke="#FBE9C6" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M12 21.5c-1.4 0-3.8-.3-5-1.1-.6-.4-.9-1.1-.8-1.8l1.1-6.6c.12-.8.6-1.5 1.33-1.86L12 8.4"/><path d="M12 21.5c1.4 0 3.8-.3 5-1.1.6-.4.9-1.1.8-1.8l-1.1-6.6c-.12-.8-.6-1.5-1.33-1.86L12 8.4"/><path d="M12 21.5V8.4"/><path d="M9.6 9.1 11 5.4c.3-.8 1.7-.8 2 0l1.4 3.7"/></svg>';

class OnboardingGuidanceScreen extends StatelessWidget {
  const OnboardingGuidanceScreen({super.key, required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isTablet = size.width > 600;

    return Scaffold(
      backgroundColor: const Color(0xFFF4E9D2),
      body: Container(
        width: size.width,
        height: size.height,
        color: const Color(0xFFF4E9D2),
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isTablet ? size.width * 0.18 : 0,
            ),
            child: Column(
              children: [
                SizedBox(
                  height: 38,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: GestureDetector(
                      onTap: () => Get.back(),
                      child: const Padding(
                        padding: EdgeInsets.only(left: 20),
                        child: Text(
                          '‹',
                          style: TextStyle(
                            fontSize: 26,
                            height: 1,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF4A3826),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _ValueChatBody(isTablet: isTablet),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: isTablet ? 64 : 56,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF763201),
                                Color(0xFFD5821F),
                                Color(0xFF763201),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: ElevatedButton(
                            onPressed: onContinue,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.transparent,
                              disabledBackgroundColor: Colors.transparent,
                              shadowColor: Colors.transparent,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              'Continue  →',
                              style: TextStyle(
                                fontFamily: 'Georgia',
                                fontSize: isTablet ? 18 : 16.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 36),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChatContent {
  const _ChatContent({
    required this.question,
    required this.lead,
    required this.verse,
    required this.reference,
  });

  final String question;
  final String lead;
  final String verse;
  final String reference;
}

const _answers = <String, _ChatContent>{
  'over': _ChatContent(
    question: 'How can I find peace in difficult times?',
    lead:
        "When life feels heavy, you don't have to carry it alone. Bring it to God honestly, and let His promise steady your heart:",
    verse:
        'I am leaving you with a gift—peace of mind and heart. And the peace I give is a gift the world cannot give.',
    reference: 'John 14:27',
  ),
  'doubt': _ChatContent(
    question: 'Is it okay to doubt my faith?',
    lead:
        "Doubt isn't the end of faith. People in Scripture brought their questions straight to God, and He met them there:",
    verse: 'I do believe, but help me overcome my unbelief!',
    reference: 'Mark 9:24',
  ),
  'verse': _ChatContent(
    question: 'Give me a verse for today',
    lead: "Here's a verse to carry with you today:",
    verse: 'Your word is a lamp to guide my feet and a light for my path.',
    reference: 'Psalm 119:105',
  ),
  'pray': _ChatContent(
    question: 'How do I start praying?',
    lead:
        "Prayer can be as simple as talking to a friend. Start with what's on your heart:",
    verse: "Don't worry about anything; instead, pray about everything.",
    reference: 'Philippians 4:6',
  ),
  'far': _ChatContent(
    question: 'How can I feel close to God again?',
    lead:
        'Closeness starts with one small step toward Him. He promises to meet you there:',
    verse: 'Come close to God, and God will come close to you.',
    reference: 'James 4:8',
  ),
};

const _chatOrder = ['over', 'doubt', 'verse', 'pray', 'far'];

const _weighToKey = <String, String>{
  'life feels overwhelming': 'over',
  'doubts about my faith': 'doubt',
  'hard to find verses that speak to me': 'verse',
  'i struggle to pray regularly': 'pray',
  'feeling distant from god': 'far',
};

const _prayers = <String, (String, String)>{
  'family': (
    'My family',
    "Father, wrap my family in your care today. Where there is tension, bring patience; where there is distance, bring us closer. Help us be gentle with each other, and teach us to trust you with what we can't fix. Amen.",
  ),
  'anx': (
    'An anxious night',
    "Lord, my mind won't settle tonight. I place every worry in your hands. Quiet my thoughts, steady my heart, and let your peace be bigger than my fear. Help me rest in you. Amen.",
  ),
  'thanks': (
    'Gratitude',
    'Thank you, God, for this day and the quiet gifts in it: the people who love me, the breath in my lungs, your faithfulness. Help me notice more and thank you more. Amen.',
  ),
  'decide': (
    'A hard decision',
    "God, I need wisdom and I can't see the way yet. Lead me one honest step at a time. Close the doors that aren't yours, and give me courage to walk through the right one. Amen.",
  ),
};

const _praySeed = <String, String>{
  'over': 'anx',
  'far': 'anx',
  'doubt': 'decide',
  'verse': 'thanks',
  'pray': 'thanks',
};

const _prayerOrder = ['family', 'anx', 'thanks', 'decide'];

String _translationCode() {
  final name = BibleInfo.bible_shortName.trim();
  if (name.isEmpty) return '';
  final code =
      name.replaceAll(RegExp(r'\s*bible\s*$', caseSensitive: false), '').trim();
  return code.isEmpty ? name : code;
}

String _firstWeighKey(String? challenge) {
  if (challenge == null || challenge.trim().isEmpty) return 'over';
  final first = challenge.split(', ').first.trim().toLowerCase();
  return _weighToKey[first] ?? 'over';
}

class _ValueChatBody extends StatefulWidget {
  const _ValueChatBody({required this.isTablet});

  final bool isTablet;

  @override
  State<_ValueChatBody> createState() => _ValueChatBodyState();
}

class _ValueChatBodyState extends State<_ValueChatBody> {
  static const Color _gold = Color(0xFFB08B3F);
  static const Color _gold2 = Color(0xFFC9A35A);
  static const Color _goldDeep = Color(0xFF96712E);
  static const Color _line = Color(0xFFE6D8BE);
  static const Color _paper = Color(0xFFFFFDF8);
  static const Color _inkSoft = Color(0xFF6B5A44);

  bool _ready = false;
  bool _prayMode = false;
  _ChatContent _content = _answers['over']!;
  List<String> _chipKeys = const ['doubt', 'verse', 'pray'];
  final List<String> _sentKeys = [];
  final Set<String> _usedChipKeys = {};
  String? _typingKey;
  bool _showTyping = false;
  final ScrollController _chatScroll = ScrollController();
  Timer? _chatTimer;

  String _prayerKey = 'family';
  String _prayerShown = '';
  bool _prayerTyping = false;
  bool _prayerDone = false;
  bool _prayerSaved = false;
  Timer? _wordTimer;

  @override
  void initState() {
    super.initState();
    _loadDemo();
  }

  @override
  void dispose() {
    _chatTimer?.cancel();
    _wordTimer?.cancel();
    _chatScroll.dispose();
    super.dispose();
  }

  Future<void> _loadDemo() async {
    String? intent;
    String? challenge;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('faith_survey_v1');
      if (raw != null && raw.isNotEmpty) {
        final json = jsonDecode(raw);
        if (json is Map) {
          intent = json['purpose'] as String?;
          challenge = json['challenge'] as String?;
        }
      }
    } catch (_) {}
    if (!mounted) return;
    final weigh = _firstWeighKey(challenge);
    if (intent == 'pray') {
      final seed = _praySeed[weigh] ?? 'family';
      setState(() {
        _prayMode = true;
        _ready = true;
        _prayerKey = seed;
      });
      _startPrayer(seed);
      return;
    }
    final others = _chatOrder
        .where((key) => key != weigh)
        .take(3)
        .toList(growable: false);
    setState(() {
      _ready = true;
      _content = _answers[weigh] ?? _answers['over']!;
      _chipKeys = others;
      _sentKeys
        ..clear()
        ..add(weigh);
      _typingKey = weigh;
      _showTyping = true;
    });
    _scheduleAnswer(weigh, delay: const Duration(milliseconds: 450));
  }

  void _scheduleAnswer(String key, {required Duration delay}) {
    _chatTimer?.cancel();
    setState(() {
      _typingKey = key;
      _showTyping = true;
    });
    _chatTimer = Timer(delay, () {
      if (!mounted) return;
      setState(() {
        _typingKey = null;
        _showTyping = false;
      });
      _scrollChat();
    });
  }

  void _scrollChat() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_chatScroll.hasClients) return;
      _chatScroll.animateTo(
        _chatScroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _onChipTap(String key) {
    if (_usedChipKeys.contains(key) || _answers[key] == null) return;
    setState(() {
      _usedChipKeys.add(key);
      _sentKeys.add(key);
      _content = _answers[key]!;
    });
    _scheduleAnswer(key, delay: const Duration(milliseconds: 1100));
    _scrollChat();
  }

  void _startPrayer(String key) {
    final prayer = _prayers[key];
    if (prayer == null) return;
    _wordTimer?.cancel();
    final words = prayer.$2.split(' ');
    setState(() {
      _prayerKey = key;
      _prayerShown = '';
      _prayerTyping = true;
      _prayerDone = false;
      _prayerSaved = false;
    });
    _chatTimer?.cancel();
    _chatTimer = Timer(const Duration(milliseconds: 700), () {
      if (!mounted) return;
      var index = 0;
      setState(() => _prayerTyping = false);
      _wordTimer = Timer.periodic(const Duration(milliseconds: 55), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (index >= words.length) {
          timer.cancel();
          setState(() => _prayerDone = true);
          return;
        }
        setState(() {
          _prayerShown =
              index == 0 ? words[index] : '$_prayerShown ${words[index]}';
        });
        index++;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const SizedBox(height: 120);
    }
    if (_prayMode) return _buildPrayer(context);
    return SingleChildScrollView(
      controller: _chatScroll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(height: widget.isTablet ? 12 : 8),
          Center(child: _buildOrb(_bookSvg)),
          SizedBox(height: widget.isTablet ? 10 : 8),
          Text(
            'Answers from Scripture',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Georgia',
              fontSize: widget.isTablet ? 22 : 21,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF241A0F),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(30, 3, 30, 0),
            child: Text(
              'Ask anything — get calm, Bible-based guidance.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: widget.isTablet ? 14 : 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: _inkSoft,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            child: Column(
              children: [
                for (final key in _sentKeys) ...[
                  _userBubble(_answers[key]!.question),
                  const SizedBox(height: 10),
                  if (_typingKey == key)
                    _typingBubble()
                  else
                    _aiBubble(_answers[key]!),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
          Text(
            'TRY ASKING · TAP TO SEND',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
              color: _goldDeep,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 9, 20, 4),
            child: Column(
              children: [
                for (final key in _chipKeys)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _askChip(key),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrb(String svg) {
    return Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: Alignment(0, -0.3),
          radius: 0.9,
          colors: [Color(0xFF8A4A22), Color(0xFF5A2C11)],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x73C89646),
            blurRadius: 18,
            spreadRadius: 2,
          ),
        ],
      ),
      child: SvgPicture.string(svg, width: 23, height: 23),
    );
  }

  Widget _userBubble(String text) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.8,
            ),
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF1EBDD),
              borderRadius: BorderRadius.circular(16).copyWith(
                bottomRight: const Radius.circular(5),
              ),
            ),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: Color(0xFF3A2E1C),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _aiAvatar() {
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          center: Alignment(0, -0.35),
          radius: 0.9,
          colors: [Color(0xFF8A4A22), Color(0xFF5A2C11)],
        ),
      ),
      child: SvgPicture.string(_bookSvg, width: 15, height: 15),
    );
  }

  Widget _typingBubble() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _aiAvatar(),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.fromARGB(255, 251, 236, 203),
                Color(0xFFF7E2B8),
              ],
            ),
            borderRadius: BorderRadius.circular(16).copyWith(
              bottomLeft: const Radius.circular(5),
            ),
          ),
          child: const _TypingDots(),
        ),
      ],
    );
  }

  Widget _aiBubble(_ChatContent content) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        _aiAvatar(),
        const SizedBox(width: 8),
        Flexible(
          child: Container(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.of(context).size.width * 0.88,
            ),
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                Color.fromARGB(255, 251, 236, 203),
                Color(0xFFF7E2B8),
              ],
              ),
              borderRadius: BorderRadius.circular(16).copyWith(
                bottomLeft: const Radius.circular(5),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  content.lead,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: Color(0xFF4A3A26),
                  ),
                ),
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.only(left: 10),
                  decoration: const BoxDecoration(
                    border: Border(left: BorderSide(color: _gold, width: 2.5)),
                  ),
                  child: Text(
                    '“${content.verse}”',
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.42,
                      fontWeight: FontWeight.w700,
                      fontStyle: FontStyle.italic,
                      color: Color(0xFF3A2E1C),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _referenceLine(content.reference),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _goldDeep,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _askChip(String key) {
    final content = _answers[key];
    if (content == null) return const SizedBox.shrink();
    final used = _usedChipKeys.contains(key);
    return GestureDetector(
      onTap: used ? null : () => _onChipTap(key),
      child: Opacity(
        opacity: used ? 0.5 : 1,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 10, 13, 10),
          decoration: BoxDecoration(
            color: _paper,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: used ? _gold : _line,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  content.question,
                  style: const TextStyle(
                    fontSize: 12.8,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF5A4A30),
                  ),
                ),
              ),
              Text(
                '›',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: _gold2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _referenceLine(String reference) {
    final code = _translationCode();
    if (code.isEmpty) return '— $reference';
    return '— $reference · $code';
  }

  Widget _buildPrayer(BuildContext context) {
    final prayer = _prayers[_prayerKey] ?? _prayers['family']!;
    return SingleChildScrollView(
      child: Column(
        children: [
          SizedBox(height: widget.isTablet ? 20 : 16),
          Center(child: _buildOrb(_praySvg)),
          SizedBox(height: widget.isTablet ? 14 : 12),
          Text(
            'Prayers written with you',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Georgia',
              fontSize: widget.isTablet ? 22 : 21,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF241A0F),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              widget.isTablet ? 48 : 34,
              5,
              widget.isTablet ? 48 : 34,
              0,
            ),
            child: Text(
              "Tell us what's on your heart. Get a prayer in seconds.",
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: widget.isTablet ? 14 : 12.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: _inkSoft,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'WHAT DO YOU WANT TO PRAY ABOUT?',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.9,
              color: _goldDeep,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Column(
              children: [
                for (var i = 0; i < _prayerOrder.length; i += 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Expanded(child: _prayerChip(_prayerOrder[i])),
                        const SizedBox(width: 8),
                        Expanded(
                          child: i + 1 < _prayerOrder.length
                              ? _prayerChip(_prayerOrder[i + 1])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 8),
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 150),
              padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFFFFBF2), Color(0xFFF8EFD6)],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE6D0A0), width: 1.5),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x2696712E),
                    blurRadius: 26,
                    offset: Offset(0, 14),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'YOUR PRAYER · ${prayer.$1.toUpperCase()}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: _goldDeep,
                    ),
                  ),
                  const SizedBox(height: 7),
                  if (_prayerTyping)
                    const _TypingDots()
                  else
                    Text(
                      _prayerShown,
                      style: TextStyle(
                        fontFamily: 'Georgia',
                        fontSize: widget.isTablet ? 15 : 14,
                        height: 1.6,
                        color: const Color(0xFF2E2214),
                      ),
                    ),
                  if (_prayerDone) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 14,
                      children: [
                        _prayerAction(
                          _prayerSaved ? 'Saved ✓' : 'Save',
                          () {
                            setState(() => _prayerSaved = !_prayerSaved);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  _prayerSaved
                                      ? 'Saved to My Prayers'
                                      : 'Removed from My Prayers',
                                ),
                                duration: const Duration(milliseconds: 1600),
                              ),
                            );
                          },
                        ),
                        _prayerAction('Share', () {
                          Share.share(prayer.$2);
                        }),
                        _prayerAction('Pray again', () {
                          _startPrayer(_prayerKey);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('A fresh prayer, just for you'),
                              duration: Duration(milliseconds: 1600),
                            ),
                          );
                        }),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _prayerChip(String key) {
    final label = _prayers[key]?.$1 ?? '';
    final on = _prayerKey == key;
    return GestureDetector(
      onTap: () => _startPrayer(key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? null : _paper,
          gradient: on
              ? const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFFFDF6E6), Color(0xFFF5E9CF)],
                )
              : null,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: on ? const Color(0xFF9A5A2A) : _line,
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: on ? const Color(0xFF5C3A18) : const Color(0xFF4A3A26),
          ),
        ),
      ),
    );
  }

  Widget _prayerAction(String label, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: _goldDeep,
        ),
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (index) {
            final delay = index * 0.2;
            final t = (_controller.value + delay) % 1.0;
            final opacity = t < 0.3 ? 0.25 + (t / 0.3) * 0.75 : 0.25;
            return Padding(
              padding: EdgeInsets.only(left: index == 0 ? 0 : 2, right: 2),
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: const Color(0xFFB9975A).withOpacity(opacity),
                  shape: BoxShape.circle,
                ),
              ),
            );
          }),
        );
      },
    );
  }
}
