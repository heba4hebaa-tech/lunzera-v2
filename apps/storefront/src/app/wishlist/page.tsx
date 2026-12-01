import type { Metadata } from 'next';
import WishlistView from './wishlist-view';

export const metadata: Metadata = {
  title: 'المفضلة',
  description: 'قائمة منتجاتك المفضلة في LUNZERA — انقلها للسلة بضغطة واحدة.',
};

export default function WishlistPage() {
  return <WishlistView />;
}
