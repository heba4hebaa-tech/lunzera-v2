import type { Metadata } from 'next';
import OrderDetailView from './order-detail-view';

type Params = { params: Promise<{ id: string }> };

export async function generateMetadata({ params }: Params): Promise<Metadata> {
  const { id } = await params;
  return {
    title: 'تفاصيل الطلب',
    description: 'تابع حالة طلبك في LUNZERA — الجدول الزمني ورتبة الفاتورة والتتبع.',
    robots: { index: false },
  };
}

export default async function OrderDetailPage({ params }: Params) {
  const { id } = await params;
  return <OrderDetailView orderId={id} />;
}
