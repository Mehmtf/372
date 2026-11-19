import { Flex, Text } from "@chakra-ui/react";

function BasketIcon({ color }) {
  return (
    <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke={color}
      strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
      <path d="M5 10h14l-1.5 9.5a1 1 0 0 1-1 .5h-9a1 1 0 0 1-1-.5L5 10z" />
      <path d="M9 10l3-6 3 6" />
      <path d="M10 14v3M14 14v3" />
    </svg>
  );
}

// onBrand: turuncu zemin üzerinde kullanılırken ikon kutusu koyu olur
export default function Logo({ onBrand }) {
  return (
    <Flex align="center" gap={3}>
      <Flex
        w={10}
        h={10}
        align="center"
        justify="center"
        borderRadius="lg"
        bg={onBrand ? "brand.950" : "brand.500"}
      >
        <BasketIcon color={onBrand ? "#FA8B3D" : "#2B1606"} />
      </Flex>
      <Text fontSize="xl" fontWeight={800} letterSpacing="-0.02em" color="brand.950">
        HızlıSepet
      </Text>
    </Flex>
  );
}
