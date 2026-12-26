part of 'app_localizations.dart';

extension CredentialText on AppLocalizations {
  String get credentialsTitle => _t('Telefon va parol', 'Phone and password',
      'Телефон и пароль', 'فون اور پاس ورڈ');
  String get showLoginCode => _t('Parolni ko‘rsatish', 'Show password',
      'Показать пароль', 'پاس ورڈ دکھائیں');
  String get hideLoginCode => _t(
      'Parolni yashirish', 'Hide password', 'Скрыть пароль', 'پاس ورڈ چھپائیں');
  String get currentPassword =>
      _t('Joriy parol', 'Current password', 'Текущий пароль', 'موجودہ پاس ورڈ');
  String get newPassword =>
      _t('Yangi parol', 'New password', 'Новый пароль', 'نیا پاس ورڈ');
  String get confirmPassword => _t('Parolni takrorlang', 'Repeat password',
      'Повторите пароль', 'پاس ورڈ دہرائیں');
  String credentialsHint(String prefix) => _t(
      'Faqat raqamni almashtirsangiz, yangi parol maydonlarini bo‘sh qoldiring. Yangi parol uchun $prefix dan keyin 6–16 ta raqam kiriting. Kirishda $prefix bilan birga tering.',
      'Leave both new password fields empty to change only your phone. Enter 6–16 digits after $prefix for a new password. Include $prefix when signing in.',
      'Чтобы изменить только телефон, оставьте поля нового пароля пустыми. Для нового пароля введите 6–16 цифр после $prefix. При входе вводите и $prefix.',
      'صرف فون بدلنے کے لیے نئے پاس ورڈ کے دونوں خانے خالی چھوڑیں۔ نئے پاس ورڈ کے لیے $prefix کے بعد 6–16 ہندسے درج کریں۔ لاگ ان میں $prefix بھی لکھیں۔');
  String get credentialsNotice => _t(
      'O‘zgarishdan keyin boshqa qurilmalarda qayta kirish kerak bo‘ladi.',
      'You’ll need to sign in again on other devices.',
      'На других устройствах потребуется войти заново.',
      'دوسرے آلات پر دوبارہ لاگ ان کرنا ہوگا۔');
  String credentialProblem(String reason) => switch (reason) {
        'current_code_invalid' => _t(
            'Joriy parol noto‘g‘ri.',
            'Incorrect current password.',
            'Неверный текущий пароль.',
            'موجودہ پاس ورڈ غلط ہے۔'),
        'password_mismatch' => _t(
            'Parollar mos kelmadi.',
            'Passwords do not match.',
            'Пароли не совпадают.',
            'پاس ورڈ مماثل نہیں ہیں۔'),
        'invalid_phone' => _t(
            'Telefon raqamini tekshiring.',
            'Check the phone number.',
            'Проверьте номер телефона.',
            'فون نمبر چیک کریں۔'),
        'phone_in_use' => _t(
            'Bu raqam band. Boshqa raqam kiriting.',
            'This number is in use. Enter a different one.',
            'Этот номер занят. Укажите другой.',
            'یہ نمبر پہلے سے زیر استعمال ہے۔ کوئی اور نمبر درج کریں۔'),
        'invalid_new_code' => _t(
            'Boshqa parol tanlang. Belgilangan ikki raqamdan keyin 6–16 ta raqam kiriting.',
            'Choose a different password with 6–16 digits after the prefix.',
            'Выберите другой пароль из 6–16 цифр после префикса.',
            'سابقے کے بعد 6–16 ہندسوں کا مختلف پاس ورڈ منتخب کریں۔'),
        'no_change' => _t(
            'Yangi telefon raqami yoki parol kiriting.',
            'Enter a new phone number or password.',
            'Укажите новый телефон или пароль.',
            'نیا فون نمبر یا پاس ورڈ درج کریں۔'),
        'too_many' => googleProblem('too_many'),
        'credentials_saved_sign_in' => _t(
            'Saqlandi. Yangi ma’lumotlar bilan qayta kiring.',
            'Saved. Sign in again using the updated details.',
            'Сохранено. Войдите заново с новыми данными.',
            'محفوظ ہو گیا۔ نئی معلومات کے ساتھ دوبارہ لاگ ان کریں۔'),
        'session_scope_changed' ||
        'credentials_changed' ||
        'credentials_forbidden' =>
          _t(
              'Hisobni tekshiring va qayta kiring.',
              'Check the account and sign in again.',
              'Проверьте аккаунт и войдите заново.',
              'اکاؤنٹ چیک کریں اور دوبارہ لاگ ان کریں۔'),
        _ => _t(
            'Natijani tasdiqlab bo‘lmadi. Qayta saqlashdan oldin yangi ma’lumotlar bilan kirib ko‘ring.',
            'Could not confirm the change. Try signing in with the new details before saving again.',
            'Изменение не подтверждено. Перед повторной попыткой войдите с новыми данными.',
            'تبدیلی کی تصدیق نہیں ہو سکی۔ دوبارہ محفوظ کرنے سے پہلے نئی معلومات سے لاگ ان کریں۔'),
      };
}
