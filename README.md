# NetMaster Router Control (APK)

تطبيق أندرويد احترافي للتحكم الكامل في راوترات الإنترنت في **السعودية (STC / Mobily / Zain)** و **مصر (WE / Vodafone / Orange / Etisalat)** مع دعم خاص لـ:
- `Huawei EG8145V5 / HG8245` (FTTH)
- `DZS ZNID GPON` (FTTH)
- `ZTE ZXHN H168N / H188A` (WE VDSL)
- `Huawei HG630 / DG8045` (WE VDSL)
- `Huawei / Brovi 5G CPE` (`H122 / H155 / B535`) & `ZTE 5G` (`MC801A / MC888`)
- `TP-Link` + فاحص شبكة شامل لأي راوتر

---

## تحميل أحدث نسخة APK تلقائياً على موبايلك

كل ما تعدّل الكود وتعمل `git push` على فرع `main`، يقوم **GitHub Actions** تلقائياً بـ:
1. تشغيل الاختبارات (`flutter test`).
2. بناء ملف الـ APK النهائي (`flutter build apk --release`).
3. رفعه وتحديثه تلقائياً على نفس الرابط الثابت ده عشان تنزله على موبايلك مباشرة في أي وقت:

**الرابط المباشر الدائم لأحدث APK:**
https://github.com/abdo-beialy/netmaster-router-apk/releases/download/latest/NetMaster-latest.apk

**صفحة الإصدارات (Releases):**
https://github.com/abdo-beialy/netmaster-router-apk/releases/tag/latest

---

## خطوات التعديل والبناء التلقائي

1. عدّل أي ملف داخل مجلد `lib/`.
2. ارفع التعديل على GitHub:
   ```bash
   git add .
   git commit -m "Update router controls"
   git push origin main
   ```
3. خلال 2–3 دقائق ستجد **GitHub Actions** أنهى بناء الـ APK الجديد، وتقدر تنزله فوراً من الرابط المباشر أعلاه على موبايلك!

## البناء المحلي (بضغطة واحدة)
لو حابب تبني الـ APK محلياً على جهازك:
```bash
chmod +x build_apk.sh
./build_apk.sh
```
ستجد الملف الجاهز في `releases/NetMaster-latest.apk`.
