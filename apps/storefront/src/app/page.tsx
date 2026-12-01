import type { Metadata } from 'next';
import HomeView from './home-view';

export const metadata: Metadata = {
  title: 'LUNZERA — تسوّق أزياء ولوازم أصلية',
  description:
    'الصفحة الرئيسية لمتجر LUNZERA: عروض حصرية، تصنيفات متنوعة، الأكثر مبيعاً ووصل حديثاً — الدفع عند الاستلام والتوصيل السريع.',
  openGraph: {
    title: 'LUNZERA — تسوّق أزياء ولوازم أصلية',
    description: 'عروض حصرية و الأكثر مبيعاً ووصل حديثاً — الدفع عند الاستلام.',
  },
};

export default function HomePage() {
  return <HomeView />;
}
