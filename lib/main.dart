import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

const backendUrl = String.fromEnvironment('BACKEND_URL');

const labels = {
  'brand_name': 'برانڈ کا نام',
  'generic_salt': 'سالٹ',
  'strength': 'طاقت',
  'form': 'دوا کی قسم',
  'manufacturer': 'بنانے والی کمپنی',
  'marketed_by': 'مارکیٹ کرنے والی کمپنی',
  'batch_no': 'بیچ نمبر',
  'reg_no': 'رجسٹریشن نمبر',
  'mrp_pkr': 'پرچون قیمت (روپے)',
  'pack_qty': 'گولیوں یا کیپسول کی تعداد',
};

const prompt = '''
Image 1 is a Pakistani prescription. Image 2 is a medicine box or strip.
Read each image independently. Never copy or infer a value from one image into the other.
Never infer salt, strength or company from a brand name. Unreadable or unwritten = "".
Return only JSON:
{"rx_clear":bool,"box_clear":bool,"rx":[ITEM],"box":ITEM}
rx has one ITEM per prescribed medicine.
ITEM = {"brand_name":"","generic_salt":"","strength":"","form":"","manufacturer":"","marketed_by":"","batch_no":"","reg_no":"","mrp_pkr":"","pack_qty":""}
brand_name excludes strength. Combination salts and strengths are joined with "+" in matching order.
form is one of tablet, capsule, syrup, injection, drops, cream, inhaler, other, plus SR or XR if written.
pack_qty counts tablets or capsules only, otherwise "0".
Clear is false if blur, glare or cropping makes any key text doubtful.
''';

String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9+./%\u0600-\u06FF]'), '');

String composition(Map<String, String> m) {
  final salts = m['generic_salt']!.split(RegExp(r'[+&,]')).map(norm).toList();
  final strengths = m['strength']!.replaceAll(RegExp(r'(?<=\d),(?=\d{3})'), '').split('+').map(norm).toList();
  if (salts.length != strengths.length) return '${salts.join('+')}|${strengths.join('+')}';
  return (List.generate(salts.length, (i) => '${salts[i]}:${strengths[i]}')..sort()).join('|');
}

Set<String> companies(Map<String, String> m) => {
      for (final k in ['manufacturer', 'marketed_by'])
        norm(m[k]!.toLowerCase().replaceAll(RegExp(r'\b(pharmaceuticals?|pharma|private|pvt|limited|ltd|laboratories|labs|pakistan)\b'), ''))
    }..remove('');

String companyText(Map<String, String> m) {
  final c = {m['manufacturer']!, m['marketed_by']!}..remove('');
  return c.isEmpty ? 'نامعلوم' : c.join('، ');
}

(int, String) compare(Map<String, String> rx, Map<String, String> box, bool clear) {
  const bad = 'سر، یہ دوائی آپ کی پرچی سے میچ نہیں کر رہی ہے، یا تصویر صاف نہیں پڑھی گئی۔ آپ بس ایک بار ڈاکٹر کو دکھا لیں۔';
  const generic = 'سر، پرچی پر کمپنی کا نام نہیں لکھا، صرف فارمولا لکھا ہے۔';
  final genericOnly = norm(rx['generic_salt']!).isNotEmpty && norm(rx['brand_name']!).isEmpty && companies(rx).isEmpty;
  final f1 = norm(rx['form']!), f2 = norm(box['form']!);
  if (!clear ||
      [rx, box].any((m) => norm(m['generic_salt']!).isEmpty || norm(m['strength']!).isEmpty) ||
      composition(rx) != composition(box) ||
      (f1.isNotEmpty && f2.isNotEmpty && f1 != f2)) {
    return (2, genericOnly ? '$bad $generic' : bad);
  }
  if (genericOnly) return (1, generic);
  final brand = norm(rx['brand_name']!).isNotEmpty && norm(rx['brand_name']!) == norm(box['brand_name']!);
  final sameCompany = companies(rx).intersection(companies(box)).isNotEmpty;
  if (brand && sameCompany) {
    return (0, 'سر، یہ دوائی، کمپنی اور طاقت آپ کی پرچی سے میچ کر رہی ہے۔ تسلی کے لیے ایک بار فارماسسٹ سے بھی پوچھ لیں۔');
  }
  const start = 'سر، دوائی کا فارمولا وہی لگ رہا ہے، لیکن';
  const end = 'آپ بس ایک بار ڈاکٹر کو دکھا لیں۔';
  if (companies(rx).isEmpty || companies(box).isEmpty) return (1, '$start کمپنی کی تصدیق نہیں ہو سکی۔ $end');
  if (sameCompany) return (1, '$start برانڈ کا نام مختلف ہے۔ $end');
  return (1, '$start کمپنی مختلف ہے۔ پرچی پر ${companyText(rx)} ہے اور ڈبے پر ${companyText(box)} ہے۔ $end');
}

