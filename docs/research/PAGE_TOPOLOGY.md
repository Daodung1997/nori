# Page Topology: Artemis Pastry

The homepage layout is structured vertically in the following sequence:

```mermaid
graph TD
  PromoBanner[1. Promo Banner - alert bar] --> ContactHeader[2. Contact/Utility Header - phone, email, cart info]
  ContactHeader --> Navbar[3. Navigation Navbar - Logo & Nav Links]
  Navbar --> HeroCarousel[4. Hero Slider/Carousel]
  HeroCarousel --> QuickLinks[5. Quick Links - shop info row]
  QuickLinks --> CategoryBanners[6. Category Banners - Birthday, Small, Bakes]
  CategoryBanners --> SpotlightMenu[7. Spotlight Menu - 2x2 Product cards inside dark brown section]
  SpotlightMenu --> PromoCombos[8. Promotion Combos - 2-column cards]
  PromoCombos --> Showcase14cm[9. Showcase 14cm - large split layout showing size 14cm cakes]
  Showcase14cm --> AboutUs[10. About Us - chef image + intro story]
  AboutUs --> Footer[11. Footer - location list & links]
```

## Section Specifications

### 1. Promo Banner
- **Z-Index**: `100` (fixed or flows with page)
- **Background**: `#BE9A60` (Gold)
- **Content**: White text centered, with close (`X`) button on the right.

### 2. Contact/Utility Header
- **Background**: `#F5F2EC` (Cream)
- **Content**: Horizontal layout with:
  - Left: phone number, email, customer account.
  - Right: Cart preview showing price and quantity (`0đ - 0`).

### 3. Main Navbar
- **Interaction Model**: Static initially, transitions to **Sticky Top** on scroll past header height.
- **Content**: Centered horizontal flex row:
  - Left: Logo `ARTEMIS PASTRY` (gold, large serif text).
  - Right: Horizontal menu with navigation tabs.

### 4. Hero Carousel
- **Interaction Model**: Automatic slide transitions + manual arrows (left/right) + slide paginators (dots).
- **Layout**: Full-screen width banner, background images with left-aligned typographic text.

### 5. Quick Links
- **Layout**: 3-column row nested under the Hero Carousel.
- **Content**:
  - Store Locator ("HỆ THỐNG CỬA HÀNG")
  - Free Delivery ("MIỄN PHÍ VẬN CHUYỂN")
  - Membership Program ("CHƯƠNG TRÌNH TÍCH ĐIỂM")
- **Style**: Dark semi-transparent background blocks, rounded icons, uppercase gold text.

### 6. Category Banners
- **Layout**: 3-column grid (`grid-cols-1 md:grid-cols-3`).
- **Content**: Birthday Cake, Small Cake, Baked Bakes.
- **Style**: Heavy imagery, dark banner overlay at bottom with category title.

### 7. Spotlight Menu (Featured Products)
- **Background**: `#4F3525` (Dark Brown)
- **Layout**: Title "MENU" followed by a 2x2 grid (`grid-cols-1 md:grid-cols-2`) of detailed white product cards.
- **CTA**: "Xem tất cả" button at bottom.

### 8. Promo Combos
- **Layout**: 2-column grid (`grid-cols-1 md:grid-cols-2`).
- **Content**: Croizza combopack configurations and beverage/pastry pairing options.

### 9. Showcase 14cm
- **Background**: `#CDB083` / `#BE9A60` tint
- **Layout**: Large split layout:
  - Left: High impact image showcase banner advertising 14cm cakes.
  - Right top: 3x2 grid of mini products.
  - Right bottom: Zoomed recipe detail graphic.
  - Bottom row: Horizontal carousel of 3 circular/showcase gallery images.

### 10. About Us
- **Layout**: 2-column split (Left: full-height image of chef, Right: styled editorial block).

### 11. Footer
- **Background**: Dark background overlay.
- **Content**: Store directory, address information, support numbers, social media anchors, and copyright.
