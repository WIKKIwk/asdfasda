part of 'app_localizations.dart';

extension GoogleAccountText on AppLocalizations {
  String get googleLogin => _t('Google orqali kirish', 'Sign in with Google',
      'Войти через Google', 'Google کے ذریعے سائن ان کریں');
  String get googleAccount =>
      _t('Google hisobi', 'Google Account', 'Аккаунт Google', 'Google اکاؤنٹ');
  String get googleLink => _t('Ulash', 'Link', 'Привязать', 'منسلک کریں');
  String get googleReplace =>
      _t('Almashtirish', 'Replace', 'Заменить', 'تبدیل کریں');
  String get googleRemove => _t('Uzish', 'Unlink', 'Отвязать', 'منقطع کریں');
  String get googleChoose => _t('Profilni tanlang', 'Choose a profile',
      'Выберите профиль', 'پروفائل منتخب کریں');
  String get googleCode => _t('Joriy kirish kodi', 'Current access code',
      'Текущий код входа', 'موجودہ لاگ ان کوڈ');
  String get googleOptional => _t(
      'Telefon va kod orqali ham kira olasiz.',
      'You can still use your phone and code.',
      'Вход по телефону и коду останется доступен.',
      'آپ فون اور کوڈ سے بھی سائن ان کر سکتے ہیں۔');
  String googleProblem(String code) => switch (code) {
        'google_not_linked' => _t(
            'Bu Google hisobiga faol profil ulanmagan. Telefon va kod bilan kiring va profil sozlamalarida Google hisobini ulang.',
            'No active profile is linked. Sign in with your phone and code, then link Google in profile settings.',
            'Нет привязанного активного профиля. Войдите по телефону и коду и привяжите Google в настройках профиля.',
            'کوئی فعال پروفائل منسلک نہیں۔ فون اور کوڈ سے سائن ان کرکے پروفائل کی ترتیبات میں Google منسلک کریں۔'),
        'google_code_required' => _t(
            'Joriy kirish kodini tekshiring.',
            'Check your current access code.',
            'Проверьте текущий код входа.',
            'موجودہ کوڈ چیک کریں۔'),
        'google_link_changed' => _t(
            'Bog‘lanish o‘zgardi. Qayta tekshiring.',
            'The link changed. Check again.',
            'Привязка изменилась. Проверьте снова.',
            'لنک تبدیل ہو گیا ہے۔ دوبارہ چیک کریں۔'),
        'too_many' => _t(
            'Urinishlar ko‘p. Keyinroq qayta urining.',
            'Too many attempts. Try again later.',
            'Слишком много попыток. Повторите позже.',
            'کوششیں زیادہ ہو گئیں۔ بعد میں دوبارہ کوشش کریں۔'),
        _ => _t(
            'Google hisobini tekshirib bo‘lmadi. Qayta urining yoki telefon va kod bilan kiring.',
            'Could not verify Google Account. Retry or use your phone and code.',
            'Не удалось проверить аккаунт Google. Повторите попытку или войдите по телефону и коду.',
            'Google اکاؤنٹ کی تصدیق نہیں ہوئی۔ دوبارہ کوشش کریں یا فون اور کوڈ استعمال کریں۔'),
      };
}
