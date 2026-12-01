import type { Metadata } from 'next';
import ProductsView from './products-view';

export const metadata: Metadata = {
  title: 'كل المنتجات',
  description:
    'تصفح جميع منتجات LUNZERA مع فلاتر البحث والسعر والتصنيف والترتيب — بحث فوري وتوفير كامل.',
  openGraph: {
    title: 'كل المنتجات | LUNZERA',
    description: 'تصفح منتجات LUNZERA مع فلاتر بحث وسعر وترتيب.',
  },
};

export default function ProductsPage() {
  return <ProductsView />;
}
