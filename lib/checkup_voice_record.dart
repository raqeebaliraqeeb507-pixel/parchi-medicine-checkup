import 'dart:io';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

class CheckupVoiceRecord {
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

  String _safeFolderName(String patientName) {
    final String cleaned = patientName
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_');
    return cleaned.isEmpty ? 'عام_مریض' : cleaned;
  }

  Future<File> _writeReport({
    required String patientName,
    required String body,
  }) async {
    final DateTime now = DateTime.now();
    final String stamp = now.toIso8601String().replaceAll(':', '-');
    final Directory baseDir = await getApplicationDocumentsDirectory();
    final String folder = _safeFolderName(patientName);
    final Directory recordDir =
        Directory('${baseDir.path}/medicine_records/$folder');
    if (!await recordDir.exists()) {
      await recordDir.create(recursive: true);
    }
    final File recordFile = File('${recordDir.path}/checkup_$stamp.txt');
    await recordFile.writeAsString(body, flush: true);
    return recordFile;
  }

  Future<File> saveAndSpeakPrescriptionOnly({
    required String urduMedicinesList,
    required String englishMedicinesList,
    String clarityLevelUrdu = 'نیم واضح',
    String patientName = 'عام_مریض',
  }) async {
    const String counterLine =
        'بھائی، پرچی پر لکھی ہر دوا کا نام، طاقت اور کمپنی ایک بار پڑھ کر تصدیق کر دیں۔';

    final String urduVoice =
        'سر، پرچی کا ابتدائی جائزہ تیار ہے۔ وضاحت کا درجہ: $clarityLevelUrdu۔ '
        '$urduMedicinesList۔ '
        'میڈیکل اسٹور پر یہ جملہ پوچھ سکتے ہیں: $counterLine '
        'ہاتھ سے لکھی پرچی میں غلطی ہو سکتی ہے، اس لیے دوا لینے سے پہلے ڈاکٹر یا فارماسسٹ سے تصدیق ضرور کروا لیں۔';

    final String report = '''
=== صرف پرچی کی تفصیل / Prescription Readout ===
مریض / Patient: $patientName
Date / تاریخ: ${DateTime.now().toIso8601String()}
وضاحت کا درجہ / Clarity: $clarityLevelUrdu

[اردو تفصیل (دوا کا نام، طاقت اور ممکنہ کمپنی)]
$urduMedicinesList
کاؤنٹر پر پوچھنے کا جملہ: $counterLine
تنبیہ: ہاتھ سے لکھی پرچی اور کمپنی کے نام میں غلطی کا امکان رہتا ہے، استعمال سے پہلے ڈاکٹر یا فارماسسٹ سے تصدیق کروائیں۔

[English Details (Medicine Name, Strength & Possible Company)]
$englishMedicinesList
Note: Handwritten prescriptions may be misread. Confirm medicine name, strength, and brand with a doctor or pharmacist before use.
''';

    final File file =
        await _writeReport(patientName: patientName, body: report);
    await _speakUrduOnly(urduVoice);
    return file;
  }

  Future<File> saveAndSpeak({
    required bool isMatched,
    required bool sameGenericFormula,
    required String prescriptionSummary,
    required String medicineSummary,
    String clarityLevelUrdu = 'نیم واضح',
    String patientName = 'عام_مریض',
  }) async {
    final String counterLine = isMatched
        ? 'بھائی، ایک بار تصدیق کر دیں کہ اس ڈبے کی طاقت اور خوراک وہی ہے جو پرچی پر لکھی ہے۔'
        : sameGenericFormula
            ? 'بھائی، کمپنی کا نام مختلف لگ رہا ہے، کیا اس کا فارمولا اور طاقت بالکل ڈاکٹر کی پرچی کے مطابق ہے؟'
            : 'بھائی، یہ دوا اور اس کا فارمولا اوپر لکھی ڈاکٹر کی پرچی سے میچ نہیں کر رہا، براہِ کرم دوبارہ چیک کر دیں۔';

    final String urduVoice = isMatched
        ? 'سر، وضاحت کا درجہ $clarityLevelUrdu ہے۔ ابتدائی جانچ میں دوا پرچی سے ملتی جلتی لگ رہی ہے۔ $counterLine استعمال سے پہلے ڈاکٹر یا فارماسسٹ سے تصدیق ضرور کروا لیں۔'
        : sameGenericFormula
            ? 'سر، وضاحت کا درجہ $clarityLevelUrdu ہے۔ کمپنی یا برانڈ نام مختلف لگ رہا ہے، البتہ فارمولا ملتا جلتا معلوم ہوتا ہے۔ $counterLine ڈاکٹر یا فارماسسٹ سے پوچھے بغیر دوا نہ بدلیں۔'
            : 'سر، وضاحت کا درجہ $clarityLevelUrdu ہے۔ یہ دوا اوپر لکھی گئی ڈاکٹر کی پرچی سے میچ نہیں کر رہی ہے۔ $counterLine براہِ کرم ایک بار ڈاکٹر سے چیک کروا لیں یا میڈیکل اسٹور والے کو بتائیں۔';

    final String englishMessage = isMatched
        ? 'Initial check suggests the medicine appears to match the prescription. Confirm strength and dosing with a doctor or pharmacist before use.'
        : sameGenericFormula
            ? 'Brand name differs while the generic formula appears similar. Verify with a doctor or pharmacist before using.'
            : 'Warning: This medicine does not match the doctor prescription above. Have it checked by a doctor or inform the pharmacy.';

    final String report = '''
=== دوا کی جانچ / Medicine Checkup Record ===
مریض / Patient: $patientName
Date / تاریخ: ${DateTime.now().toIso8601String()}
وضاحت کا درجہ / Clarity: $clarityLevelUrdu

[اردو نتیجہ]
$urduVoice
پرچی کی تفصیل: $prescriptionSummary
دوا کی تفصیل: $medicineSummary
کاؤنٹر پر پوچھنے کا جملہ: $counterLine

[English Result]
$englishMessage
Prescription Details: $prescriptionSummary
Medicine Details: $medicineSummary
''';

    final File file =
        await _writeReport(patientName: patientName, body: report);
    await _speakUrduOnly(urduVoice);
    return file;
  }

