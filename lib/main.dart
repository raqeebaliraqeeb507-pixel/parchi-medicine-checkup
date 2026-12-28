import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'checkup_voice_record.dart';
import 'home_ui_theme.dart';
import 'rate_only_checker.dart';

const String backendUrl = String.fromEnvironment('BACKEND_URL');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MedCheckApp());
}

class MedCheckApp extends StatelessWidget {
  const MedCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'دوا کی جانچ',
      theme: HomeUiTheme.buildTheme(),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final ImagePicker _picker = ImagePicker();
  final CheckupVoiceRecord _voiceRecord = CheckupVoiceRecord();
  final RateOnlyChecker _rateChecker = RateOnlyChecker();

  final TextEditingController _draftTitleCtrl = TextEditingController();
  final TextEditingController _rateMedCtrl = TextEditingController();
  final TextEditingController _printedMrpCtrl = TextEditingController();
  final TextEditingController _totalTabsCtrl = TextEditingController(text: '10');
  final TextEditingController _boughtTabsCtrl = TextEditingController();

  final List<File?> _images = [null, null];
  CheckupMode _mode = CheckupMode.twoPhotosCompare;
  bool _busy = false;
  String _statusText = '';
  List<File> _drafts = [];

  @override
  void initState() {
    super.initState();
    _refreshDrafts();
  }

