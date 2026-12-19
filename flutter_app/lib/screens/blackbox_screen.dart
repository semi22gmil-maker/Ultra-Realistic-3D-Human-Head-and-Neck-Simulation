import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class BlackboxScreen extends StatefulWidget {
  const BlackboxScreen({super.key, required this.host});
  final String host;
  @override
  State<BlackboxScreen> createState() => _BlackboxScreenState();
}

class _BlackboxScreenState extends State<BlackboxScreen> {
  List<dynamic> _events = [];
  String _filter = '';
  String? _error;
  bool _busy = false;
  Uri get _base => Uri(scheme: 'http', host: widget.host);

  @override
  void initState() { super.initState(); _syncTime(); _load(); }
  Future<void> _syncTime() async {
    try { await http.post(_base.replace(path: '/api/blackbox/time', queryParameters: {'epoch_ms': DateTime.now().millisecondsSinceEpoch.toString()})); } catch (_) {}
  }
  Future<void> _load() async {
    setState(() { _busy = true; _error = null; });
    try {
      final uri = _base.replace(path: '/api/blackbox', queryParameters: _filter.isEmpty ? null : {'type': _filter});
      final r = await http.get(uri).timeout(const Duration(seconds: 5));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      final parsed = jsonDecode(r.body) as List<dynamic>;
      if (mounted) setState(() => _events = parsed.reversed.toList());
    } catch (e) { if (mounted) setState(() => _error = 'تعذر الاتصال بـ ESP32: $e'); }
    if (mounted) setState(() => _busy = false);
  }
  Future<void> _export() async {
    try {
      final r = await http.get(_base.replace(path: '/api/blackbox/download', queryParameters: {'format': 'jsonl'}));
      if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      await Clipboard.setData(ClipboardData(text: r.body));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('نُسخ سجل JSONL إلى الحافظة للتصدير')));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل التصدير: $e'))); }
  }
  Future<void> _clear() async {
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('مسح الصندوق الأسود؟'), content: const Text('صدّر السجل قبل المسح إذا كنت تحتاجه.'), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('مسح'))]));
    if (ok != true) return;
    try { await http.post(_base.replace(path: '/api/blackbox/clear')); await _load(); } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('فشل المسح: $e'))); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('الصندوق الأسود')), body: Column(children: [
    Padding(padding: const EdgeInsets.all(12), child: Wrap(spacing: 8, runSpacing: 8, children: [DropdownButton<String>(value: _filter, items: [const DropdownMenuItem(value: '', child: Text('كل الأنواع')), ...['motion','safety','auth','alert','system'].map((x) => DropdownMenuItem(value: x, child: Text(x)))], onChanged: (v) { setState(() => _filter = v ?? ''); _load(); }), OutlinedButton.icon(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), label: const Text('تحديث')), OutlinedButton.icon(onPressed: _export, icon: const Icon(Icons.download), label: const Text('تصدير JSONL')), OutlinedButton.icon(onPressed: _clear, icon: const Icon(Icons.delete_outline), label: const Text('مسح'))])),
    if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.orange))),
    Expanded(child: _busy && _events.isEmpty ? const Center(child: CircularProgressIndicator()) : ListView.builder(itemCount: _events.length, itemBuilder: (context, i) { final e = _events[i] as Map<String, dynamic>; final ts = e['timestamp_ms']; final time = ts is num ? DateTime.fromMillisecondsSinceEpoch(ts.toInt()).toLocal().toString() : 'millis ${e['millis']}'; return ListTile(leading: Icon(e['state'] == 'blocked' ? Icons.block : Icons.receipt_long), title: Text('${e['type']} · ${e['state']}'), subtitle: Text('$time\n${e['source']}: ${e['details']}\nاتجاه ${e['command']} · PWM ${e['left_pwm']}/${e['right_pwm']} · pitch ${e['pitch'] ?? '—'} / roll ${e['roll'] ?? '—'} · location ${e['location_source'] ?? 'none'}'), isThreeLine: true); })),
    const Padding(padding: EdgeInsets.all(8), child: Text('قراءات الحساسات غير المتاحة تبقى null؛ لا يتم افتراض GPS أو بيانات IMU.')),
  ]));
}
