# بناء التطبيق على كمبيوترك (ويندوز)

تُنفَّذ مرة واحدة وتأخذ ساعة تقريباً، أغلبها انتظار للتنزيل. تحتاج مساحة 15 جيجا تقريباً على القرص C.

> كل الأوامر تُكتب في **PowerShell**: اضغط زر ويندوز، اكتب `PowerShell`، ثم افتحه.
> بعد كل تثبيت **أغلق PowerShell وافتحه من جديد** حتى يتعرّف على الأداة الجديدة.

---

## 1) Git
1. نزّل من https://git-scm.com/download/win وثبّته، واضغط Next في كل الشاشات.
2. تحقّق في PowerShell: `git --version` يجب أن يظهر رقم إصدار.

## 2) GitHub Desktop (للمزامنة مع GitHub)
1. نزّل من https://desktop.github.com وثبّته، ثم سجّل الدخول بحساب GitHub.
2. اختر **File ← Clone repository** ثم ابحث عن `my-finance`.
3. في خانة Local path اكتب: `C:\dev\my-finance` ثم اضغط **Clone**.

> لا تضع المشروع في مسار فيه مسافات أو حروف عربية، مثل «سطح المكتب».

## 3) Android Studio
1. نزّل من https://developer.android.com/studio وثبّته بالخيارات الافتراضية.
2. افتحه أول مرة واختر **Standard**، ثم اتركه ينزّل ملفات أندرويد (10–20 دقيقة).
3. من شاشة البداية اختر **More Actions ← SDK Manager** ثم تبويب **SDK Tools**.
4. ضع علامة على **Android SDK Command-line Tools (latest)** واضغط **Apply**.

## 4) Flutter
1. نزّل Flutter لويندوز من https://docs.flutter.dev/install/archive، واختر الإصدار **3.47.9** من قائمة Stable.
2. فك الضغط إلى `C:\dev\flutter`، بحيث يكون الملف `C:\dev\flutter\bin\flutter.bat` موجوداً.
3. أضفه إلى المسار:
   - اضغط زر ويندوز واكتب «متغيرات البيئة» أو `environment variables`، ثم افتح **Edit environment variables for your account**.
   - اختر **Path** ثم **Edit** ثم **New**، واكتب `C:\dev\flutter\bin`، واضغط OK.
4. أغلق PowerShell وافتحه من جديد، ثم شغّل:
   ```
   flutter doctor --android-licenses
   ```
   اضغط `y` ثم Enter على كل سؤال.
5. شغّل `flutter doctor`، ويكفي أن تظهر علامة ✓ بجانب **Flutter** و **Android toolchain**.

## 5) أول تجربة (بدون مفتاح)
```
cd C:\dev\my-finance
flutter test
```
يجب أن تظهر في النهاية عبارة `All tests passed!`.

## 6) مفتاح التوقيع (مهم جداً)
التطبيق على جوالك موقّع بمفتاح ثابت. لو بنيت بدونه فلن يقبل الجوال التحديث إلا بعد حذف التطبيق، وبحذفه تضيع بياناته غير المرفوعة للسحابة.

1. أنشئ المجلد `C:\dev\keys`. لاحظ أنه **خارج** مجلد المشروع، حتى لا يُرفع إلى GitHub أبداً.
2. افتح ملف `github-secrets.txt` الذي أرسلته لك سابقاً، وفيه قيمتان:
   - **الرمز (Password):** احفظه وحده في ملف نصي باسم `C:\dev\keys\password.txt`.
   - **النص الطويل (Base64):** احفظه وحده في ملف باسم `C:\dev\keys\key.txt`.
3. حوّل النص الطويل إلى ملف المفتاح بهذا الأمر في PowerShell:
   ```
   [IO.File]::WriteAllBytes("C:\dev\keys\release.jks", [Convert]::FromBase64String((Get-Content C:\dev\keys\key.txt -Raw).Trim()))
   ```
4. يمكنك الآن حذف `key.txt`. لا ترسل محتويات هذا المجلد لأحد.

## 7) البناء
```
cd C:\dev\my-finance
powershell -ExecutionPolicy Bypass -File .\build-local.ps1
```
- أول مرة يأخذ 5–10 دقائق، وبعدها دقيقة أو اثنتين.
- يظهر الملف على سطح المكتب باسم `my-finance-local.apk`. انقله للجوال بكابل، أو أرسله لنفسك عبر Google Drive أو واتساب، ثم ثبّته فوق النسخة الحالية.

---

## الاستخدام اليومي مع GitHub Desktop
- **قبل أي بناء:** اضغط **Fetch origin** ثم **Pull** لتأخذ آخر تعديلاتي.
- **إن عدّلت شيئاً بنفسك:** اكتب وصفاً قصيراً أسفل اليسار، واضغط **Commit to main** ثم **Push origin**. بعدها يبني GitHub نسخة تلقائياً.
- **إن تعطّل GitHub:** اسحب آخر التعديلات بـ Pull، وابنِ محلياً من الخطوة 7.
