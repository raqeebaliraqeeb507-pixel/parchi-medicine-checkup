import 'dart:io';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:path_provider/path_provider.dart';

enum CheckupMode {
  prescriptionOnly,
  singlePhotoAll,
  twoPhotosCompare,
}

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

  Future<Directory> _draftsDir() async {
    final Directory baseDir = await getApplicationDocumentsDirectory();
    final Directory dir = Directory('${baseDir.path}/medicine_drafts');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String _cleanTitle(String rawTitle, CheckupMode mode) {
    final String fallback = switch (mode) {
      CheckupMode.prescriptionOnly => 'پرچی_دوائیاں',
      CheckupMode.singlePhotoAll => 'ایک_تصویر_مکمل_جانچ',
      CheckupMode.twoPhotosCompare => 'پرچی_اور_دوا_موازنہ',
    };
    final String cleaned = rawTitle
        .trim()
        .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
    return cleaned.isEmpty ? fallback : cleaned;
  }

  Future<File> saveSeparateDraftAndSpeak({
    required CheckupMode mode,
    required String draftTitle,
    required String urduDetails,
    required String englishDetails,
    String clarityLevelUrdu = 'نیم واضح',
  }) async {
    final DateTime now = DateTime.now();
    final String stamp =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}-${now.minute.toString().padLeft(2, '0')}-${now.second.toString().padLeft(2, '0')}';
    final String safeName = _cleanTitle(draftTitle, mode);
    final Directory dir = await _draftsDir();
    final File draftFile = File('${dir.path}/${safeName}_$stamp.txt');

    final String modeHeadingUrdu = switch (mode) {
      CheckupMode.prescriptionOnly => '۱۔ صرف پرچی کی دوائیوں کے اصل ممکنہ نام',
      CheckupMode.singlePhotoAll => '۲۔ ایک ہی تصویر میں پرچی اور تمام دوائیوں کی جانچ',
      CheckupMode.twoPhotosCompare => '۳۔ پرچی اور دوا کی الگ تصویروں کا موازنہ',
    };

    final String modeHeadingEnglish = switch (mode) {
      CheckupMode.prescriptionOnly => '1. Prescription Medicine Names & Possible Brands',
      CheckupMode.singlePhotoAll => '2. Single-Photo Check (Prescription + All Medicines)',
      CheckupMode.twoPhotosCompare => '3. Two-Photo Prescription & Medicine Comparison',
    };

    const String counterLine =
        'بھائی، پرچی پر لکھی ہر دوا کا اصل نام، طاقت اور کمپنی ایک بار پڑھ کر تصدیق کر دیں۔';

    final String urduVoice =
        'سر، $modeHeadingUrdu مکمل ہے۔ وضاحت کا درجہ: $clarityLevelUrdu۔ '
        '$urduDetails۔ '
        '$counterLine '
        'تصویر سے پڑھنے میں غلطی ہو سکتی ہے، اس لیے دوا استعمال کرنے سے پہلے ڈاکٹر یا فارماسسٹ سے تصدیق ضرور کروا لیں۔';

    final String pageContent = '''
==================================================
ڈرافٹ نام / Draft Name: $safeName
تاریخ / Date: ${now.toIso8601String()}
وضاحت کا درجہ / Clarity: $clarityLevelUrdu
==================================================

[$modeHeadingUrdu]
$urduDetails

کاؤنٹر پر پوچھنے کا جملہ:
$counterLine

حفاظتی تنبیہ:
ہاتھ سے لکھی پرچی اور چھوٹے لیبلز میں غلطی کا امکان رہتا ہے۔ دوا لینے یا بدلنے سے پہلے ڈاکٹر یا فارماسسٹ سے تصدیق ضرور کروائیں۔

--------------------------------------------------

[$modeHeadingEnglish]
$englishDetails

Safety Note:
Handwritten prescriptions and multi-item photos may be misread. Confirm exact medicine name, strength, and manufacturer with a doctor or pharmacist before use.
''';

    await draftFile.writeAsString(pageContent, flush: true);
    await _speakUrduOnly(urduVoice);
    return draftFile;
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

  Future<List<File>> listSavedDrafts() async {
    final Directory dir = await _draftsDir();
    final List<File> files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.txt'))
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }
}