double number(String s) => double.tryParse(RegExp(r'\d+(\.\d+)?').stringMatch(s.replaceAll(',', '')) ?? '') ?? 0;

String priceText(Map<String, String> box, String shop) {
  final mrp = number(box['mrp_pkr']!);
  if (mrp <= 0) return 'ڈبے پر قیمت واضح نہیں۔';
  final qty = number(box['pack_qty']!);
  String r(double v) => '${v.toStringAsFixed(2)} روپے';
  return [
    'ریٹیلر کا پندرہ فیصد مارجن ${r(mrp * .15)}۔',
    'ٹریڈ قیمت ${r(mrp * .85)}۔',
    if (qty > 0) 'فی گولی قیمت ${r(mrp / qty)}۔',
    if (number(shop) > mrp) 'آپ کی لکھی ہوئی قیمت، ڈبے پر چھپی قیمت سے ${r(number(shop) - mrp)} زیادہ ہے۔ ایک بار دوبارہ چیک کر لیں۔',
  ].join('\n');
}

String rupees(double v) => v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2);

Future<String> livePrice(Map<String, String> box) async {
  final mrp = number(box['mrp_pkr']!);
  if (mrp <= 0) return '';
  try {
    final res = await http
        .post(Uri.parse(backendUrl).resolve('price-check'),
            headers: {'Content-Type': 'application/json', 'Cache-Control': 'no-cache, no-store'},
            body: jsonEncode({'reg_no': box['reg_no'], 'brand_name': box['brand_name'], 'pack_size': box['pack_qty']}))
        .timeout(const Duration(seconds: 8));
    if (res.statusCode == 200) {
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      final official = number('${j['official_price_pkr'] ?? ''}');
      final from = '${j['effective_from'] ?? ''}'.trim();
      if (j['found'] == true && official > 0 && from.isNotEmpty) {
        return mrp < official
            ? 'سر، اس ڈبے پر پرانا پرنٹ ریٹ ${rupees(mrp)} روپے چھپا ہے، اس لیے اسی پرانے پرنٹ ریٹ کا اطلاق ہوگا۔ DRAP کے تازہ ریکارڈ میں نئی قیمت ${rupees(official)} روپے ہے جو $from سے لاگو ہے۔'
            : 'سر، ڈبے پر چھپا پرنٹ ریٹ ${rupees(mrp)} روپے ہے۔ DRAP کے تازہ ریکارڈ کے مطابق قیمت ${rupees(official)} روپے ہے جو $from سے لاگو ہے۔';
      }
    }
  } catch (_) {}
  return 'سر، اس وقت سرکاری پورٹل سے تازہ ریٹ چیک نہیں ہو سکا، ڈبے پر چھپا پرنٹ ریٹ ${rupees(mrp)} روپے ہے۔';
}

