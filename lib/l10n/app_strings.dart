class AppStrings {
  final bool isArabic;

  const AppStrings(this.isArabic);

  String get appName => isArabic ? 'نت ماستر' : 'NetMaster';
  String get appSubtitle => isArabic ? 'التحكم الكامل في راوترك' : 'Complete Router Control';

  // Navigation
  String get navDashboard => isArabic ? 'الرئيسية' : 'Home';
  String get navDevices => isArabic ? 'الأجهزة' : 'Devices';
  String get navWifi => isArabic ? 'الواي فاي' : 'Wi-Fi';
  String get navHealth => isArabic ? 'جودة الخط' : 'Line';
  String get navRouters => isArabic ? 'الراوترات' : 'Routers';

  // Dashboard
  String get connected => isArabic ? 'متصل' : 'Connected';
  String get demoMode => isArabic ? 'وضع تجريبي' : 'Demo Mode';
  String get disconnected => isArabic ? 'غير متصل' : 'Disconnected';
  String get connectedDevices => isArabic ? 'الأجهزة المتصلة' : 'Connected Devices';
  String get blockedDevices => isArabic ? 'المحظورة' : 'Blocked';
  String get download => isArabic ? 'التحميل' : 'Download';
  String get upload => isArabic ? 'الرفع' : 'Upload';
  String get quickActions => isArabic ? 'إجراءات سريعة' : 'Quick Actions';
  String get scanNetwork => isArabic ? 'فحص الشبكة' : 'Scan Network';
  String get guestQr => isArabic ? 'QR الضيوف' : 'Guest QR';
  String get adminPanel => isArabic ? 'لوحة الراوتر' : 'Admin Panel';
  String get rebootRouter => isArabic ? 'إعادة تشغيل' : 'Reboot';
  String get speedTest => isArabic ? 'قياس السرعة' : 'Speed Test';
  String get intruderAlertTitle => isArabic ? 'تنبيه: أجهزة جديدة غير معروفة!' : 'Alert: Unknown Devices Detected!';
  String get intruderAlertBody => isArabic
      ? 'تم اكتشاف أجهزة جديدة متصلة بالشبكة لم يتم توثيقها بعد.'
      : 'New untrusted devices joined your network.';
  String get reviewNow => isArabic ? 'مراجعة الآن' : 'Review';
  String get recentDevices => isArabic ? 'أكثر الأجهزة استهلاكاً' : 'Top Active Devices';
  String get viewAll => isArabic ? 'عرض الكل' : 'View All';
  String get uptime => isArabic ? 'مدة التشغيل' : 'Uptime';
  String get gateway => isArabic ? 'بوابة الراوتر' : 'Gateway';

  // Devices
  String get searchDevices => isArabic ? 'ابحث باسم الجهاز أو IP أو MAC...' : 'Search by name, IP, or MAC...';
  String get filterAll => isArabic ? 'الكل' : 'All';
  String get filterOnline => isArabic ? 'متصل' : 'Online';
  String get filterBlocked => isArabic ? 'محظور' : 'Blocked';
  String get filterUnknown => isArabic ? 'غريب' : 'Unknown';
  String get block => isArabic ? 'حظر' : 'Block';
  String get unblock => isArabic ? 'فك الحظر' : 'Unblock';
  String get blocked => isArabic ? 'محظور' : 'Blocked';
  String get trusted => isArabic ? 'موثوق' : 'Trusted';
  String get untrusted => isArabic ? 'غير موثوق' : 'Unknown';
  String get markTrusted => isArabic ? 'توثيق الجهاز' : 'Trust Device';
  String get removeTrust => isArabic ? 'إزالة التوثيق' : 'Untrust';
  String get speedLimit => isArabic ? 'تحديد السرعة (QoS)' : 'Speed Limit (QoS)';
  String get downloadLimit => isArabic ? 'حد التحميل' : 'Download Limit';
  String get uploadLimit => isArabic ? 'حد الرفع' : 'Upload Limit';
  String get unlimited => isArabic ? 'غير محدود' : 'Unlimited';
  String get parentalSchedule => isArabic ? 'جدولة وقت الإنترنت' : 'Parental Schedule';
  String get scheduleDesc => isArabic ? 'حظر الإنترنت تلقائياً في هذه الفترة' : 'Auto-block internet during this window';
  String get fromTime => isArabic ? 'من الساعة' : 'From';
  String get toTime => isArabic ? 'إلى الساعة' : 'To';
  String get deviceName => isArabic ? 'اسم الجهاز المخصص' : 'Custom Device Name';
  String get saveChanges => isArabic ? 'حفظ التغييرات' : 'Save Changes';
  String get qosNotSupportedNote => isArabic
      ? 'ملاحظة: هذا الموديل قد لا يدعم تحديد السرعة لكل جهاز من الفيرموير، يمكنك استخدام الحظر أو شبكة الضيوف.'
      : 'Note: This router firmware may not expose per-device QoS; you can still block or throttle Guest Wi-Fi.';
  String get noDevicesFound => isArabic ? 'لا توجد أجهزة مطابقة' : 'No matching devices found';

  // Wi-Fi
  String get wifiSettings => isArabic ? 'إعدادات الواي فاي' : 'Wi-Fi Settings';
  String get mainWifi24 => isArabic ? 'الشبكة الرئيسية 2.4 GHz' : 'Main Network 2.4 GHz';
  String get mainWifi5 => isArabic ? 'الشبكة السريعة 5 GHz' : 'High-Speed 5 GHz';
  String get guestWifi => isArabic ? 'شبكة الضيوف (Guest Wi-Fi)' : 'Guest Wi-Fi Network';
  String get ssidLabel => isArabic ? 'اسم الشبكة (SSID)' : 'Network Name (SSID)';
  String get passwordLabel => isArabic ? 'كلمة المرور' : 'Password';
  String get hideSsid => isArabic ? 'إخفاء الشبكة' : 'Hide SSID';
  String get guestSpeedCap => isArabic ? 'السرعة القصوى للضيوف' : 'Guest Speed Cap';
  String get showQrCode => isArabic ? 'عرض باركود الاتصال (QR)' : 'Show Wi-Fi QR Code';
  String get scanToConnect => isArabic ? 'امسح الكود بكاميرا الموبايل للاتصال مباشرة' : 'Scan with phone camera to connect instantly';
  String get applyWifi => isArabic ? 'تطبيق إعدادات الواي فاي' : 'Apply Wi-Fi Settings';
  String get wifiUpdated => isArabic ? 'تم تحديث إعدادات الواي فاي بنجاح' : 'Wi-Fi settings updated successfully';

  // Line Health & Tools
  String get lineHealth => isArabic ? 'جودة الخط والإشارة' : 'Line & Signal Health';
  String get ftthOptical => isArabic ? 'قراءات الفايبر الضوئي (FTTH)' : 'FTTH Optical Diagnostics';
  String get vdslMetrics => isArabic ? 'قراءات خط VDSL' : 'VDSL Line Diagnostics';
  String get cellularMetrics => isArabic ? 'إشارة برج 5G / 4G' : '5G / 4G Cellular Signal';
  String get opticalRx => isArabic ? 'قوة الاستقبال (RX)' : 'Optical RX Power';
  String get opticalTx => isArabic ? 'قوة الإرسال (TX)' : 'Optical TX Power';
  String get temperature => isArabic ? 'حرارة الراوتر' : 'ONT Temperature';
  String get snrMargin => isArabic ? 'نسبة الإشارة للتشويش (SNR)' : 'SNR Margin';
  String get attenuation => isArabic ? 'ضعف الخط (Attenuation)' : 'Line Attenuation';
  String get syncRate => isArabic ? 'السرعة الفعلية للخط' : 'Actual Sync Rate';
  String get maxRate => isArabic ? 'أقصى سرعة يتحملها الخط' : 'Max Attainable Rate';
  String get excellent => isArabic ? 'ممتاز' : 'Excellent';
  String get good => isArabic ? 'جيد' : 'Good';
  String get weak => isArabic ? 'ضعيف' : 'Weak';
  String get smsInbox => isArabic ? 'رسائل الشريحة (SMS)' : 'SIM SMS Inbox';
  String get runSpeedTest => isArabic ? 'ابدأ قياس السرعة والبنج' : 'Start Speed & Ping Test';
  String get testing => isArabic ? 'جاري القياس...' : 'Testing...';
  String get ping => isArabic ? 'البنج (Ping)' : 'Ping';

  // Routers
  String get myRouters => isArabic ? 'الراوترات المحفوظة' : 'Saved Routers';
  String get addRouter => isArabic ? 'إضافة راوتر جديد' : 'Add New Router';
  String get autoDetect => isArabic ? 'اكتشاف الراوتر تلقائياً' : 'Auto-Detect Router';
  String get routerName => isArabic ? 'اسم المكان (مثلاً: بيت الرياض)' : 'Profile Name (e.g. Riyadh Home)';
  String get routerModel => isArabic ? 'نوع / موديل الراوتر' : 'Router Model / Driver';
  String get gatewayIp => isArabic ? 'عنوان الراوتر (Gateway IP)' : 'Router Gateway IP';
  String get username => isArabic ? 'اسم المستخدم' : 'Username';
  String get country => isArabic ? 'الدولة / الشركة' : 'Country / ISP';
  String get connect => isArabic ? 'اتصال' : 'Connect';
  String get active => isArabic ? 'نشط حالياً' : 'Active';
  String get openAdminPanel => isArabic ? 'فتح صفحة الراوتر الرسمية' : 'Open Official Admin Panel';
  String get confirmRebootTitle => isArabic ? 'إعادة تشغيل الراوتر؟' : 'Reboot Router?';
  String get confirmRebootMsg => isArabic
      ? 'سينقطع الإنترنت لمدة 1-2 دقيقة حتى يعيد الراوتر التشغيل.'
      : 'Internet will disconnect for 1–2 minutes while the router restarts.';
  String get cancel => isArabic ? 'إلغاء' : 'Cancel';
  String get confirm => isArabic ? 'تأكيد' : 'Confirm';
  String get rebootSent => isArabic ? 'تم إرسال أمر إعادة التشغيل بنجاح' : 'Reboot command sent successfully';
  String get language => isArabic ? 'اللغة' : 'Language';
  String get theme => isArabic ? 'المظهر' : 'Theme';
}
