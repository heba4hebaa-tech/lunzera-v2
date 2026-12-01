// أنواع مشتركة للواجهة (مطابقة لاستجابات الـAPI في services/api).

export type ProductImage = string | { url?: string; media_url?: string };

export type Product = {
  id: string;
  nameAr: string;
  nameEn?: string | null;
  descriptionAr?: string | null;
  categoryId?: string | null;
  priceLyd: number;
  compareAtPriceLyd?: number | null;
  images?: ProductImage[];
  colors?: Array<{ nameAr?: string; hex?: string }>;
  sku?: string | null;
};

export type Category = {
  id: string;
  nameAr: string;
  slug?: string | null;
  imageUrl?: string | null;
};

export type Banner = {
  id: string;
  title_ar?: string | null;
  subtitle_ar?: string | null;
  image_url?: string | null;
  target_url?: string | null;
};

export type CartItem = {
  id: string;
  cartKey: string;
  variantId: string | null;
  name: string;
  price: number;
  image: string | null;
  quantity: number;
};

export type Variant = {
  id: string;
  colorName?: string | null;
  sizeName?: string | null;
  priceLyd?: number | null;
  stockQuantity: number;
  imageUrl?: string | null;
  colorHex?: string | null;
  isActive: boolean;
};

export type Review = {
  id: string;
  rating: number;
  body_ar?: string | null;
  full_name?: string | null;
  created_at?: string | null;
  imageUrls?: string[] | null;
};

export type Address = {
  id: string;
  label?: string | null;
  addressText: string;
  latitude?: number | null;
  longitude?: number | null;
  buildingDetails?: string | null;
  isDefault: boolean;
};

export type OrderSummary = {
  id: string;
  orderNumber: string;
  status: string;
  subtotalLyd: number;
  deliveryFeeLyd: number;
  discountLyd: number;
  totalLyd: number;
  paymentMethod: string;
  paymentStatus: string;
  createdAt: string;
};

export type OrderDetail = OrderSummary & {
  notes?: string | null;
  couponCode?: string | null;
  addressSnapshot?: {
    label?: string | null;
    addressText?: string | null;
    latitude?: number | null;
    longitude?: number | null;
    buildingDetails?: string | null;
  } | null;
  courierAccepted?: boolean;
  courier?: { name?: string; phone?: string } | null;
  items: Array<{
    productName: string;
    quantity: number;
    unitPriceLyd: number;
    lineTotalLyd: number;
  }>;
};

export type Favorite = {
  productId: string;
  nameAr: string;
  priceLyd: number;
  compareAtPriceLyd?: number | null;
  images?: ProductImage[];
};

export type LandingPage = {
  id: string;
  slug: string;
  title: string;
  subtitle?: string | null;
  heroImageUrl?: string | null;
  productIds?: string[];
  couponCode?: string | null;
  seo?: { title?: string; description?: string } | null;
};

export type DeliveryWindow = {
  value: string;
  label?: string;
  description?: string;
  open?: boolean;
};

export type Coupon = {
  code: string;
  description?: string | null;
  discountType?: string;
  discountValue?: number;
  minSubtotalLyd?: number | null;
};
