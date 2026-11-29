# LUNZERA V0.92 — النسخة المستقلة v2

هذه نسخة مستقلة تماماً عن النسخة الأولى (`lunzera-v092`)، بمستودع وقاعدة بيانات وخدمات Render خاصة بها. النسخة القديمة ما زالت تعمل ولم تُمسّ.

## الروابط

| المكوّن | الرابط |
|---|---|
| API | https://lunzera-api-v2.onrender.com |
| لوحة الإدارة | https://lunzera-admin-v2.onrender.com |
| تغيير كلمة المرور | https://lunzera-admin-v2.onrender.com/change-password/ |
| المستودع | https://github.com/heba4hebaa-tech/lunzera-v2 |
| Neon | قاعدة `lunzera_v2` داخل نفس مشروع Neon |

## الدخول

لا حاجة إلى إدخال JWT يدوياً. سجّل الدخول من الصفحة الرئيسية للوحة بالإيميل وكلمة المرور، ويُحفظ الرمز تلقائياً في المتصفح ويُستخدم في باقي الصفحات.

### بيانات افتراضية

| الدور | البريد | كلمة المرور |
|---|---|---|
| admin | `admin@lunzera.app` | `Admin@2026` |
| staff | `staff@lunzera.app` | `Staff@2026` |
| courier | `courier@lunzera.app` | `Courier@2026` |
| customer | `customer@lunzera.app` | `Customer@2026` |

لتغيير كلمة المرور: افتح `/change-password/`، أدخل الحالية والجديدة (10 أحرف على الأقل) والتأكيد.

## ملاحظات

- الخدمة المجانية تنام بعد ~15 دقيقة بلا حركة؛ أول طلب قد يستغرق ~50 ثانية.
- لوحة الإدارة موقع ثابت على Render (صفر ساعات إطلاق).
- سكربتات التهيئة في `services/api/scripts/`: `create-db.mjs`، `migrate.mjs`، `seed-users.mjs`، `seed-demo.mjs`.
- ملفات APK في `releases/` (غير متتبعة بواسطة Git) ومبنية برابط API الخاص بـ v2.
