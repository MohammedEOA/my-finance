# إعداد البريد في Supabase (للتسجيل واسترجاع الرمز)

1. **ملف التحديث**: SQL Editor ← الصق محتوى `supabase/update-2-extras.sql` ← Run.
2. **خادم البريد (SMTP)** — بريد Supabase المجاني لا يرسل إلا لأعضاء الفريق وبحد ضئيل، لذا نستخدم Gmail:
   - فعّل «التحقق بخطوتين» في حساب Google، ثم أنشئ «كلمة مرور للتطبيقات» من https://myaccount.google.com/apppasswords
   - Supabase ← Authentication ← Emails ← SMTP Settings ← Enable Custom SMTP:
     - Sender email: بريدك في Gmail — Sender name: مالي
     - Host: `smtp.gmail.com` — Port: `587`
     - Username: بريدك في Gmail — Password: كلمة مرور التطبيقات (16 حرفاً)
3. **قوالب الرسائل** (Authentication ← Emails ← Templates):
   - **Reset Password**: العنوان `كود استرجاع الرمز - مالي` والنص:
     `<p>كود استرجاع الرمز السري: <b>{{ .Token }}</b></p><p>إن لم تطلبه فتجاهل هذه الرسالة.</p>`
   - **Change Email Address**: العنوان `تأكيد بريد الاسترجاع - مالي` والنص:
     `<p>كود تأكيد البريد: <b>{{ .Token }}</b></p>`
4. Authentication ← Sign In / Providers ← Email: أطفئ **Secure email change** (حتى يكفي كود واحد للبريد الجديد)، واترك **Confirm email** مطفأً.