void main() => runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF00695C)),
      builder: (_, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
      home: const Home(),
    ));

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final tts = FlutterTts();
  final shop = TextEditingController();
  final images = <XFile?>[null, null];
  List<Map<String, String>> rxItems = [];
  Map<String, String>? rx, box;
  (int, String)? result;
  String price = '', error = '';
  bool busy = false, clear = false, confirmed = false;
  int version = 0, request = 0;

  @override
  void initState() {
    super.initState();
    final seen = File('${Directory.systemTemp.path}/disclaimer_seen');
    if (seen.existsSync()) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => showDialog(
          context: context,
          barrierDismissible: false,
          builder: (c) => PopScope(
            canPop: false,
            child: AlertDialog(
              content: const Text('یہ ایپ صرف AI سے تحریر پڑھ کر موازنہ کرتی ہے، اس سے غلطی ہو سکتی ہے اور اس کا کسی سرکاری ادارے سے تعلق نہیں۔ دوائی لینے یا بدلنے سے پہلے ڈاکٹر یا فارماسسٹ سے تصدیق کر لیں۔'),
              actions: [
                FilledButton(
                  onPressed: () {
                    seen.writeAsStringSync('1');
                    Navigator.pop(c);
                  },
                  child: const Text('ٹھیک ہے'),
                ),
              ],
            ),
          ),
        ));
  }

  @override
  void dispose() {
    tts.stop();
    shop.dispose();
    super.dispose();
  }

  Future<void> speak(String text, {bool append = false}) async {
    try {
      if (!append) await tts.stop();
      await tts.setQueueMode(append ? 1 : 0);
      if (await tts.isLanguageAvailable('ur-PK') != true) {
        if (mounted) setState(() => error = 'فون میں اردو آواز موجود نہیں۔ ٹیکسٹ ٹو اسپیچ سیٹنگ میں اردو ڈاؤن لوڈ کریں۔');
        return;
      }
      await tts.setLanguage('ur-PK');
      await tts.setSpeechRate(0.45);
      await tts.speak(text);
    } catch (_) {
      if (mounted) setState(() => error = 'آواز نہیں چل سکی۔');
    }
  }

  Future<void> pick(int i, ImageSource source) async {
    try {
      final file = await ImagePicker().pickImage(source: source, maxWidth: 2000, imageQuality: 90);
      if (file == null) return;
      await tts.stop();
      request++;
      setState(() {
        images[i] = file;
        rx = box = null;
        result = null;
        error = '';
        shop.clear();
      });
    } catch (_) {
      setState(() => error = 'تصویر نہیں لی جا سکی۔');
    }
  }

  Map<String, String> item(dynamic j) => {for (final k in labels.keys) k: '${(j as Map)[k] ?? ''}'.trim()};

  Future<void> analyze() async {
    request++;
    setState(() {
      busy = true;
      error = '';
      rx = box = null;
      result = null;
    });
    try {
      final parts = <Map<String, dynamic>>[
        {'text': prompt}
      ];
      for (final f in images) {
        parts.add({
          'inline_data': {'mime_type': f!.mimeType ?? (f.path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg'), 'data': base64Encode(await f.readAsBytes())}
        });
      }
      final res = await http
          .post(Uri.parse(backendUrl),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'contents': [
                  {'role': 'user', 'parts': parts}
                ],
                'generationConfig': {'temperature': 0, 'responseMimeType': 'application/json'}
              }))
          .timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) throw Exception();
      final out = jsonDecode(utf8.decode(res.bodyBytes))['candidates'][0]['content']['parts'] as List;
      final j = jsonDecode(out.map((p) => p['text'] ?? '').join());
      rxItems = (j['rx'] as List).map(item).toList();
      final b = item(j['box']);
      if (rxItems.isEmpty) rxItems = [item({})];
      int score(Map<String, String> m) =>
          (composition(m) == composition(b) ? 2 : 0) + (norm(m['brand_name']!) == norm(b['brand_name']!) ? 1 : 0);
      if (!mounted) return;
      box = b;
      rx = rxItems.reduce((a, c) => score(c) > score(a) ? c : a);
      clear = j['rx_clear'] == true && j['box_clear'] == true;
      version++;
      evaluate(false);
    } catch (_) {
      if (!mounted) return;
      const m = 'جانچ نہیں ہو سکی۔ انٹرنیٹ چیک کریں اور دوبارہ کوشش کریں۔ آپ بس ایک بار ڈاکٹر کو دکھا لیں۔';
      error = m;
      speak(m);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> evaluate(bool byUser) async {
    final id = ++request;
    final current = Map<String, String>.of(box!);
    final breakdown = priceText(current, shop.text);
    setState(() {
      confirmed = byUser;
      result = compare(rx!, current, clear);
      price = breakdown;
    });
    final lead = byUser ? '' : 'ابتدائی نتیجہ، معلومات خود چیک کریں۔';
    await speak('$lead ${result!.$2}');
    final live = await livePrice(current);
    if (!mounted || id != request) return;
    final text = live.isEmpty ? breakdown : '$live\n$breakdown';
    setState(() => price = text);
    await speak(text, append: true);
  }

  void edited() {
    tts.stop();
    request++;
    if (result != null) setState(() => result = null);
  }

  Widget photo(int i, String title) => Card(
        child: Column(children: [
          ListTile(title: Text(title)),
          if (images[i] != null) Image.file(File(images[i]!.path), height: 160),
          OverflowBar(children: [
            TextButton.icon(onPressed: busy ? null : () => pick(i, ImageSource.camera), icon: const Icon(Icons.camera_alt), label: const Text('کیمرہ')),
            TextButton.icon(onPressed: busy ? null : () => pick(i, ImageSource.gallery), icon: const Icon(Icons.photo), label: const Text('گیلری')),
          ]),
        ]),
      );

  List<Widget> fields(String title, String id, Map<String, String> m) => [
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        for (final e in labels.entries)
          TextFormField(
            key: ValueKey('$id-$version-${e.key}'),
            initialValue: m[e.key],
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: e.value),
            onChanged: (v) {
              m[e.key] = v.trim();
              edited();
            },
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final r = result;
    return Scaffold(
      appBar: AppBar(title: const Text('دوا کی جانچ')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          photo(0, '۱۔ ڈاکٹر کی پرچی'),
          photo(1, '۲۔ دوا کا ڈبہ یا پتا'),
          FilledButton(
            onPressed: busy || images.contains(null) || backendUrl.isEmpty ? null : analyze,
            child: const Text('جانچ کریں'),
          ),
          if (backendUrl.isEmpty) const Text('سرور کا پتا سیٹ نہیں ہے۔'),
          if (busy) const LinearProgressIndicator(),
          if (error.isNotEmpty) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (r != null)
            Card(
              color: [Colors.green, Colors.amber, Colors.red][r.$1].shade100,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '${confirmed ? '' : 'ابتدائی نتیجہ (ابھی تصدیق نہیں)\n'}${r.$2}\n\n$price',
                  style: const TextStyle(fontSize: 18, color: Colors.black),
                ),
              ),
            ),
          if (r != null) TextButton.icon(onPressed: () => evaluate(confirmed), icon: const Icon(Icons.volume_up), label: const Text('دوبارہ سنیں')),
          if (rx != null && box != null) ...[
            const Text('ہر لفظ کو اصل پرچی اور ڈبے سے ملائیں۔ یہ ایپ سو فیصد ضمانت نہیں دیتی۔'),
            if (rxItems.length > 1)
              DropdownButton<Map<String, String>>(
                isExpanded: true,
                value: rx,
                items: [for (final m in rxItems) DropdownMenuItem(value: m, child: Text('${m['brand_name']} ${m['generic_salt']} ${m['strength']}'))],
                onChanged: (m) {
                  tts.stop();
                  request++;
                  setState(() {
                    rx = m;
                    result = null;
                    version++;
                  });
                },
              ),
            ...fields('پرچی', 'rx', rx!),
            ...fields('ڈبہ', 'box', box!),
            TextField(
              controller: shop,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'دکان دار کی پورے پیک کی قیمت (روپے)'),
              onChanged: (_) => edited(),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => evaluate(true), child: const Text('میں نے معلومات چیک کر لیں، نتیجہ سنائیں')),
          ],
        ]),
      ),
    );
  }
}
