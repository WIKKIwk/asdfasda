part of 'app_localizations.dart';

extension WipAuditText on AppLocalizations {
  String get wipVoidTitle => _t('Rulonni bekor qilish', 'Cancel roll',
      'Отменить рулон', 'رول منسوخ کریں');
  String get wipKeep =>
      _t('Qoldirish', 'Keep roll', 'Оставить', 'برقرار رکھیں');
  String get wipReason => _t('Bekor qilish sababi', 'Reason for cancellation',
      'Причина отмены', 'منسوخی کی وجہ');
  String get wipCancelled => _t('Rulon bekor qilindi', 'Roll cancelled',
      'Рулон отменён', 'رول منسوخ کر دیا گیا');
  String get wipUnknownResult => _t(
      'Javob olinmadi. Rulon holatini va tarixni tekshiring.',
      'No reply. Check the roll status and history.',
      'Нет ответа. Проверьте статус рулона и историю.',
      'جواب نہیں ملا۔ رول کی حالت اور تاریخ دیکھیں۔');
  String get wipAuditHeading => _t('Bekor qilingan rulonlar', 'Cancelled rolls',
      'Отменённые рулоны', 'منسوخ شدہ رولز');
  String get wipAuditEarlier => _t('Oldingi yozuvlar', 'Older entries',
      'Более ранние записи', 'پچھلے اندراجات');
  String get wipAuditSource => _t('Amal manbasi', 'Action source',
      'Источник действия', 'کارروائی کا ذریعہ');
  String get wipAuditPress => _t('Rulonni uzoq bosish', 'Long press on roll',
      'Долгое нажатие на рулон', 'رول کو دیر تک دبانا');
  String get wipAuditConfirmed => _t('Tasdiq yuborilgan', 'Confirmation sent',
      'Подтверждение отправлено', 'تصدیق بھیجی گئی');
  String get wipAuditActor => _t('Akkaunt', 'Account', 'Аккаунт', 'اکاؤنٹ');
  String get wipAuditDevice => _t('Qurilma', 'Device', 'Устройство', 'آلہ');
  String get wipAuditVersion =>
      _t('Ilova versiyasi', 'App version', 'Версия приложения', 'ایپ کا ورژن');
  String get wipAuditStatus => _t('Holat', 'Status', 'Статус', 'حالت');
  String get wipAuditRequest =>
      _t('So‘rov ID', 'Request ID', 'ID запроса', 'درخواست کی شناخت');
  String get wipAuditAction =>
      _t('Amal ID', 'Action ID', 'ID действия', 'کارروائی کی شناخت');
  String get wipAuditSession =>
      _t('Sessiya ID', 'Session ID', 'ID сеанса', 'سیشن کی شناخت');
  String get wipAuditRoll =>
      _t('Rulon ID', 'Roll ID', 'ID рулона', 'رول کی شناخت');
  String get wipAuditOrder =>
      _t('Buyurtma ID', 'Order ID', 'ID заказа', 'آرڈر کی شناخت');
}
