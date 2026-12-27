class AppStrings {
  final bool isArabic;

  const AppStrings(this.isArabic);

  String get appName => isArabic ? 'نت ماستر' : 'NetMaster';
  String get unavailable => isArabic ? 'غير متاح' : 'Unavailable';

  // Navigation
  String get navDashboard => isArabic ? 'الرئيسية' : 'Home';
  String get navDevices => isArabic ? 'الأجهزة' : 'Devices';
  String get navWifi => isArabic ? 'الواي فاي' : 'Wi-Fi';
  String get navHealth => isArabic ? 'جودة الخط' : 'Line';
  String get navRouters => isArabic ? 'الراوترات' : 'Routers';

  // Empty / Onboarding State
  String get welcomeTitle => isArabic ? 'أضف راوترك للبدء' : 'Add Your Router to Start';
  String get welcomeDesc => isArabic
      ? 'اتصل بشبكة الواي فاي في البيت، ثم أضف بيانات راوترك الحقيقي للتحكم في الأجهزة والواي فاي وجودة الخط. كلمة المرور تُحفظ مشفرة على جهازك فقط.'
      : 'Connect to your home Wi-Fi, then add your real router to manage devices, Wi-Fi, and line health. Passwords are stored encrypted on your device only.';
  String get addRealRouter => isArabic ? 'إضافة راوتر حقيقي' : 'Add Real Router';
  String get tryDemoMode => isArabic ? 'تجربة التطبيق ببيانات وهمية (وضع تجريبي)' : 'Try Demo Mode (Simulated Data)';
  String get demoBannerNote => isArabic
      ? 'وضع تجريبي: الأرقام المعروضة هنا افتراضية للتجربة وليست من راوتر حقيقي.'
      : 'Demo Mode: Numbers shown here are simulated, not from a real router.';

  // Dashboard (Simple)
  String get connected => isArabic ? 'الراوتر متصل' : 'Router Connected';
  String get demoMode => isArabic ? 'وضع تجريبي' : 'Demo Mode';
  String get disconnected => isArabic ? 'غير متصل بالراوتر' : 'Router Disconnected';
  String get connectedDevices => isArabic ? 'الأجهزة المتصلة' : 'Connected Devices';
  String get connectedDevicesHint =>
      isArabic ? 'عدد الموبايلات والأجهزة الشغالة على الشبكة حالياً' : 'Phones and devices currently active on your network';
  String get manageDevicesBtn => isArabic ? 'إدارة الأجهزة' : 'Manage Devices';
  String get wifiSettingsBtn => isArabic ? 'إعدادات الواي فاي' : 'Wi-Fi Settings';
  String get retryConnect => isArabic ? 'إعادة المحاولة' : 'Retry Connection';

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
      ? 'ملاحظة: هذا الراوتر لا يدعم تحديد السرعة لكل جهاز من التطبيق حالياً.'
      : 'Note: Per-device speed limiting is not supported by this router driver.';
  String get actionFailed => isArabic ? 'تعذر تنفيذ الأمر على الراوتر' : 'Could not apply action on the router';
  String get noDevicesFound => isArabic ? 'لا توجد أجهزة مطابقة' : 'No matching devices found';

  // Wi-Fi
  String get wifiSettings => isArabic ? 'إعدادات الواي فاي' : 'Wi-Fi Settings';
  String get wifiLoadFailedTitle =>
      isArabic ? 'تعذر قراءة إعدادات الواي فاي الحالية من الراوتر' : 'Could not read current Wi-Fi settings from router';
  String get wifiLoadFailedDesc => isArabic
      ? 'لم نتمكن من سحب اسم الشبكة وكلمة المرور من الراوتر، لذلك لا نعرض بيانات افتراضية. يمكنك إعادة المحاولة أو فتح صفحة الراوتر الرسمية.'
      : 'We could not fetch your current SSID and password from the router, so no placeholder values are shown. Retry or open the official Admin Panel.';
  String get retryRead => isArabic ? 'إعادة القراءة من الراوتر' : 'Retry Reading from Router';
  String get mainWifi24 => isArabic ? 'الشبكة الرئيسية 2.4 GHz' : 'Main Network 2.4 GHz';
  String get mainWifi5 => isArabic ? 'الشبكة السريعة 5 GHz' : 'High-Speed 5 GHz';
  String get guestWifi => isArabic ? 'شبكة الضيوف (Guest Wi-Fi)' : 'Guest Wi-Fi Network';
  String get ssidLabel => isArabic ? 'اسم الشبكة (SSID)' : 'Network Name (SSID)';
  String get passwordLabel => isArabic ? 'كلمة المرور' : 'Password';
  String get hideSsid => isArabic ? 'إخفاء الشبكة' : 'Hide SSID';
  String get guestSpeedCap => isArabic ? 'السرعة القصوى للضيوف' : 'Guest Speed Cap';
  String get showQrCode => isArabic ? 'عرض باركود الاتصال (QR)' : 'Show Wi-Fi QR Code';
  String get scanToConnect => isArabic ? 'امسح الكود بكاميرا الموبايل للاتصال مباشرة' : 'Scan with phone camera to connect instantly';
  String get applyWifi => isArabic ? 'حفظ على الراوتر' : 'Save to Router';
  String get wifiUpdated => isArabic ? 'تم تحديث إعدادات الواي فاي بنجاح' : 'Wi-Fi settings updated successfully';

  // Line Health & Metric Explanations
  String get lineHealth => isArabic ? 'جودة الخط والإشارة' : 'Line & Signal Health';
  String get ftthOptical => isArabic ? 'قراءات الفايبر الضوئي (FTTH)' : 'FTTH Optical Diagnostics';
  String get vdslMetrics => isArabic ? 'قراءات خط VDSL' : 'VDSL Line Diagnostics';
  String get cellularMetrics => isArabic ? 'إشارة برج 5G / 4G' : '5G / 4G Cellular Signal';
  String get opticalRx => isArabic ? 'قوة استقبال الفايبر (RX)' : 'Optical RX Power';
  String get opticalRxHint =>
      isArabic ? 'الطبيعي بين -8 و -25 dBm؛ لو أقل من -27 سلك الفايبر ضعيف' : 'Healthy between -8 and -25 dBm; weaker below -27';
  String get opticalTx => isArabic ? 'قوة إرسال الفايبر (TX)' : 'Optical TX Power';
  String get opticalTxHint =>
      isArabic ? 'قوة إرسال الراوتر للشركة (الطبيعي بين 0.5 و 5 dBm)' : 'Router transmit power to ISP (normal 0.5 to 5 dBm)';
  String get temperature => isArabic ? 'حرارة الراوتر' : 'ONT Temperature';
  String get temperatureHint =>
      isArabic ? 'درجة حرارة الجهاز الداخلية (الطبيعي أقل من 65 درجة)' : 'Internal router temperature (normal below 65°C)';
  String get snrMargin => isArabic ? 'ثبات الخط (SNR)' : 'SNR Margin';
  String get snrHint => isArabic ? 'فوق 10 dB يعني خط مستقر بدون تقطيع' : 'Above 10 dB means a stable line without drops';
  String get attenuation => isArabic ? 'ضعف الخط (Attenuation)' : 'Line Attenuation';
  String get attenuationHint => isArabic ? 'كل ما قل الرقم كان السلك أقرب وأجود' : 'Lower number means a cleaner, shorter cable';
  String get syncRate => isArabic ? 'السرعة الفعلية للخط' : 'Actual Sync Rate';
  String get syncRateHint => isArabic ? 'السرعة الواصلة فعلياً للراوتر من الشركة' : 'Speed currently synced from your ISP';
  String get maxRate => isArabic ? 'أقصى سرعة يتحملها الخط' : 'Max Attainable Rate';
  String get maxRateHint => isArabic ? 'أعلى سرعة يقدر سلك التليفون يتحملها' : 'Maximum speed your copper line can handle';
  String get rsrpHint => isArabic ? 'قوة إشارة برج الـ 5G (فوق -90 ممتاز)' : '5G tower signal strength (above -90 is strong)';
  String get sinrHint => isArabic ? 'صفاء الإشارة بدون تشويش (فوق 13 ممتاز)' : 'Signal clarity vs noise (above 13 is strong)';
  String get rsrqHint => isArabic ? 'جودة الإشارة تحت الضغط (قريب من -10 جيد)' : 'Signal quality under load (near -10 is good)';

  String get speedTest => isArabic ? 'اختبار سرعة الإنترنت' : 'Internet Speed Test';
  String get runSpeedTest => isArabic ? 'ابدأ قياس السرعة والبنج' : 'Start Speed & Ping Test';
  String get testing => isArabic ? 'جاري القياس...' : 'Testing...';
  String get ping => isArabic ? 'البنج (Ping)' : 'Ping';
  String get pingHint => isArabic ? 'زمن الاستجابة؛ أقل من 30 ms ممتاز للألعاب' : 'Response delay; under 30 ms is great for gaming';
  String get download => isArabic ? 'التحميل' : 'Download';
  String get downloadHint => isArabic ? 'سرعة تنزيل الفيديوهات والملفات' : 'Speed for streaming and downloading files';
  String get upload => isArabic ? 'الرفع' : 'Upload';
  String get uploadHint => isArabic ? 'سرعة إرسال الملفات ومكالمات الفيديو' : 'Speed for sending files and video calls';
  String get speedTestFailed => isArabic ? 'تعذر إتمام اختبار السرعة — تأكد من وجود إنترنت' : 'Speed test failed — check your internet connection';
  String get smsInbox => isArabic ? 'رسائل الشريحة (SMS)' : 'SIM SMS Inbox';
  String get uptime => isArabic ? 'مدة التشغيل' : 'Uptime';

  // Routers
  String get myRouters => isArabic ? 'الراوترات المحفوظة' : 'Saved Routers';
  String get addRouter => isArabic ? 'إضافة راوتر' : 'Add Router';
  String get autoDetect => isArabic ? 'اكتشاف تلقائي' : 'Auto-Detect';
  String get routerName => isArabic ? 'اسم المكان (مثلاً: بيت الرياض)' : 'Profile Name (e.g. Riyadh Home)';
  String get routerModel => isArabic ? 'نوع / موديل الراوتر' : 'Router Model / Driver';
  String get gatewayIp => isArabic ? 'عنوان الراوتر (Gateway IP)' : 'Router Gateway IP';
  String get username => isArabic ? 'اسم المستخدم' : 'Username';
  String get country => isArabic ? 'شركة الاتصالات (ISP)' : 'ISP Name';
  String get connect => isArabic ? 'اتصال' : 'Connect';
  String get active => isArabic ? 'نشط' : 'Active';
  String get adminPanel => isArabic ? 'صفحة الراوتر الرسمية' : 'Official Admin Panel';
  String get rebootRouter => isArabic ? 'إعادة تشغيل الراوتر' : 'Reboot Router';
  String get confirmRebootTitle => isArabic ? 'إعادة تشغيل الراوتر؟' : 'Reboot Router?';
  String get confirmRebootMsg => isArabic
      ? 'سينقطع الإنترنت لمدة 1–2 دقيقة حتى يعيد الراوتر التشغيل.'
      : 'Internet will disconnect for 1–2 minutes while the router restarts.';
  String get cancel => isArabic ? 'إلغاء' : 'Cancel';
  String get confirm => isArabic ? 'تأكيد' : 'Confirm';
  String get rebootSent => isArabic ? 'تم إرسال أمر إعادة التشغيل' : 'Reboot command sent';
  String get language => isArabic ? 'اللغة' : 'Language';
}
