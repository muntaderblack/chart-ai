import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'models.dart';

void main() => runApp(const ChartAiApp());

class ChartAiApp extends StatelessWidget {
  const ChartAiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'محلل الشارت',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF2E7D6B),
      ),
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const HomeScreen(),
    );
  }
}

const _timeframes = ['', 'M1', 'M5', 'M15', 'M30', 'H1', 'H4', 'D1'];

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _picker = ImagePicker();
  final _symbol = TextEditingController();
  final _balance = TextEditingController();
  final _risk = TextEditingController(text: '1');
  Settings _settings = Settings('', '');
  File? _image;
  String _tf = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Settings.load().then((s) {
      if (!mounted) return;
      setState(() => _settings = s);
      if (s.serverUrl.isEmpty) _openSettings();
    });
  }

  Future<void> _pick(ImageSource src) async {
    final x = await _picker.pickImage(source: src, maxWidth: 1800, imageQuality: 85);
    if (x != null) setState(() => _image = File(x.path));
  }

  Future<void> _analyze() async {
    if (_image == null) return;
    setState(() => _busy = true);
    try {
      final a = await ChartApi(_settings).analyze(
        _image!,
        symbol: _symbol.text.trim(),
        timeframe: _tf,
        balance: double.tryParse(_balance.text.trim()),
        riskPercent: double.tryParse(_risk.text.trim()),
      );
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => ResultScreen(a: a)));
    } on ApiException catch (e) {
      _toast(e.message);
    } catch (e) {
      _toast('صار خطأ غير متوقع: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _openSettings() async {
    final url = TextEditingController(text: _settings.serverUrl);
    final tok = TextEditingController(text: _settings.token);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إعدادات الخادم'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: url,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'رابط الخادم', hintText: 'https://example.com'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: tok,
            obscureText: true,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'الرمز السري (APP_TOKEN)'),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: () async {
              final s = Settings(url.text, tok.text);
              await s.save();
              if (!mounted) return;
              setState(() => _settings = s);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('محلل الشارت'),
        actions: [IconButton(icon: const Icon(Icons.settings), onPressed: _openSettings)],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AspectRatio(
          aspectRatio: 4 / 3,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white24),
              borderRadius: BorderRadius.circular(12),
            ),
            clipBehavior: Clip.antiAlias,
            child: _image == null
                ? const Center(child: Text('صوّر الشارت أو اختر صورة', style: TextStyle(color: Colors.white54)))
                : Image.file(_image!, fit: BoxFit.contain),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: _busy ? null : () => _pick(ImageSource.camera),
              icon: const Icon(Icons.photo_camera),
              label: const Text('الكاميرا'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _busy ? null : () => _pick(ImageSource.gallery),
              icon: const Icon(Icons.photo_library),
              label: const Text('المعرض'),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _symbol,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                labelText: 'الرمز (اختياري)', hintText: 'XAUUSD', border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _tf,
              decoration: const InputDecoration(labelText: 'الفريم', border: OutlineInputBorder()),
              items: _timeframes
                  .map((t) => DropdownMenuItem(value: t, child: Text(t.isEmpty ? 'تلقائي' : t)))
                  .toList(),
              onChanged: (v) => setState(() => _tf = v ?? ''),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _balance,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'رصيدك \$ (اختياري)', border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _risk,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'المخاطرة %', border: OutlineInputBorder()),
            ),
          ),
        ]),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: (_image == null || _busy) ? null : _analyze,
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          child: _busy
              ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('حلّل الشارت', style: TextStyle(fontSize: 18)),
        ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Center(child: Text('التحليل ياخذ 15-60 ثانية...', style: TextStyle(color: Colors.white54))),
          ),
        const SizedBox(height: 16),
        const Text(
          'تنبيه: هذا تحليل آلي للمساعدة فقط وليس نصيحة مالية، وما أكو ضمان ربح. جرّب على حساب Demo أول.',
          style: TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- result

class ResultScreen extends StatelessWidget {
  final Analysis a;
  const ResultScreen({super.key, required this.a});

  Color get _biasColor =>
      a.bias == 'BUY' ? Colors.green : (a.bias == 'SELL' ? Colors.red : Colors.orange);

  String get _biasText =>
      a.bias == 'BUY' ? 'شراء BUY' : (a.bias == 'SELL' ? 'بيع SELL' : 'انتظار WAIT');

  String get _styleText {
    switch (a.tradeStyle) {
      case 'scalp':
        return 'سكالبنج (دقائق)';
      case 'intraday':
        return 'يومي (ساعات)';
      case 'swing':
        return 'سوينج (أيام)';
      default:
        return '-';
    }
  }

  String _p(double? v) => v == null ? '-' : v.toString();

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text(k, style: const TextStyle(color: Colors.white60)),
          Flexible(child: Text(v, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w600))),
        ]),
      );

  Widget _section(String title, List<String> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 6),
          ...items.map((e) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $e'))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWait = a.bias == 'WAIT';
    return Scaffold(
      appBar: AppBar(title: Text('${a.symbol}  ${a.timeframe}', textDirection: TextDirection.ltr)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          color: _biasColor.withValues(alpha: 0.18),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Text(_biasText, style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: _biasColor)),
              const SizedBox(height: 6),
              Text('جودة الإعداد: ${a.confidence.toStringAsFixed(0)}% (تقدير، مو نسبة ربح)'),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: (a.confidence / 100).clamp(0.0, 1.0), color: _biasColor),
            ]),
          ),
        ),
        if (!isWait)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(children: [
                _row('نوع الصفقة', _styleText),
                _row('الدخول', '${a.entryType} @ ${_p(a.entryPrice)}'),
                _row('وقف الخسارة', _p(a.stopLoss)),
                for (var i = 0; i < a.takeProfits.length; i++)
                  _row('هدف ${i + 1}', _p(a.takeProfits[i])),
                _row('الربح/الخسارة', a.riskReward == null ? '-' : '1 : ${a.riskReward}'),
                _row('مدة الاحتفاظ', a.holdDuration.isEmpty ? '-' : a.holdDuration),
              ]),
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(children: [
              _row('حالة السوق', a.regime),
              _row('الدعم', a.support.isEmpty ? '-' : a.support.join(' / ')),
              _row('المقاومة', a.resistance.isEmpty ? '-' : a.resistance.join(' / ')),
            ]),
          ),
        ),
        _section('الأنماط', a.patterns),
        _section('سبب القرار', a.reasoning),
        if (a.newsImpact.isNotEmpty) _section('تأثير الأخبار', [a.newsImpact]),
        if (a.invalidation.isNotEmpty) _section('متى تنلغي الفكرة', [a.invalidation]),
        _section('تحذيرات', a.warnings),
        _section('عناوين الأخبار المستخدمة', a.news.map((n) => '[${n.source}] ${n.title}').toList()),
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text(
            'هذا تحليل آلي وليس نصيحة مالية. تأكد من الأسعار بنفسك قبل أي صفقة، والتزم بإدارة المخاطر.',
            style: TextStyle(color: Colors.white38, fontSize: 12),
          ),
        ),
      ]),
    );
  }
}
