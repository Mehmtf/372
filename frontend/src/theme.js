import { createSystem, defaultConfig, defineConfig } from "@chakra-ui/react";
import palette from "../public/colors_hex.json";

// Ana renk colors_hex.json'daki orange_main; diğer tonlar ondan türetildi.
const config = defineConfig({
  theme: {
    tokens: {
      fonts: {
        heading: { value: "'Plus Jakarta Sans', system-ui, sans-serif" },
        body: { value: "'Plus Jakarta Sans', system-ui, sans-serif" },
      },
      colors: {
        brand: {
          50: { value: "#FFF4EC" },
          100: { value: "#FEE4D0" },
          200: { value: "#FDC9A2" },
          300: { value: "#FCAE74" },
          400: { value: "#FB9C56" },
          500: { value: palette.orange_main },
          600: { value: "#E06F1F" },
          700: { value: "#B85614" },
          800: { value: "#8F4211" },
          900: { value: "#66300F" },
          950: { value: "#2B1606" },
        },
        accent: {
          red: { value: palette.analogous.red },
          yellow: { value: palette.analogous.yellow },
          blue: { value: palette.complementary.blue },
        },
      },
    },
    semanticTokens: {
      colors: {
        // colorPalette="brand" ile kullanılabilmesi için
        brand: {
          solid: { value: "{colors.brand.500}" },
          // Turuncu üzerinde beyaz yazı kontrastı düşük, koyu yazı kullanıyoruz
          contrast: { value: "{colors.brand.950}" },
          fg: { value: "{colors.brand.700}" },
          muted: { value: "{colors.brand.100}" },
          subtle: { value: "{colors.brand.50}" },
          emphasized: { value: "{colors.brand.200}" },
          focusRing: { value: "{colors.brand.500}" },
        },
      },
    },
  },
});

export const system = createSystem(defaultConfig, config);
