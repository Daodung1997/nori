# Behavioral Audit: Artemis Pastry

Audited interactions and responsive states for `https://artemispastry.vn`.

## 1. Sticky Navigation Menu
- **Trigger**: Scroll position > `100px`.
- **Before Scroll**: Navbar flows with standard document layout. Background is transparent/translucent. Logo and nav links are static.
- **After Scroll**: Navbar gains `position: fixed; top: 0; left: 0; width: 100%;` and background becomes solid white (`#FFFFFF`) with a subtle shadow (`box-shadow: 0 4px 12px rgba(0,0,0,0.05)`). Logo dimensions scale down slightly.
- **Transition**: Smooth transition for background-color, padding, and box-shadow (`transition: all 0.3s ease-in-out`).

## 2. Hero Carousel (Main Slider)
- **Trigger**: Automated interval (every 5 seconds) or user click (arrow buttons / slide indicators).
- **Transitions**: Fade-in / fade-out or smooth horizontal slide. Text slides up slightly (`transform: translateY(20px) -> translateY(0)`) with opacity transition (`opacity: 0 -> 1`) when slide becomes active.
- **Indicators**: Rounded dots at the bottom center. Active dot is solid gold (`#BE9A60`), inactive dots are semi-transparent white.

## 3. Product Quick View (Spotlight Menu & collections)
- **Trigger**: Clicking on any product card in the Spotlight Menu or collections grid.
- **Behavior**: Instead of instantly navigating to `/products/<handle>`, it triggers a **Quick View Modal**.
- **Modal specs**:
  - Dark semi-transparent overlay backdrop: `rgba(0, 0, 0, 0.4)` with backdrop-filter: `blur(4px)`.
  - Centered dialog container: White background, rounded corners (`border-radius: 16px`).
  - Left column: Product gallery (image thumbnail slider).
  - Right column: Title, size configurations, quantity selector, gold CTA ("MUA NGAY"), description snippet, close button (`X`) on the top-right.
  - Entrance transition: Scale and fade-in (`scale: 0.95 -> 1`, `opacity: 0 -> 1`) in `200ms`.
  - Exit transition: Reverse of entrance.

## 4. Product Gallery Hover Zoom
- **Trigger**: Hovering over product card thumbnail images.
- **Behavior**: Image scales up slightly (`transform: scale(1.05)`) with a slow, smooth transition (`transition: transform 0.5s ease`).
- **Card Hover**: Card container gains a light gold outline or a slightly more pronounced shadow.

## 5. Category Banner Zoom
- **Trigger**: Hovering over category banner blocks (Birthday Cake, Small Cake, Baked).
- **Behavior**: Background image zooms in (`scale(1.08)`) while the category text block at the bottom slide-fades up slightly.
- **Transition**: `transition: transform 0.8s cubic-bezier(0.25, 0.46, 0.45, 0.94)`.

## 6. Mobile Side Menu (Drawer)
- **Trigger**: Clicking the hamburger icon on mobile viewports (< `1024px`).
- **Behavior**: Slide-in navigation drawer from the left side.
- **Overlay**: Dark backdrop `rgba(0, 0, 0, 0.5)`.
- **Slide animation**: `transform: translateX(-100%) -> translateX(0)` in `300ms` with ease-out curve.