  Future<File> compareTwoSeparatePhotos({
    required String draftTitle,
    required List<String> matchedMedicinesUrdu,
    required List<String> mismatchedMedicinesUrdu,
    required List<String> matchedMedicinesEnglish,
    required List<String> mismatchedMedicinesEnglish,
    String clarityLevelUrdu = 'نیم واضح',
  }) async {
    final String summaryUrdu;
    final String summaryEnglish;

    if (mismatchedMedicinesUrdu.isEmpty && matchedMedicinesUrdu.isNotEmpty) {
      summaryUrdu =
          'سر، ابتدائی جانچ میں نیچے رکھی گئی تمام دوائیاں (${matchedMedicinesUrdu.join('، ')}) اوپر لکھی ڈاکٹر کی پرچی سے ملتی جلتی لگ رہی ہیں۔';
      summaryEnglish =
          'Initial check suggests all medicines below (${matchedMedicinesEnglish.join(', ')}) appear to align with the prescription above.';
    } else if (matchedMedicinesUrdu.isEmpty) {
      summaryUrdu =
          'سر، نیچے رکھی گئی دوائیوں میں سے کوئی بھی دوا ڈاکٹر کی پرچی پر لکھی دوائی کے عین مطابق نہیں لگ رہی (${mismatchedMedicinesUrdu.join('، ')})۔';
      summaryEnglish =
          'None of the medicines below appear to match the doctor prescription above (${mismatchedMedicinesEnglish.join(', ')}).';
    } else {
      summaryUrdu =
          'سر، ${mismatchedMedicinesUrdu.join('، ')} پرچی کے مطابق نہیں لگ رہی، جبکہ باقی دوائیاں (${matchedMedicinesUrdu.join('، ')}) ملتی جلتی معلوم ہوتی ہیں۔';
      summaryEnglish =
          '${mismatchedMedicinesEnglish.join(', ')} do not appear to match the prescription, while the remaining medicines (${matchedMedicinesEnglish.join(', ')}) appear similar.';
    }

    final String urduDetails =
        '$summaryUrdu\nملتی جلتی دوائیاں: ${matchedMedicinesUrdu.isEmpty ? 'کوئی نہیں' : matchedMedicinesUrdu.join('، ')}\nمختلف یا غیر واضح دوائیاں: ${mismatchedMedicinesUrdu.isEmpty ? 'کوئی نہیں' : mismatchedMedicinesUrdu.join('، ')}';

    final String englishDetails =
        '$summaryEnglish\nAppearing Similar: ${matchedMedicinesEnglish.isEmpty ? 'None' : matchedMedicinesEnglish.join(', ')}\nDifferent or Unclear: ${mismatchedMedicinesEnglish.isEmpty ? 'None' : mismatchedMedicinesEnglish.join(', ')}';

    return saveSeparateDraftAndSpeak(
      mode: CheckupMode.twoPhotosCompare,
      draftTitle: draftTitle,
      urduDetails: urduDetails,
      englishDetails: englishDetails,
      clarityLevelUrdu: clarityLevelUrdu,
    );
  }
}
