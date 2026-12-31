# OBS Studio for iOS (`.ipa`)

تطبيق iOS أصلي بالكامل (مبني بـ **Swift / SwiftUI / AVFoundation / Metal / VideoToolbox / AudioToolbox / ReplayKit**) مستوحى من [obsproject/obs-studio](https://github.com/obsproject/obs-studio) ويحاكي واجهة **OBS Studio** الأصلية بـ **ثيم Yami الداكن الرسمي**، جاهز للتصدير والتثبيت بصيغة **`.ipa`**.

## المميزات (Features)
- **واجهة OBS Studio الأصلية (ثيم Yami الرسمي)**:
  - الوضع الأفقي (Landscape): مطابق تماماً لتخطيط الكمبيوتر ذي النوافذ الخمس السفلية (**Scenes**، **Sources**، **Audio Mixer**، **Scene Transitions**، **Controls**) مع الشريط العلوي وشريط الحالة السفلي.
  - الوضع العمودي (Portrait): متجاوب بالكامل مع أزرار سريعة للبث والتسجيل وتبديل النوافذ.
- **مصادر متعددة وتركيب حي بالـ GPU (CoreImage / Metal)**:
  - كاميرا الآيفون (الخلفية، الأمامية، الواسعة جداً) مع خيار العكس الأفقي.
  - التقاط شاشة الآيفون عبر **ReplayKit**.
  - نصوص مخصصة (Text)، صور من ألبوم الصور (Image)، وخلفيات لونية (Color Source).
  - تحريك وتغيير حجم المصادر مباشرة على نافذة المعاينة بإطار التحديد الأحمر الأصلي لـ OBS.
- **وضع الاستوديو (Studio Mode) والانتقالات (Transitions)**:
  - عرض مزدوج `Preview` و `Program` مع زر `Transition` ومزلاج `T-Bar`، ودعم انتقالات `Fade` و`Cut` و`Slide` و`Swipe`.
- **مازج الصوت الحي (Audio Mixer)**:
  - مؤشرات مستوى صوت ستيريو ثلاثية الألوان (أخضر / أصفر / أحمر) مع ذروة الصوت (Peak Hold) ومقياس dB، وكتم الصوت، ونافذة `Advanced Audio Properties`.
- **التسجيل المحلي (MP4 / MOV)**:
  - تسجيل عالي الجودة بمسرّع الأجهزة (H.264 / HEVC + AAC) مع دعم الإيقاف المؤقت (Pause/Resume) والحفظ في ألبوم الصور وتطبيق الملفات (Files).
- **البث المباشر (RTMP / RTMPS)**:
  - بث مباشر إلى **YouTube Live** و**Twitch** و**Kick** و**Facebook Live** أو أي خادم RTMP/RTMPS مخصص باستخدام تشفير VideoToolbox H.264 وAudioToolbox AAC.

## تحميل ملف `.ipa` وتثبيته على الآيفون
1. افتح صفحة **[Releases](../../releases)** في هذا المستودع وحمّل ملف **`OBSStudioiOS.ipa`** مباشرة (أو من تبويب **Actions** → آخر تشغيل ناجح).
2. ثبّت الملف على الآيفون عبر إحدى أدوات التثبيت المعروفة:
   - **AltStore** أو **SideStore**
   - **Sideloadly** (من الكمبيوتر)
   - **TrollStore** (للأجهزة المدعومة — تثبيت دائم بدون شهادة)
   - **ESign / Feather** (إذا كان لديك شهادة توقيع)

## البناء محلياً على macOS (اختياري)
```bash
brew install xcodegen
xcodegen generate
open OBSStudioiOS.xcodeproj
```
