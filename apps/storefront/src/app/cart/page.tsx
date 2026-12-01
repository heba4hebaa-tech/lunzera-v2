import type { Metadata } from 'next';
import CartView from './cart-view';

export const metadata: Metadata = {
  title: 'سلة التسوق',
  description: 'راجع منتجات سلة تسوقك في LUNZERA وعدّل الكميات قبل إتمام الطلب.',
};

export default function CartPage() {
  return <CartView />;
}