  @override
  void dispose() {
    _draftTitleCtrl.dispose();
    _rateMedCtrl.dispose();
    _printedMrpCtrl.dispose();
    _totalTabsCtrl.dispose();
    _boughtTabsCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshDrafts() async {
    final List<File> list = await _voiceRecord.listSavedDrafts();
    if (mounted) {
      setState(() => _drafts = list);
    }
  }

  Future<void> _pickImage(int index, ImageSource source) async {
    final XFile? picked = await _picker.pickImage(
      source: source,
      imageQuality: 85,
    );
    if (picked != null && mounted) {
      setState(() => _images[index] = File(picked.path));
    }
  }

  List<String> _toStringList(dynamic value) {
    if (value is List) {
      return value.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    return [];
  }

  Future<void> _runCheckup() async {
    if (_images[0] == null) return;
    if (_mode == CheckupMode.twoPhotosCompare && _images[1] == null) return;
    if (backendUrl.isEmpty) {
      setState(() => _statusText = 'سرور کا پتا (BACKEND_URL) سیٹ نہیں ہے۔');
      return;
    }

    setState(() {
      _busy = true;
      _statusText = 'جانچ جاری ہے، براہِ کرم انتظار کریں...';
    });

    try {
      final Map<String, dynamic> payload = {
        'mode': _mode.name,
        'prescriptionImageBase64':
            base64Encode(await _images[0]!.readAsBytes()),
        if (_mode == CheckupMode.twoPhotosCompare && _images[1] != null)
          'medicinesImageBase64':
              base64Encode(await _images[1]!.readAsBytes()),
      };

      final http.Response res = await http.post(
        Uri.parse(backendUrl),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('سرور کی خرابی: ${res.statusCode}');
      }

      final Map<String, dynamic> data =
          jsonDecode(res.body) as Map<String, dynamic>;
      final String clarity = (data['clarityLevelUrdu'] ?? 'نیم واضح').toString();
      final String title = _draftTitleCtrl.text.trim();

      if (_mode == CheckupMode.twoPhotosCompare) {
        await _voiceRecord.compareTwoSeparatePhotos(
          draftTitle: title,
          matchedMedicinesUrdu: _toStringList(data['matchedUrdu']),
          mismatchedMedicinesUrdu: _toStringList(data['mismatchedUrdu']),
          matchedMedicinesEnglish: _toStringList(data['matchedEnglish']),
          mismatchedMedicinesEnglish: _toStringList(data['mismatchedEnglish']),
          clarityLevelUrdu: clarity,
        );
      } else {
        await _voiceRecord.saveSeparateDraftAndSpeak(
          mode: _mode,
          draftTitle: title,
          urduDetails:
              (data['urduDetails'] ?? 'تفصیل واضح نہیں ہو سکی، فارماسسٹ سے تصدیق کریں۔')
                  .toString(),
          englishDetails:
              (data['englishDetails'] ?? 'Details unclear; confirm with a pharmacist.')
                  .toString(),
          clarityLevelUrdu: clarity,
        );
      }

      await _refreshDrafts();
      if (mounted) {
        setState(() {
          _statusText = 'نتیجہ اردو آواز میں سنایا جا رہا ہے اور نیچے ڈرافٹس میں محفوظ ہو گیا ہے۔';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _statusText = 'جانچ مکمل نہیں ہو سکی: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _runRateOnly() async {
    final String medName = _rateMedCtrl.text.trim().isEmpty
        ? 'دوا'
        : _rateMedCtrl.text.trim();
    final double? printedMrp = double.tryParse(_printedMrpCtrl.text.trim());
    final int totalTabs = int.tryParse(_totalTabsCtrl.text.trim()) ?? 1;
    final int? boughtTabs = int.tryParse(_boughtTabsCtrl.text.trim());

    if (printedMrp == null || printedMrp <= 0) {
      setState(() => _statusText = 'براہِ کرم ڈبی پر چھپا درست پرنٹ ریٹ درج کریں۔');
      return;
    }

    setState(() => _busy = true);
    double? serverBoxMrp;
    try {
      if (backendUrl.isNotEmpty) {
        final http.Response res = await http.post(
          Uri.parse(backendUrl).resolve('price-check'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'medicineName': medName,
            'totalTabletsInBox': totalTabs,
          }),
        );
        if (res.statusCode >= 200 && res.statusCode < 300) {
          final Map<String, dynamic> data =
              jsonDecode(res.body) as Map<String, dynamic>;
          final dynamic raw = data['officialServerBoxMrp'];
          if (raw is num) serverBoxMrp = raw.toDouble();
        }
      }

      await _rateChecker.checkAndSpeakRateOnly(
        draftTitle: _draftTitleCtrl.text.trim().isEmpty
            ? medName
            : _draftTitleCtrl.text.trim(),
        medicineName: medName,
        packPrintedMrp: printedMrp,
        totalTabletsInBox: totalTabs,
        officialServerBoxMrp: serverBoxMrp,
        tabletsBought: boughtTabs,
      );
      await _refreshDrafts();
      if (mounted) {
        setState(() {
          _statusText = 'ریٹ کا حساب اردو آواز میں سنایا جا رہا ہے اور ڈرافٹ محفوظ ہو گیا ہے۔';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Widget _photoCard(int index, String title) {
    final File? file = _images[index];
    return Card(
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (file != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.file(file, height: 165, fit: BoxFit.cover),
              )
            else
              Container(
                height: 100,
                decoration: BoxDecoration(
                  color: HomeUiTheme.softMint,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const Text('ابھی تصویر منتخب نہیں ہوئی'),
              ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                TextButton.icon(
                  onPressed: _busy ? null : () => _pickImage(index, ImageSource.camera),
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('کیمرہ'),
                ),
                TextButton.icon(
                  onPressed: _busy ? null : () => _pickImage(index, ImageSource.gallery),
                  icon: const Icon(Icons.photo),
                  label: const Text('گیلری'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool needsSecond = _mode == CheckupMode.twoPhotosCompare;
    final bool canRun = !_busy &&
        _images[0] != null &&
        (!needsSecond || _images[1] != null) &&
        backendUrl.isNotEmpty;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeUiTheme.buildHeader(hasSecondImage: _images[1] != null),
              const SizedBox(height: 12),
              TextField(
                controller: _draftTitleCtrl,
                decoration: const InputDecoration(

labelText: 'ڈرافٹ کا نام (مثلاً والد کی پرچی)',
border: OutlineInputBorder(),
),
),
const SizedBox(height: 10),
SegmentedButton<CheckupMode>(
segments: const [
ButtonSegment(
value: CheckupMode.prescriptionOnly,
label: Text('صرف پرچی'),
),
ButtonSegment(
value: CheckupMode.singlePhotoAll,
label: Text('ایک تصویر میں سب'),
),
ButtonSegment(
value: CheckupMode.twoPhotosCompare,
label: Text('دو تصویریں'),
),
],
selected: {_mode},
onSelectionChanged: (s) => setState(() => _mode = s.first),
),
const SizedBox(height: 10),
_photoCard(
0,
_mode == CheckupMode.singlePhotoAll
? '۱۔ پرچی اور تمام دوائیاں ایک ہی تصویر میں'
: '۱۔ ڈاکٹر کی پرچی',
),
if (needsSecond) _photoCard(1, '۲۔ نیچے رکھی دوائیوں کی تصویر'),
const SizedBox(height: 10),
FilledButton(
onPressed: canRun ? _runCheckup : null,
child: const Text('جانچ کریں اور اردو میں سنیں'),
),
if (backendUrl.isEmpty)
const Padding(
padding: EdgeInsets.only(top: 6),
child: Text('سرور کا پتا (BACKEND_URL) سیٹ نہیں ہے۔'),
),
if (_busy) const LinearProgressIndicator(),
if (_statusText.isNotEmpty)
Padding(
padding: const EdgeInsets.symmetric(vertical: 8),
child: Text(_statusText),
),
const Divider(height: 28),
const Text(
'صرف ریٹ چیک (ڈبی کے پرنٹ ریٹ کے حساب سے)',
style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
),
const SizedBox(height: 8),
TextField(
controller: _rateMedCtrl,
decoration: const InputDecoration(
labelText: 'دوا کا نام',
border: OutlineInputBorder(),
),
),
const SizedBox(height: 8),
Row(
children: [
Expanded(
child: TextField(
controller: _printedMrpCtrl,
keyboardType: TextInputType.number,
decoration: const InputDecoration(
labelText: 'ڈبی پر پرنٹ ریٹ (روپے)',
border: OutlineInputBorder(),
),
),
),
const SizedBox(width: 8),
Expanded(
child: TextField(
controller: _totalTabsCtrl,
keyboardType: TextInputType.number,
decoration: const InputDecoration(
labelText: 'ڈبی میں کل گولیاں',
border: OutlineInputBorder(),
),
),
),
],
),
const SizedBox(height: 8),
TextField(
controller: _boughtTabsCtrl,
keyboardType: TextInputType.number,
decoration: const InputDecoration(
labelText: 'لی گئی گولیاں (اختیاری)',
border: OutlineInputBorder(),
),
),
const SizedBox(height: 8),
OutlinedButton.icon(
onPressed: _busy ? null : _runRateOnly,
icon: const Icon(Icons.calculate),
label: const Text('صرف ریٹ چیک کریں اور اردو میں سنیں'),
),
const Divider(height: 28),
const Text(
'محفوظ ڈرافٹس (اردو + انگریزی)',
style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
),
const SizedBox(height: 6),
if (_drafts.isEmpty)
const Text('ابھی کوئی ڈرافٹ محفوظ نہیں ہوا۔')
else
..._drafts.map((file) {
final String name = file.path.split(Platform.pathSeparator).last;
return ListTile(
leading: const Icon(Icons.description_outlined),
title: Text(name),
onTap: () async {
final String body = await file.readAsString();
if (!context.mounted) return;
showDialog(
context: context,
builder: (ctx) => AlertDialog(
title: Text(name),
content: SingleChildScrollView(child: Text(body)),
actions: [
TextButton(
onPressed: () => Navigator.pop(ctx),
child: const Text('بند کریں'),
),
],
),
);
},
);
}),
],
),
),
),
);
}
}
