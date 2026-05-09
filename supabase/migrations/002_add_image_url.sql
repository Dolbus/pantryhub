-- Add image_url to products for product photos (brand images, category fallbacks, etc.)
alter table public.products add column if not exists image_url text;
