import type { Metadata } from 'next';
import OrdersView from './orders-view';

export const metadata: Metadata = {
  title: 'طلباتي',
  description: 'عرض جميع طلباتك في LUNZERA مع حالاتها وإجمالياتها وروابط التتبع.',
};

export default function OrdersPage() {
  return <OrdersView />;
}
