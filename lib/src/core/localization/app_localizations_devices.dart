part of 'app_localizations.dart';

extension DeviceSessionText on AppLocalizations {
  String get activeDevices => _t(
      'Faol qurilmalar', 'Active devices', 'Активные устройства', 'فعال آلات');
  String get currentDevice =>
      _t('Shu qurilma', 'This device', 'Это устройство', 'یہ آلہ');
  String get currentDeviceSession =>
      _t('Joriy sessiya', 'Current session', 'Текущий сеанс', 'موجودہ سیشن');
  String get deviceUnknown => _t('Noma’lum qurilma', 'Unknown device',
      'Неизвестное устройство', 'نامعلوم آلہ');
  String get deviceName =>
      _t('Qurilma nomi', 'Device name', 'Название устройства', 'آلے کا نام');
  String get deviceNameHint => _t('1–64 ta belgi', '1–64 characters',
      'От 1 до 64 символов', '۱ تا ۶۴ حروف');
  String get signedInAt =>
      _t('Kirish vaqti', 'Signed in', 'Время входа', 'لاگ ان کا وقت');
  String get lastDeviceActivity => _t(
      'Oxirgi faollik', 'Last active', 'Последняя активность', 'آخری سرگرمی');
  String get endSession =>
      _t('Sessiyani uzish', 'End session', 'Завершить сеанс', 'سیشن ختم کریں');
  String get endDeviceSessions => _t('Qurilmadan chiqarish', 'Sign out device',
      'Выйти на устройстве', 'آلے سے سائن آؤٹ کریں');
  String get endOtherDevices => _t(
      'Boshqa qurilmalardan chiqish',
      'Sign out other devices',
      'Выйти на других устройствах',
      'دیگر آلات سے سائن آؤٹ کریں');
  String get endAllSessions => _t('Barcha sessiyalarni uzish',
      'End all sessions', 'Завершить все сеансы', 'تمام سیشن ختم کریں');
  String get endCurrentWarning => _t(
      'Shu sessiya ham uziladi. Davom etish uchun qayta kiring.',
      'This session will end too. Sign in again to continue.',
      'Этот сеанс тоже завершится. Для продолжения войдите снова.',
      'یہ سیشن بھی ختم ہو جائے گا۔ جاری رکھنے کے لیے دوبارہ سائن ان کریں۔');
  String get endOtherWarning => _t(
      'Faqat shu qurilmadagi sessiyalar qoladi.',
      'Only sessions on this device will remain.',
      'Останутся только сеансы на этом устройстве.',
      'صرف اس آلے کے سیشن برقرار رہیں گے۔');
  String get deviceFailed => _t(
      'Amal natijasini tekshirish uchun ro‘yxatni yangilang.',
      'Refresh the list to check the result.',
      'Обновите список, чтобы проверить результат.',
      'نتیجہ دیکھنے کے لیے فہرست تازہ کریں۔');
}
