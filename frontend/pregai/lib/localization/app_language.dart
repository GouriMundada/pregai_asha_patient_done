import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Central language state and English-to-Hindi UI catalog.
class AppLanguage extends ChangeNotifier {
  AppLanguage._();
  static final AppLanguage instance = AppLanguage._();
  static const String _storageKey = 'pregai_language';

  String _language = 'English';
  String get language => _language;
  List<String> get localizedKeys => List.unmodifiable(_hindi.keys);
  Locale get locale => Locale(_language == 'Hindi' ? 'hi' : 'en');
  bool get isHindi => _language == 'Hindi';

  Future<void> loadLanguage() async {
    final prefs = await SharedPreferences.getInstance();
    _language = prefs.getString(_storageKey) == 'Hindi' ? 'Hindi' : 'English';
    notifyListeners();
  }

  Future<void> setLanguage(String language) async {
    if (language != 'English' && language != 'Hindi') return;
    _language = language;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, language);
    notifyListeners();
  }

  String translate(String englishText) {
    if (!isHindi) return englishText;
    final exact = _hindi[englishText];
    if (exact != null) return exact;
    final synced = RegExp(r'^Synced (\d+) record\(s\) with the server\.$')
        .firstMatch(englishText);
    if (synced != null) return 'सर्वर से ${synced.group(1)} रिकॉर्ड सिंक हुए।';
    final required = RegExp(r'^(.+) is required$').firstMatch(englishText);
    if (required != null) {
      return '${translate(required.group(1)!)} आवश्यक है';
    }
    final number =
        RegExp(r'^Enter a whole number for (.+)$').firstMatch(englishText);
    if (number != null) {
      return '${translate(number.group(1)!)} के लिए पूर्ण संख्या दर्ज करें';
    }
    final range = RegExp(r'^(.+) must be between (\d+) and (\d+)$')
        .firstMatch(englishText);
    if (range != null) {
      return '${translate(range.group(1)!)} ${range.group(2)} और ${range.group(3)} के बीच होना चाहिए';
    }
    final positive =
        RegExp(r'^(.+) must be greater than zero$').firstMatch(englishText);
    if (positive != null) {
      return '${translate(positive.group(1)!)} शून्य से अधिक होना चाहिए';
    }
    final nonnegative =
        RegExp(r'^(.+) must be zero or greater$').firstMatch(englishText);
    if (nonnegative != null) {
      return '${translate(nonnegative.group(1)!)} शून्य या उससे अधिक होना चाहिए';
    }
    final letters =
        RegExp(r'^(.+) must contain letters$').firstMatch(englishText);
    if (letters != null) {
      return '${translate(letters.group(1)!)} में अक्षर होने चाहिए';
    }
    final tooLong = RegExp(r'^(.+) must be 200 characters or fewer$')
        .firstMatch(englishText);
    if (tooLong != null) {
      return '${translate(tooLong.group(1)!)} 200 अक्षरों से अधिक नहीं होना चाहिए';
    }
    if (englishText == 'Enter a valid email address') {
      return 'मान्य ईमेल पता दर्ज करें';
    }
    if (englishText == 'Phone number must be 10 digits and start with 6-9') {
      return 'फ़ोन नंबर 10 अंकों का हो और 6 से 9 के बीच के अंक से शुरू हो';
    }
    final measurement =
        RegExp(r'^Enter a valid measurement for (.+)$').firstMatch(englishText);
    if (measurement != null) {
      return '${translate(measurement.group(1)!)} के लिए मान्य माप दर्ज करें';
    }
    final wholeNumber = RegExp(r'^Enter a valid whole number for (.+)$')
        .firstMatch(englishText);
    if (wholeNumber != null) {
      return '${translate(wholeNumber.group(1)!)} के लिए मान्य पूर्ण संख्या दर्ज करें';
    }
    return englishText;
  }

  static const Map<String, String> _hindi = {
    'Clear': 'खोज मिटाएँ',
    'Record antenatal care information':
        'प्रसवपूर्व देखभाल की जानकारी दर्ज करें',
    'Recording antenatal care for':
        'इनके लिए प्रसवपूर्व देखभाल दर्ज की जा रही है:',
    'Selected Patient': 'चुना गया मरीज़',
    'weeks': 'सप्ताह',
    'No registered patients are available for this account.':
        'इस खाते में कोई पंजीकृत मरीज़ उपलब्ध नहीं है।',
    'No saved pregnancy information exists for this patient.':
        'इस मरीज़ के लिए गर्भावस्था की जानकारी सहेजी नहीं गई है।',
    'Pregnancy information loaded': 'गर्भावस्था की जानकारी लोड हो गई',
    'Only authorized health workers can record ANC visits.':
        'केवल अधिकृत स्वास्थ्यकर्मी प्रसवपूर्व जाँच दर्ज कर सकते हैं।',
    'Select a registered patient before entering an ANC visit.':
        'प्रसवपूर्व जाँच दर्ज करने से पहले पंजीकृत मरीज़ चुनें।',
    'Add or select saved pregnancy information before entering an ANC visit.':
        'प्रसवपूर्व जाँच दर्ज करने से पहले गर्भावस्था की जानकारी जोड़ें या चुनें।',
    'View or edit patient details': 'मरीज़ का विवरण देखें या संपादित करें',
    'Latest ANC Visit': 'नवीनतम प्रसवपूर्व जाँच',
    'My Health Records': 'मेरे स्वास्थ्य रिकॉर्ड',
    'No health records have been saved yet.':
        'अभी तक कोई स्वास्थ्य रिकॉर्ड सहेजा नहीं गया है।',
    'ANC Visit': 'प्रसवपूर्व जाँच',
    'No pregnancy record is available.':
        'गर्भावस्था का कोई रिकॉर्ड उपलब्ध नहीं है।',
    'No ANC visit has been recorded.':
        'प्रसवपूर्व जाँच का कोई रिकॉर्ड दर्ज नहीं है।',
    'Add Pregnancy Information': 'गर्भावस्था की जानकारी जोड़ें',
    'Edit Pregnancy Information': 'गर्भावस्था की जानकारी संपादित करें',
    'Gestational Age': 'गर्भावधि',
    'Gravidity': 'कुल गर्भधारण',
    'Parity': 'पूर्व प्रसवों की संख्या',
    'Previous Pregnancy Complications': 'पिछली गर्भावस्था की जटिलताएँ',
    'View History': 'इतिहास देखें',
    'Add pregnancy information before recording an ANC visit.':
        'जाँच दर्ज करने से पहले गर्भावस्था की जानकारी जोड़ें।',
    'Risk Assessment History': 'जोखिम आकलन का इतिहास',
    'ANC Visit History': 'प्रसवपूर्व जाँच का इतिहास',
    'No saved assessment is available.': 'कोई सहेजा हुआ आकलन उपलब्ध नहीं है।',
    'Pregnancy information is required for risk assessment.':
        'जोखिम आकलन के लिए गर्भावस्था की जानकारी आवश्यक है।',
    'An ANC visit with measured values is required for risk assessment.':
        'जोखिम आकलन के लिए मापों सहित प्रसवपूर्व जाँच आवश्यक है।',
    'An ANC visit for this pregnancy is saved on this device but is still pending sync. Reconnect or retry synchronization before running Risk Assessment.':
        'इस गर्भावस्था का प्रसवपूर्व दौरा इस उपकरण पर सहेजा गया है, लेकिन सिंक लंबित है। जोखिम आकलन से पहले कनेक्शन फिर से जोड़ें या सिंक दोबारा आज़माएँ।',
    'View Latest Result': 'नवीनतम परिणाम देखें',
    'Assessment History': 'आकलन का इतिहास',
    'Run Risk Assessment': 'जोखिम आकलन करें',
    'Refresh': 'रीफ़्रेश करें',
    'This patient record is not available on this device or server.':
        'मरीज़ का यह रिकॉर्ड इस डिवाइस या सर्वर पर उपलब्ध नहीं है।',
    'Showing locally saved information. Server refresh was unavailable.':
        'डिवाइस पर सहेजी गई जानकारी दिखाई जा रही है। सर्वर से जानकारी ताज़ा नहीं हो सकी।',
    'Category': 'श्रेणी',
    'Assessed': 'आकलन की तारीख',
    'Blood pressure': 'रक्तचाप',
    'Weight': 'वज़न',
    'Hemoglobin': 'हीमोग्लोबिन',
    'Not recorded': 'दर्ज नहीं है',
    'Registered Email': 'पंजीकृत ईमेल',
    'Save Changes': 'बदलाव सहेजें',
    'Changes saved on this device. Sync is pending.':
        'बदलाव इस डिवाइस पर सहेजे गए हैं। सिंक होना बाकी है।',
    'Expected Date of Delivery (EDD)': 'प्रसव की अनुमानित तारीख (EDD)',
    'Calculated from LMP': 'LMP से गणना की गई',
    'Gravida (Total Pregnancies)': 'ग्रैविडा (कुल गर्भधारण)',
    'Para (Previous Births)': 'पैरा (पिछले प्रसव)',
    'Singleton': 'एकल गर्भ',
    'Twins or More': 'जुड़वाँ या अधिक',
    'Low': 'कम',
    'Moderate': 'मध्यम',
    'High': 'उच्च',
    'Unchecked means no history reported.':
        'चयन न करने का अर्थ है कि कोई पिछला इतिहास नहीं बताया गया।',
    'Save Pregnancy Information': 'गर्भावस्था की जानकारी सहेजें',
    'Select the last menstrual period date.': 'अंतिम माहवारी की तारीख चुनें।',
    'Select a pregnancy type.': 'गर्भावस्था का प्रकार चुनें।',
    'Gestational age must be consistent with LMP.':
        'गर्भावधि LMP की तारीख के अनुरूप होनी चाहिए।',
    'Parity must be less than gravidity.':
        'पूर्व प्रसवों की संख्या कुल गर्भधारण से कम होनी चाहिए।',
    'Home': 'मुखपृष्ठ',
    'Patients': 'मरीज़',
    'Risk': 'जोखिम',
    'Settings': 'सेटिंग्स',
    'Guidance': 'स्वास्थ्य मार्गदर्शन',
    'Hello! Welcome to PregAI': 'नमस्ते! PregAI में आपका स्वागत है',
    'Hello!': 'नमस्ते!',
    'Welcome to PregAI': 'PregAI में आपका स्वागत है',
    'Quick Actions': 'त्वरित कार्य',
    'Patient Registration': 'मरीज़ पंजीकरण',
    'ANC Entry': 'प्रसवपूर्व देखभाल प्रविष्टि',
    'Patient Records': 'मरीज़ के रिकॉर्ड',
    'Risk Assessment': 'जोखिम मूल्यांकन',
    'Data Synchronization': 'डेटा सिंक्रनाइज़ेशन',
    'Backup': 'बैकअप',
    'Privacy Information': 'गोपनीयता जानकारी',
    'Account': 'खाता',
    'Preferences': 'प्राथमिकताएँ',
    'Language': 'भाषा',
    'Select Language': 'भाषा चुनें',
    'Notifications': 'सूचनाएँ',
    'Data': 'डेटा',
    'Privacy': 'गोपनीयता',
    'About': 'परिचय',
    'Session': 'सत्र',
    'Close': 'बंद करें',
    'Profile': 'प्रोफ़ाइल',
    'Log Out': 'लॉग आउट',
    'Account details': 'खाते का विवरण',
    'Reminders for ANC visits and follow-ups':
        'प्रसवपूर्व जाँच और आगे की देखभाल के लिए याद दिलाएँ',
    'Manage offline & online sync': 'ऑफ़लाइन और ऑनलाइन सिंक प्रबंधित करें',
    'Backup patient data locally': 'मरीज़ों के डेटा का स्थानीय बैकअप बनाएँ',
    'How patient data is handled': 'मरीज़ों के डेटा का उपयोग कैसे होता है',
    'About PregAI': 'PregAI के बारे में',
    'Maternal Care Assistant': 'मातृ स्वास्थ्य सहायक',
    'Version': 'संस्करण',
    'End this session and return to Sign In':
        'सत्र समाप्त करके साइन इन पर लौटें',
    'English': 'English',
    'Hindi': 'हिन्दी',
    'Register Patient': 'मरीज़ पंजीकृत करें',
    'Save': 'सहेजें',
    'Cancel': 'रद्द करें',
    'Submit': 'जमा करें',
    'Search': 'खोजें',
    'Name': 'नाम',
    'Age': 'आयु',
    'Phone': 'फ़ोन नंबर',
    'Phone number': 'फ़ोन नंबर',
    'Address': 'पता',
    'Next': 'आगे',
    'Back': 'वापस',
    'Yes': 'हाँ',
    'No': 'नहीं',
    'Loading...': 'लोड हो रहा है...',
    'Retry': 'फिर से प्रयास करें',
    'No patients found': 'कोई मरीज़ नहीं मिला',
    'Sign In': 'साइन इन',
    'Login': 'लॉग इन',
    'Password': 'पासवर्ड',
    'Email': 'ईमेल',
    'Welcome': 'स्वागत है',
    'Doctor Dashboard': 'डॉक्टर डैशबोर्ड',
    'ASHA Worker Dashboard': 'आशा कार्यकर्ता डैशबोर्ड',
    'Patient Dashboard': 'मरीज डैशबोर्ड',
    'My Profile': 'मेरी प्रोफ़ाइल',
    'Preferred language': 'पसंदीदा भाषा',
    'Pregnancy type': 'गर्भावस्था का प्रकार',
    'No pregnancy record is saved yet.':
        'अभी तक गर्भावस्था की जानकारी दर्ज नहीं की गई है।',
    'No ANC visit has been recorded yet.':
        'अभी तक कोई प्रसवपूर्व जाँच दर्ज नहीं की गई है।',
    'No saved risk assessment is available.':
        'कोई जोखिम मूल्यांकन उपलब्ध नहीं है।',
    'Most recent category': 'सबसे हाल की श्रेणी',
    'Assessed at': 'मूल्यांकन की तारीख',
    'ASHA Worker': 'आशा कार्यकर्ता',
    'ASHA / Health Worker': 'आशा / स्वास्थ्य कार्यकर्ता',
    'Doctor': 'डॉक्टर',
    'Patient': 'मरीज़',
    'Current Status': 'वर्तमान स्थिति',
    'Register a new patient': 'नए मरीज़ का पंजीकरण करें',
    'Enter antenatal care details': 'प्रसवपूर्व देखभाल का विवरण दर्ज करें',
    'View saved patient information': 'सहेजी गई मरीज़ जानकारी देखें',
    'Assess maternal health risk': 'मातृ स्वास्थ्य जोखिम का आकलन करें',
    'Reports': 'रिपोर्ट',
    'View health summaries': 'स्वास्थ्य सारांश देखें',
    'Online': 'ऑनलाइन',
    'Online / Connected': 'ऑनलाइन / कनेक्टेड',
    'Offline': 'ऑफ़लाइन',
    'Last Sync': 'अंतिम सिंक',
    'Never confirmed': 'अभी तक पुष्टि नहीं हुई',
    'Never synced': 'कभी सिंक नहीं हुआ',
    'Sync Now': 'अभी सिंक करें',
    'Full Name': 'पूरा नाम',
    'Role': 'भूमिका',
    'Contact Information': 'संपर्क जानकारी',
    'Edit Profile': 'प्रोफ़ाइल संपादित करें',
    'Profile updated successfully.': 'प्रोफ़ाइल सफलतापूर्वक अपडेट हुई।',
    'Create Backup': 'बैकअप बनाएँ',
    'Restore Backup': 'बैकअप पुनर्स्थापित करें',
    'Paste backup JSON': 'बैकअप JSON यहाँ चिपकाएँ',
    'Restore': 'पुनर्स्थापित करें',
    'Backup created successfully.': 'बैकअप सफलतापूर्वक बनाया गया।',
    'Backup file downloaded.': 'बैकअप फ़ाइल डाउनलोड हुई।',
    'Backup JSON copied to clipboard.': 'बैकअप JSON क्लिपबोर्ड पर कॉपी हुआ।',
    'Invalid backup file. No data was changed.':
        'बैकअप फ़ाइल अमान्य है। कोई डेटा नहीं बदला गया।',
    'Backend unavailable': 'सर्वर उपलब्ध नहीं है',
    'Records waiting for synchronization': 'सिंक के लिए प्रतीक्षारत रिकॉर्ड',
    'Copy Backup JSON': 'बैकअप JSON कॉपी करें',
    'Restore completed.': 'बैकअप पुनर्स्थापन पूरा हुआ।',
    'Backup creation failed.': 'बैकअप नहीं बन सका।',
    'Create a private backup of this account’s offline records. The JSON is copied to your clipboard for saving in a secure location.':
        'इस खाते के ऑफ़लाइन रिकॉर्ड का निजी बैकअप बनाएँ। JSON क्लिपबोर्ड पर कॉपी होगा; इसे सुरक्षित स्थान पर सहेजें।',
    'Restore backup by merging records. Existing records will not be overwritten.':
        'रिकॉर्ड मिलाकर बैकअप पुनर्स्थापित करें। मौजूदा रिकॉर्ड नहीं बदले जाएँगे।',
    'Name is required': 'नाम आवश्यक है',
    'A synchronization is already running.': 'सिंक्रनाइज़ेशन पहले से जारी है।',
    'Sign in to sync saved records. Pending data remains on this device.':
        'रिकॉर्ड सिंक करने के लिए साइन इन करें। लंबित डेटा इसी डिवाइस पर सुरक्षित है।',
    'Sign in with an authorized account to sync this record.':
        'इस रिकॉर्ड को सिंक करने के लिए अधिकृत खाते से साइन इन करें।',
    'The server rejected a saved record. Check its required fields and access.':
        'सर्वर ने सहेजे गए रिकॉर्ड को स्वीकार नहीं किया। आवश्यक जानकारी और पहुँच जाँचें।',
    'The server is unavailable. The record remains queued for retry.':
        'सर्वर उपलब्ध नहीं है। रिकॉर्ड दोबारा प्रयास के लिए कतार में सुरक्षित है।',
    'Saved record data could not be read.':
        'सहेजे गए रिकॉर्ड का डेटा पढ़ा नहीं जा सका।',
    'A saved record needs attention. Other records remain queued.':
        'एक सहेजे गए रिकॉर्ड की जाँच आवश्यक है। बाकी रिकॉर्ड कतार में हैं।',
    'Synchronization failed. Saved records remain queued.':
        'सिंक्रनाइज़ेशन विफल हुआ। रिकॉर्ड कतार में सुरक्षित हैं।',
    'Synchronization could not finish. Saved records remain on this device.':
        'सिंक्रनाइज़ेशन पूरा नहीं हो सका। रिकॉर्ड इस डिवाइस पर सुरक्षित हैं।',
    'Check server connection': 'सर्वर कनेक्शन जाँचें',
    'The API address is not configured for this build.':
        'इस ऐप बिल्ड में सर्वर पता कॉन्फ़िगर नहीं है।',
    'Unable to reach the authentication server. Check your connection and try again.':
        'लॉगिन सर्वर से संपर्क नहीं हो सका। कनेक्शन जाँचकर फिर प्रयास करें।',
    'Unable to reach the server. Check your connection and try again.':
        'सर्वर से संपर्क नहीं हो सका। कनेक्शन जाँचकर फिर प्रयास करें।',
    'The server returned an invalid response. Please try again later.':
        'सर्वर से गलत प्रतिक्रिया मिली। कृपया बाद में फिर प्रयास करें।',
    'Unable to load your health record. Check your connection and try again.':
        'स्वास्थ्य रिकॉर्ड लोड नहीं हुआ। कनेक्शन जाँचकर फिर प्रयास करें।',
    'The server returned an unsupported account role.':
        'सर्वर ने ऐसा खाता प्रकार लौटाया है जो समर्थित नहीं है।',
    'Authentication is required.': 'साइन इन करना आवश्यक है।',
    'Account authorization has changed. Please sign in again.':
        'खाते की अनुमति बदल गई है। कृपया फिर से साइन इन करें।',
    'This account is not authorized for this action.':
        'इस खाते को यह कार्रवाई करने की अनुमति नहीं है।',
    'Unable to verify account access right now.':
        'अभी खाते की पहुँच सत्यापित नहीं हो सकी।',
    'Authentication database is not configured.':
        'प्रमाणीकरण डेटाबेस कॉन्फ़िगर नहीं है।',
    'Request body must be a JSON object.':
        'अनुरोध का डेटा JSON ऑब्जेक्ट होना चाहिए।',
    'Enter a valid full name.': 'मान्य पूरा नाम दर्ज करें।',
    'Phone details can only be changed from a patient account.':
        'फ़ोन विवरण केवल मरीज़ खाते से बदले जा सकते हैं।',
    'Enter a valid phone number.': 'मान्य फ़ोन नंबर दर्ज करें।',
    'No patient health record is linked to this account.':
        'इस खाते से कोई मरीज़ स्वास्थ्य रिकॉर्ड जुड़ा नहीं है।',
    'Unable to load profile information right now.':
        'अभी प्रोफ़ाइल जानकारी लोड नहीं हो सकी।',
    'Unable to save profile changes right now.':
        'अभी प्रोफ़ाइल बदलाव सहेजे नहीं जा सके।',
    'Only full name and patient phone can be updated.':
        'केवल पूरा नाम और मरीज़ का फ़ोन नंबर बदला जा सकता है।',
    'Enter a valid account role.': 'मान्य खाता प्रकार चुनें।',
    'Select a valid account role.': 'मान्य खाता प्रकार चुनें।',
    'Enter a valid email address.': 'मान्य ईमेल पता दर्ज करें।',
    'An account with this email already exists.':
        'इस ईमेल से खाता पहले से मौजूद है।',
    'Invalid or expired verification code.':
        'सत्यापन कोड गलत है या उसकी समय सीमा समाप्त हो गई है।',
    'Email and password are required.': 'ईमेल और पासवर्ड आवश्यक हैं।',
    'Invalid email or password.': 'ईमेल या पासवर्ड गलत है।',
    'This account is not authorized for the selected role.':
        'इस खाते को चुनी गई भूमिका की अनुमति नहीं है।',
    'Patient not found': 'मरीज़ नहीं मिला।',
    'Pregnancy record not found': 'गर्भावस्था का रिकॉर्ड नहीं मिला।',
    'ANC visit not found': 'प्रसवपूर्व जाँच का रिकॉर्ड नहीं मिला।',
    'Visit Information': 'जाँच की जानकारी',
    'Visit Date': 'जाँच की तारीख',
    'Gestational Age (weeks)': 'गर्भावस्था की अवधि (सप्ताह)',
    'ANC Visit Number': 'प्रसवपूर्व जाँच संख्या',
    'Vital Signs': 'महत्वपूर्ण शारीरिक संकेत',
    'Systolic BP': 'सिस्टोलिक रक्तचाप',
    'Diastolic BP': 'डायस्टोलिक रक्तचाप',
    'Maternal Heart Rate (bpm)': 'माँ की हृदय गति (प्रति मिनट)',
    'Fetal Heart Rate (bpm)': 'भ्रूण की हृदय गति (प्रति मिनट)',
    'Weight (kg)': 'वज़न (किग्रा)',
    'Temperature (°C)': 'तापमान (°C)',
    'Hemoglobin (g/dL)': 'हीमोग्लोबिन (ग्राम/डेसीलीटर)',
    'Urine Protein': 'मूत्र में प्रोटीन',
    'Blood Glucose (mg/dL)': 'रक्त शर्करा (मिग्रा/डेसीलीटर)',
    'Measurement Type': 'मापन का प्रकार',
    'Symptoms': 'लक्षण',
    'Decreased Fetal Movement': 'भ्रूण की हलचल में कमी',
    'Severe Headache/Blurred Vision': 'तेज़ सिरदर्द / धुंधली दृष्टि',
    'Epigastric/RUQ Pain': 'पेट के ऊपरी हिस्से / दाहिनी ओर दर्द',
    'Vaginal Bleeding': 'योनि से रक्तस्राव',
    'Fluid Leakage': 'तरल का रिसाव',
    'Notes / Remarks': 'टिप्पणी',
    'Save ANC Data': 'प्रसवपूर्व जाँच का डेटा सहेजें',
    'Done': 'पूरा हुआ',
    'Enter patient\'s basic information': 'मरीज़ की बुनियादी जानकारी दर्ज करें',
    'Personal Information': 'व्यक्तिगत जानकारी',
    'Phone Number': 'फ़ोन नंबर',
    'Patient Email (for account linking)':
        'मरीज़ का ईमेल (खाते से जोड़ने के लिए)',
    'Assigned Doctor Email (optional)': 'नियुक्त डॉक्टर का ईमेल (वैकल्पिक)',
    'Emergency Contact': 'आपातकालीन संपर्क',
    'Emergency Contact Name': 'आपातकालीन संपर्क का नाम',
    'Emergency Contact Number': 'आपातकालीन संपर्क नंबर',
    'Emergency contact name': 'आपातकालीन संपर्क का नाम',
    'Emergency contact number': 'आपातकालीन संपर्क नंबर',
    'Additional Information': 'अतिरिक्त जानकारी',
    'Pregnancy Information': 'गर्भावस्था की जानकारी',
    'Last Menstrual Period (LMP)': 'अंतिम माहवारी की तारीख (LMP)',
    'Expected Delivery Date (EDD)': 'प्रसव की संभावित तारीख (EDD)',
    'Gravidity (Total Pregnancies)': 'कुल गर्भधारण की संख्या',
    'Parity (Previous Births)': 'पूर्व प्रसवों की संख्या',
    'Pregnancy Type': 'गर्भावस्था का प्रकार',
    'Obstetric History': 'प्रसूति इतिहास',
    'From previous pregnancies, if any': 'यदि पहले गर्भधारण हुआ हो',
    'Previous Preeclampsia': 'पिछली गर्भावस्था में प्रीएक्लेम्पसिया',
    'Previous Gestational Diabetes': 'पिछली गर्भावस्था में गर्भकालीन मधुमेह',
    'Previous C-Section': 'पिछला सिज़ेरियन प्रसव',
    'Save Patient': 'मरीज़ का विवरण सहेजें',
    'Patients under your care': 'आपकी देखरेख में मरीज़',
    'Clinical summaries': 'चिकित्सीय सारांश',
    'Vitals, labs, and risk status': 'महत्वपूर्ण संकेत, जाँच और जोखिम स्थिति',
    'Maternal health information': 'मातृ स्वास्थ्य जानकारी',
    'Danger signs requiring urgent attention':
        'तत्काल ध्यान देने वाले खतरे के संकेत',
    'Nutrition': 'पोषण',
    'Hydration': 'पर्याप्त पानी पीना',
    'ANC Visits': 'प्रसवपूर्व जाँच',
    'Warning Signs': 'चेतावनी के संकेत',
    'Medication Awareness': 'दवाओं से जुड़ी सावधानी',
    'Rest & Sleep': 'आराम और नींद',
    'Maintain a balanced diet containing vegetables, fruits, whole grains and adequate protein. Small, frequent meals can help manage nausea and maintain energy levels throughout the day.':
        'सब्ज़ियों, फलों, साबुत अनाज और पर्याप्त प्रोटीन वाला संतुलित भोजन लें। थोड़ी-थोड़ी मात्रा में बार-बार खाने से मतली कम करने और दिनभर ऊर्जा बनाए रखने में मदद मिल सकती है।',
    'Maintain adequate fluid intake unless a healthcare professional advises otherwise. Staying hydrated supports healthy circulation and can help reduce swelling and fatigue.':
        'स्वास्थ्यकर्मी की अलग सलाह न हो तो पर्याप्त तरल लें। पर्याप्त पानी पीने से रक्त संचार बेहतर रहता है और सूजन व थकान कम हो सकती है।',
    'Regular antenatal care visits allow early detection of complications. Attend every scheduled visit and keep track of vitals, weight, and lab results over time.':
        'नियमित प्रसवपूर्व जाँच से जटिलताओं का जल्दी पता चल सकता है। तय की गई हर जाँच पर जाएँ और शारीरिक संकेतों, वज़न तथा जाँच परिणामों का रिकॉर्ड रखें।',
    'Seek medical attention promptly for symptoms such as severe headache, blurred vision, heavy bleeding, severe abdominal pain, high fever, or reduced fetal movement.':
        'तेज़ सिरदर्द, धुंधली दृष्टि, अधिक रक्तस्राव, पेट में तेज़ दर्द, तेज़ बुखार या भ्रूण की हलचल कम होने पर तुरंत चिकित्सा सहायता लें।',
    'Only take medication prescribed or approved by a qualified healthcare provider during pregnancy. Always mention all current medications and supplements during ANC visits.':
        'गर्भावस्था में केवल योग्य स्वास्थ्यकर्मी द्वारा लिखी या स्वीकृत दवा लें। प्रसवपूर्व जाँच के समय अपनी सभी दवाओं और सप्लीमेंट की जानकारी दें।',
    'Aim for adequate rest, including short daytime naps if needed. Sleeping on the side, particularly the left side, is generally recommended in later pregnancy.':
        'पर्याप्त आराम करें और ज़रूरत हो तो दिन में थोड़ी देर सोएँ। गर्भावस्था के आखिरी चरण में आम तौर पर करवट लेकर, विशेषकर बाईं ओर, सोने की सलाह दी जाती है।',
    'Tap to read more': 'अधिक जानकारी के लिए चुनें',
    'Food Budget': 'भोजन का बजट',
    'My Personalized Diet Plan': 'मेरी व्यक्तिगत आहार योजना',
    'View pregnancy nutrition guidance and edit your food preferences.':
        'गर्भावस्था पोषण सुझाव देखें और खाने की पसंद बदलें।',
    'Preferred Language': 'पसंदीदा भाषा',
    'Allergies and Food Restrictions': 'एलर्जी और खाने की पाबंदियां',
    'Allergies (comma separated)': 'एलर्जी (कॉमा से अलग करें)',
    'Food restrictions (comma separated)':
        'खाने की पाबंदियां (कॉमा से अलग करें)',
    'Foods to avoid (comma separated)':
        'जिन खाद्य पदार्थों से बचना है (कॉमा से अलग करें)',
    'Pending Sync': 'सिंक लंबित',
    'Synced': 'सिंक हो गया',
    'These are general pregnancy nutrition suggestions, not a prescription. Check every suggestion against your allergies and restrictions. Ask a qualified healthcare professional about high-risk dietary or medical needs.':
        'ये सामान्य गर्भावस्था पोषण सुझाव हैं, नुस्खा नहीं। हर सुझाव को एलर्जी और पाबंदियों के अनुसार जांचें। उच्च जोखिम आहार या स्वास्थ्य आवश्यकताओं के लिए योग्य स्वास्थ्यकर्मी से पूछें।',
    'Dietary Pattern': 'आहार का प्रकार',
    'Food Preferences': 'भोजन की पसंद',
    'Select foods you like or prefer': 'अपनी पसंद के खाद्य पदार्थ चुनें',
    'Local Food Availability': 'स्थानीय खाद्य उपलब्धता',
    'Select foods commonly available to you':
        'आसपास आम तौर पर उपलब्ध खाद्य पदार्थ चुनें',
    'Save Preferences': 'पसंद सहेजें',
    'Set Up Nutrition Preferences': 'पोषण संबंधी पसंद तय करें',
    'Meal Suggestions': 'भोजन के सुझाव',
    'Mid-Morning Snack': 'सुबह का नाश्ता',
    'Locally Available Options': 'स्थानीय रूप से उपलब्ध विकल्प',
    'Key Indicators': 'मुख्य संकेतक',
    'AI Findings': 'एआई निष्कर्ष',
    'Why This Result Was Given': 'यह परिणाम क्यों दिया गया',
    'Information Not Recorded': 'जानकारी दर्ज नहीं है',
    'Recommended Actions': 'अनुशंसित कदम',
    'Assess Saved Information': 'सहेजी गई जानकारी का आकलन करें',
    'Search patient...': 'मरीज़ खोजें...',
    'Add ANC Visit': 'प्रसवपूर्व जाँच जोड़ें',
    'Create My Health Record': 'मेरा स्वास्थ्य रिकॉर्ड बनाएँ',
    'Log out': 'लॉग आउट',
    'Email verification code': 'ईमेल सत्यापन कोड',
    'Send Reset Instructions': 'रीसेट निर्देश भेजें',
    'Enter Reset Token': 'रीसेट टोकन दर्ज करें',
    'Password reset token': 'पासवर्ड रीसेट टोकन',
    'New Password': 'नया पासवर्ड',
    'Confirm New Password': 'नए पासवर्ड की पुष्टि करें',
    'Confirm Password': 'पासवर्ड की पुष्टि करें',
    'Reset Password': 'पासवर्ड रीसेट करें',
    'Continue to Login': 'लॉगिन पर जाएँ',
    'Select all that apply': 'लागू होने वाले सभी विकल्प चुनें',
    'ASHA / HEALTH WORKER': 'आशा / स्वास्थ्य कार्यकर्ता',
    'ASHA WORKER': 'आशा कार्यकर्ता',
    'DOCTOR': 'डॉक्टर',
    'PATIENT': 'मरीज़',
    'LMP': 'अंतिम मासिक धर्म',
    'EDD': 'प्रसव की अनुमानित तारीख',
    'Visit date': 'जाँच की तारीख',
    'Relationship': 'नाता',
    '🥗 Personalized Diet Plan': '🥗 व्यक्तिगत आहार योजना',
    'Pregnancy': 'गर्भावस्था',
    'Laboratory Information': 'प्रयोगशाला की जानकारी',
    'Clinical Notes': 'चिकित्सीय टिप्पणी',
    'Notes': 'टिप्पणियाँ',
    'Welcome, Doctor 👋': 'स्वागत है, डॉक्टर 👋',
    'Forgot Password': 'पासवर्ड भूल गए?',
    'Welcome to PregAI Rural': 'PregAI Rural में आपका स्वागत है',
    'For': 'के लिए',
    'Pregnancy Stage': 'गर्भावस्था का चरण',
    'Return to': 'वापस जाएँ',
    'Failed to save patient': 'मरीज़ का विवरण सहेजा नहीं जा सका',
    'Tell us about your food situation so your guidance can be personalized.':
        'व्यक्तिगत मार्गदर्शन के लिए अपने भोजन की उपलब्धता के बारे में बताएँ।',
    'Nutrition preferences saved.': 'पोषण संबंधी पसंद सहेजी गई।',
    'Nutrition Preferences': 'पोषण संबंधी पसंद',
    'Patient Details': 'मरीज़ का विवरण',
    'Success': 'सफलता',
    'Personalized Diet Plan': 'व्यक्तिगत आहार योजना',
    'Set up nutrition preferences': 'पोषण संबंधी पसंद तय करें',
    'Add a food budget, dietary pattern, and food preferences so guidance can be personalized.':
        'व्यक्तिगत सुझाव पाने के लिए भोजन का बजट, आहार का प्रकार और पसंद दर्ज करें।',
    'Your Nutrition Preferences': 'आपकी पोषण संबंधी पसंद',
    'Edit': 'संपादित करें',
    'Why this was suggested': 'यह सुझाव क्यों दिया गया',
    'Reports & Summary': 'रिपोर्ट और सारांश',
    'Server unavailable. Showing records saved on this device.':
        'सर्वर उपलब्ध नहीं है। इस डिवाइस पर सहेजे गए रिकॉर्ड दिखाए जा रहे हैं।',
    'Showing local records. Their cloud sync is not confirmed.':
        'स्थानीय रिकॉर्ड दिखाए जा रहे हैं। क्लाउड सिंक की पुष्टि नहीं हुई है।',
    'Select Patient': 'मरीज़ चुनें',
    'Risk Assessment Result': 'जोखिम आकलन का परिणाम',
    'PregAI Rural': 'PregAI Rural',
    'not recorded': 'दर्ज नहीं है',
    'Account created': 'खाता बनाया गया',
    'Create Account': 'खाता बनाएँ',
    'Account email and password are sent to the configured PregAI backend for verification and login. Deploy the app and backend over HTTPS. Patient records continue to use the existing local/offline record flow; cloud storage depends on the configured backend database.':
        'खाते का ईमेल और पासवर्ड सत्यापन तथा लॉगिन के लिए PregAI सर्वर को भेजे जाते हैं। ऐप और सर्वर को HTTPS पर चलाएँ। मरीज़ के रिकॉर्ड स्थानीय रूप से सहेजे जाते हैं; क्लाउड संग्रहण सर्वर सेटअप पर निर्भर है।',
    'PregAI is a maternal healthcare assistant concept, designed to support health workers with patient registration, ANC tracking, and risk awareness.':
        'PregAI मातृ स्वास्थ्य सहायक है, जो स्वास्थ्य कर्मियों को मरीज़ पंजीकरण, प्रसवपूर्व जाँच और जोखिम पहचान में सहायता देता है।',
    'Could not load nutrition preferences from this device.':
        'इस डिवाइस से पोषण संबंधी पसंद लोड नहीं हो सकी।',
    'Set your food budget, dietary pattern, and preferences to receive personalized guidance.':
        'व्यक्तिगत मार्गदर्शन पाने के लिए भोजन का बजट, आहार का प्रकार और पसंद तय करें।',
    'Your preferences above are already saved and will be used as soon as they are.':
        'ऊपर दी गई आपकी पसंद सहेजी गई है और उपलब्ध होते ही इसका उपयोग किया जाएगा।',
    'Add a food budget, dietary pattern, and food preferences so guidance can be ':
        'व्यक्तिगत मार्गदर्शन के लिए भोजन का बजट, आहार का प्रकार और पसंद दर्ज करें।',
    'Select User Mode': 'उपयोगकर्ता का प्रकार चुनें',
    'Sign Up': 'पंजीकरण करें',
    'There are no pending records.': 'कोई रिकॉर्ड सिंक के लिए लंबित नहीं है।',
    'No records could be synced yet. They remain saved on this device.':
        'अभी कोई रिकॉर्ड सिंक नहीं हो सका। वे इस डिवाइस पर सुरक्षित हैं।',
    'Please fill in all required fields.': 'कृपया सभी आवश्यक फ़ील्ड भरें।',
    'ANC visit saved on this device. Sync is pending.':
        'प्रसवपूर्व जाँच इस डिवाइस पर सहेजी गई है। सिंक होना बाकी है।',
    'Clinical Monitoring Dashboard': 'नैदानिक निगरानी डैशबोर्ड',
    'Signed in as': 'साइन इन उपयोगकर्ता',
    'Reset your account password': 'अपने खाते का पासवर्ड रीसेट करें',
    'Request another email': 'दूसरा ईमेल भेजें',
    'Maternal Care Assistant for ASHA / Health Workers':
        'आशा एवं स्वास्थ्य कर्मियों के लिए मातृ देखभाल सहायक',
    'No health record is linked to this account yet.':
        'इस खाते से अभी कोई स्वास्थ्य रिकॉर्ड जुड़ा नहीं है।',
    'Showing records saved on this device. Cloud data could not be refreshed.':
        'इस डिवाइस पर सहेजे रिकॉर्ड दिखाए जा रहे हैं। क्लाउड से जानकारी ताज़ा नहीं हो सकी।',
    'Risk information supports, and does not replace, care from a qualified health professional.':
        'जोखिम की जानकारी योग्य स्वास्थ्यकर्मी की देखभाल में सहायता करती है; उसका विकल्प नहीं है।',
    'Could not load patient information.': 'मरीज़ की जानकारी लोड नहीं हो सकी।',
    'Clinical decision support does not replace assessment by a qualified healthcare professional.':
        'नैदानिक निर्णय सहायता योग्य स्वास्थ्यकर्मी के आकलन का विकल्प नहीं है।',
    'Please complete all required selections.':
        'कृपया सभी आवश्यक विकल्प चुनें।',
    'Patient and pregnancy details are saved on this device. Sync will be retried when the server is available.':
        'मरीज़ और गर्भावस्था की जानकारी इस डिवाइस पर सहेजी गई है। सर्वर उपलब्ध होने पर फिर से सिंक होगा।',
    'If the patient has a verified PregAI account, enter its email to link this record. The account can also link it later using the same verified email.':
        'यदि मरीज़ का सत्यापित PregAI खाता है, तो रिकॉर्ड जोड़ने के लिए उसका ईमेल दर्ज करें। वही सत्यापित ईमेल देकर इसे बाद में भी जोड़ा जा सकता है।',
    'Affordable alternative:': 'कम लागत वाला विकल्प:',
    'Gestational age': 'गर्भावस्था की अवधि',
    'Summary for records you are authorized to view':
        'आपको जिन रिकॉर्डों को देखने की अनुमति है, उनका सारांश',
    'Password reset successfully.': 'पासवर्ड सफलतापूर्वक रीसेट हुआ।',
    'Choose a new password': 'नया पासवर्ड चुनें',
    'Copy the one-time token from your email. It expires after 15 minutes.':
        'ईमेल से एक बार उपयोग होने वाला टोकन कॉपी करें। इसकी समय-सीमा 15 मिनट है।',
    'Assessment uses saved pregnancy and ANC information. Missing measurements are reported as incomplete.':
        'आकलन में सहेजी गई गर्भावस्था और ANC जानकारी का उपयोग होता है। छूटे हुए माप को अधूरी जानकारी माना जाता है।',
    'No accessible patient records are available.':
        'देखने की अनुमति वाले मरीज़ रिकॉर्ड उपलब्ध नहीं हैं।',
    'This rule-based decision support does not replace care from a qualified health professional. Seek urgent care for danger signs.':
        'नियम-आधारित निर्णय सहायता योग्य स्वास्थ्यकर्मी की देखभाल का विकल्प नहीं है। खतरे के संकेत दिखें तो तुरंत चिकित्सा सहायता लें।',
    'Assessment incomplete: some information is missing.':
        'आकलन अधूरा है: कुछ जानकारी उपलब्ध नहीं है।',
    'Medical review is recommended.': 'चिकित्सकीय समीक्षा की सलाह दी जाती है।',
    'No triggered rules were returned.': 'आकलन में कोई लागू नियम नहीं मिला।',
    'No additional explanation was returned by the assessment.':
        'आकलन के लिए कोई अतिरिक्त स्पष्टीकरण उपलब्ध नहीं है।',
    'Discuss the recorded information with a qualified healthcare professional.':
        'दर्ज जानकारी पर योग्य स्वास्थ्यकर्मी से चर्चा करें।',
    'Forgot Password?': 'पासवर्ड भूल गए?',
    'Account created successfully': 'खाता सफलतापूर्वक बनाया गया',
    'Create your account with email verification.':
        'ईमेल सत्यापन के साथ अपना खाता बनाएँ।',
    'Enter the code sent to': 'इस पते पर भेजा गया कोड दर्ज करें:',
    'It expires after 10 minutes.': 'इसकी समय-सीमा 10 मिनट है।',
    'Empowering safer maternal care': 'सुरक्षित मातृ देखभाल को सशक्त बनाना',
    'If an account exists for this email, password-reset instructions will be sent. Check your inbox for the one-time token.':
        'यदि इस ईमेल से खाता जुड़ा है, तो पासवर्ड रीसेट निर्देश भेजे जाएँगे। एक बार उपयोग होने वाला टोकन देखने के लिए इनबॉक्स जाँचें।',
    'Enter the email address associated with your account. We will send reset instructions if an account exists.':
        'अपने खाते से जुड़ा ईमेल पता दर्ज करें। खाता मौजूद होने पर रीसेट निर्देश भेजे जाएँगे।',
    'Your records saved on this device remain available. Connect to the PregAI server or ask an ASHA Worker to link your record using this verified email.':
        'इस डिवाइस पर सहेजे आपके रिकॉर्ड उपलब्ध रहेंगे। PregAI सर्वर से जुड़ें या सत्यापित ईमेल से रिकॉर्ड जोड़ने के लिए आशा कार्यकर्ता से कहें।',
    'Create your own health record or ask an ASHA Worker to link a record using this verified email.':
        'अपना स्वास्थ्य रिकॉर्ड बनाएँ या सत्यापित ईमेल से रिकॉर्ड जोड़ने के लिए आशा कार्यकर्ता से कहें।',
    'Email is required': 'ईमेल आवश्यक है',
    'Enter a valid email address': 'मान्य ईमेल पता दर्ज करें',
    'years': 'वर्ष',
    'Synced {count} record(s) with the server.':
        'सर्वर से {count} रिकॉर्ड सिंक हुए।',
  };
}

class AppLanguageScope extends InheritedNotifier<AppLanguage> {
  const AppLanguageScope(
      {super.key, required AppLanguage notifier, required super.child})
      : super(notifier: notifier);
  static AppLanguage of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppLanguageScope>();
    assert(scope != null, 'AppLanguageScope not found');
    return scope!.notifier!;
  }

  /// Registers the current widget as a language-change dependent when the app
  /// scope is present, while keeping isolated widget tests usable.
  static AppLanguage? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLanguageScope>()?.notifier;
}
