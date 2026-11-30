# Smart Wheelchair 3D — Flutter Mobile & Tablet App

تطبيق **Flutter** مطوّر للتحكم والمحاكاة ثلاثية الأبعاد للكرسي المتحرك الذكي باستخدام **تتبع بؤبؤ العين وحركة الرأس (Google ML Kit)** والاتصال المباشر بمتحكم **ESP32** عبر **Wi-Fi (HTTP/TCP)** و **Bluetooth BLE** مع مزامنة اختيارية مع سيرفر الحاسوب (`server.ts` / `eye_tracker.py`).

## المميزات الرئيسية

1. **محرك ثلاثي الأبعاد فائق السرعة (Native 60 FPS `CustomPainter`)**:
   - يعرض المجسم التشريحي الحقيقي المستخرج من `public/models/head.glb` (`assets/models/head_wireframe.json` — 1,170 نقطة و 2,430 مثلثاً).
   - 4 أنماط عرض قابلة للتبديل بلمسة واحدة: شبكي نقي، شبكي عمق حيوي، شبكي مظلل، ومجسم حيوي أحادي اللون.
   - حركة تشريحية متصلة للرقبة والرأس مع دوران تفاعلي باللمس وتكبير/تصغير بإصبعين (Orbit & Pinch-Zoom).
   - مقلتا عين ثلاثيتا الأبعاد متحركتان + قزحية سماوية + جفون قابلة للغلق الفوري عند فرملة الرمش + أشعة تتبع نظر (Gaze Rays).
2. **تتبع مباشر على الهاتف بدون حاسوب (Google ML Kit Face Detection)**:
   - يعمل عبر الكاميرا الأمامية للهاتف مع معاينة مصغّرة عائمة (PiP).
   - يستخرج زوايا الرأس (`Pitch`, `Roll`, `Yaw`)، نسبة انفتاح العين لفرملة الأمان (`Deadman Brake` مع فلتر 220ms لتجاهل الرمش الطبيعي السريع)، وإزاحة بؤبؤ العين داخل حدود العين.
3. **اتصال مباشر متعدد القنوات مع ESP32**:
   - **Wi-Fi HTTP REST (Port 80)**: متوافق 100% مع `Chair_WiFi_Full.ino` (`/cmd` و `/status`).
   - **Wi-Fi TCP Socket فوري (Port 81)**: بث منخفض التأخير بصيغ `CMD:F,L:210,R:210,B:0` أو `JSON` أو `Raw Char`.
   - **Bluetooth BLE UART**: بحث واقتران مباشر مع وحدات ESP32 BLE / HM-10.
   - **محاكي داخلي (Loopback)** لاختبار الحزم والمحركات بدون توصيل الهاردوير.
   - **زر طوارئ E-STOP عائم** متاح دائماً بضغطة واحدة.
4. **مزامنة ثنائية الاتجاه مع سيرفر الحاسوب**:
   - استقبال بث OpenCV Python عبر `GET /api/eye-tracking/stream` (SSE).
   - إمكانية بث حركة الهاتف إلى المحاكي ثلاثي الأبعاد على الحاسوب عبر `POST /api/eye-tracking`.

## التشغيل والبناء (Android / iOS)

> تأكد من تثبيت **Flutter 3.24+** و **Dart 3.4+**.

```bash
cd flutter_app

# 1) توليد ملفات المنصات الأصلية (Gradle / Xcode Runner) مع الحفاظ على AndroidManifest و Info.plist المهيّأة
flutter create . --platforms=android,ios --org com.smartwheelchair.app

# 2) تحميل الحزم
flutter pub get

# 3) تشغيل الاختبارات الوحدوية
flutter test

# 4) تشغيل التطبيق على هاتف متصل
flutter run

# 5) بناء ملف APK للإنتاج
flutter build apk --release
```

> **ملاحظة للأندرويد**: إذا أعاد `flutter create` كتابة `minSdkVersion` في `android/app/build.gradle`, اضبط `minSdk = 21` (مطلوب لحزم `google_mlkit_face_detection` و `flutter_blue_plus`) و `compileSdk = 34`.
