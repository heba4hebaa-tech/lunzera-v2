import type { Metadata } from 'next';
import CheckoutView from './checkout-view';

export const metadata: Metadata = {
  title: 'إتمام الطلب',
  description:
    'أكمل طلبك في LUNZERA: اختر العنوان وموعد التوصيل وطريقة الدفع وأضف كوبون وهدية — الدفع عند الاستلام أو إلكترونياً.',
};

export default function CheckoutPage() {
  return <CheckoutView />;
}
