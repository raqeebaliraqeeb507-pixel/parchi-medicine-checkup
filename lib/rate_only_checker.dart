import 'dart:io';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

class RateOnlyChecker {
  final FlutterTts _tts = FlutterTts();

  Future<void> _speakUrduOnly(String urduText) async {
    await _tts.stop();
    await _tts.awaitSpeakCompletion(false);
    final dynamic urPkAvailable = await _tts.isLanguageAvailable('ur-PK');
    if (urPkAvailable == true || urPkAvailable == 1) {
      await _tts.setLanguage('ur-PK');
    } else {
      final dynamic urAvailable = await _tts.isLanguageAvailable('ur');
      if (urAvailable == true || urAvailable == 1) {
        await _tts.setLanguage('ur');
      }
    }
    await _tts.setSpeechRate(0.45);
    await _tts.speak(urduText);
  }

  Future<File> checkAndSpeakRateOnly({
    required String draftTitle,
    required String medicineName,
    required double packPrintedMrp,
    required int totalTabletsInBox,
    double? officialServerBoxMrp,
    int? tabletsBought,
    String clarityLevelUrdu = 'واضح',
  }) async {
    final int safeCount = totalTabletsInBox > 0 ? totalTabletsInBox : 1;
    final double printedPerTablet = packPrintedMrp / safeCount;
    final double? serverPerTablet =
        officialServerBoxMrp != null ? officialServerBoxMrp / safeCount : null;
    final double? boughtTotal =
        tabletsBought != null ? printedPerTablet * tabletsBought : null;

    final String printedBoxStr = packPrintedMrp.toStringAsFixed(2);
    final String printedTabStr = printedPerTablet.toStringAsFixed(2);
    final String serverBoxStr = officialServerBoxMrp != null
        ? '${officialServerBoxMrp.toStringAsFixed(2)} روپے'
        : 'سرور فہرست میں دستیاب نہیں';
    final String serverTabStr = serverPerTablet != null
        ? '${serverPerTablet.toStringAsFixed(2)} روپے'
        : 'دستیاب نہیں';

    final String boughtUrduLine = boughtTotal != null
        ? 'آپ کی لی گئی $tabletsBought گولیوں کی قیمت پرنٹ ریٹ کے حساب سے ${boughtTotal.toStringAsFixed(2)} روپے بنتی ہے۔'
        : '';
    final String boughtEnglishLine = boughtTotal != null
        ? 'Calculated total for $tabletsBought tablet(s) (printed MRP): ${boughtTotal.toStringAsFixed(2)} PKR'
        : '';

    final String urduVoice =
        'سر، $medicineName کا موجودہ سرکاری یا حوالہ ریٹ سرور پر $serverBoxStr ہے۔ '
        'لیکن اس ڈبی پر جو پرنٹ ریٹ لکھا ہے وہ $printedBoxStr روپے ہے، اور اسی پرنٹ ریٹ کے حساب سے '
        'ایک گولی کی اصل قیمت $printedTabStr روپے اور پوری ڈبی ($safeCount گولیاں) کی اصل قیمت $printedBoxStr روپے بنتی ہے۔ '
        '$boughtUrduLine '
        'ادائیگی کرتے وقت پکی رسید ضرور لیں۔';

    final DateTime now = DateTime.now();
    final String stamp =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}-${now.minute.toString().padLeft(2, '0')}-${now.second.toString().padLeft(2, '0')}';
    final String cleanName = draftTitle
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
    final String fileBase = cleanName.isEmpty ? 'صرف_ریٹ' : '${cleanName}_صرف_ریٹ';

    final Directory baseDir = await getApplicationDocumentsDirectory();
    final Directory dir = Directory('${baseDir.path}/medicine_drafts');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final File draftFile = File('${dir.path}/${fileBase}_$stamp.txt');

    final String content = '''
==================================================
ڈرافٹ نام / Draft Name: $fileBase
تاریخ / Date: ${now.toIso8601String()}
وضاحت کا درجہ / Clarity: $clarityLevelUrdu
==================================================

[صرف ریٹ چیک — اردو تفصیل]
دوا کا نام: $medicineName
موجودہ سرکاری / حوالہ ریٹ (سرور — پوری ڈبی): $serverBoxStr
موجودہ سرکاری / حوالہ ریٹ (سرور — ایک گولی): $serverTabStr
ڈبی پر چھپا پرنٹ ریٹ (اس بیچ پر لاگو): $printedBoxStr روپے
پرنٹ ریٹ کے حساب سے ایک گولی کی قیمت: $printedTabStr روپے
پرنٹ ریٹ کے حساب سے پوری ڈبی کی قیمت ($safeCount گولیاں): $printedBoxStr روپے
$boughtUrduLine

[Rate-Only Check — English Details]
Medicine: $medicineName
Current Server Official/Reference MRP (Full Box): ${officialServerBoxMrp?.toStringAsFixed(2) ?? 'Not found'} PKR
Current Server Official/Reference MRP (Per Tablet): ${serverPerTablet?.toStringAsFixed(2) ?? 'N/A'} PKR
Printed Box MRP (Applicable to this batch): $printedBoxStr PKR
Per-Tablet Price (from printed MRP): $printedTabStr PKR
Full Box Price ($safeCount tablets, printed MRP): $printedBoxStr PKR
$boughtEnglishLine
''';

    await draftFile.writeAsString(content, flush: true);
    await _speakUrduOnly(urduVoice);
    return draftFile;
  }
}
