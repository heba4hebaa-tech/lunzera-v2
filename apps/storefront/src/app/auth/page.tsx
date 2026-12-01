import type { Metadata } from 'next';
import AuthView from './auth-view';

export const metadata: Metadata = {
  title: 'تسجيل الدخول',
  description:
    'سجّل دخولك أو أنشئ حساباً جديداً في LUNZERA — دخول بكلمة المرور أو رمز OTP السريع.',
};

export default function AuthPage() {
  return <AuthView />;
}
