import type { Metadata } from 'next';
import SuccessView from './success-view';

export const metadata: Metadata = {
  title: 'تم استلام طلبك',
  description: 'شكراً لك — تم إنشاء طلبك في LUNZERA بنجاح.',
  robots: { index: false },
};

export default function CheckoutSuccessPage() {
  return <SuccessView />;
}
