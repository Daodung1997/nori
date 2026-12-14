# Design Tokens: Artemis Pastry

Captured tokens from `https://artemispastry.vn` computed styles.

## Colors

### Brand Colors
- **Primary Accent (Gold)**: `#BE9A60` / `oklch(0.718 0.115 84.8)`
  - Used for highlight headings, hover states, selection states, active items, and call-to-actions.
- **Primary Dark (Dark Brown)**: `#4F3525` / `oklch(0.312 0.052 48.2)`
  - Used as the main text color on cream backgrounds, and as the background color for the dark header/footer/menu sections.
- **Global Light Background (Cream)**: `#F5F2EC` / `oklch(0.957 0.012 85.5)`
  - Used as the default page background.
- **Muted Gray-Brown (Muted Label)**: `#7A6F62` / `oklch(0.512 0.021 78.5)`
  - Used for subtitles, secondary labels, metadata, and placeholder text.
- **Pure White**: `#FFFFFF` / `oklch(1 0 0)`
  - Used as the card backgrounds inside dark sections and for standard container fills.

### Semantic Colors
- **Border color**: `#E5E0D5` (light cream-gray border)
- **Input border**: `#D9D2C3`
- **Error/Destructive**: `#B91C1C` (crimson red for validations)
- **Success**: `#15803D`

## Typography

- **Font Family (Sans & Heading)**: `Montserrat`, sans-serif
  - Loaded via Google Fonts: `family=Montserrat:ital,wght@0,300;0,400;0,500;0,600;0,700;1,400`
  - Style: Mostly uppercase for headings with letter-spacing (tracking).
- **Font Family (Serif for special headings)**: `Playfair Display`, serif
  - Loaded via Google Fonts: `family=Playfair+Display:ital,wght@0,400;0,600;0,700;1,400`
  - Used for titles like "VỀ CHÚNG TÔI", "MENU", and high-end quote headers.

### Typography Scale
- **H1 (Hero Slider / Massive Headers)**: `3.5rem` (`56px`) to `4.5rem` (`72px`) / Line height: `1.1`
- **H2 (Section Titles)**: `2.25rem` (`36px`) / Line height: `1.2` / Letter spacing: `0.1em` (tracking-wider)
- **H3 (Card Titles / Category headers)**: `1.25rem` (`20px`) / Line height: `1.3`
- **Body Text (Regular)**: `0.938rem` (`15px`) / Line height: `1.6` / Light/Regular weight (`300` or `400`)
- **Muted Text / Labels**: `0.813rem` (`13px`) / Line height: `1.4`

## Spacing & Layout

- **Page Max Width**: `1200px` (with standard container padding `1rem` on mobile, `2rem` on desktop).
- **Default Grid Gap**:
  - Desktop: `30px` (2rem)
  - Mobile: `16px` (1rem)
- **Border Radius**:
  - Buttons / Small icons: `8px`
  - Product Cards: `12px` (slightly rounded cards)
  - Layout Sections: `0px` (sharp layouts)

## Shadows & Elevation
- **Card Shadow**: `0 4px 12px rgba(79, 53, 37, 0.05)` (subtle dark brown shadow)
- **Dropdown / Sticky Header Shadow**: `0 4px 20px rgba(0, 0, 0, 0.08)`
- **Modal Overlay**: Backdrop filter `blur(4px)` with background `rgba(0, 0, 0, 0.4)`
