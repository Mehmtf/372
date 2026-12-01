import { Button, Flex, Text } from "@chakra-ui/react";

// − adet + düğmeleri. 0'a inince çağıran ürünü sepetten çıkarır; max (stok) aşılamaz.
export default function AdetSecici({ adet, max, onChange, ad }) {
  return (
    <Flex align="center" border="1px solid" borderColor="brand.200" borderRadius="full" bg="white" flexShrink={0}>
      <Button
        size="xs"
        variant="ghost"
        borderRadius="full"
        color="brand.800"
        aria-label={`${ad} adedini azalt`}
        onClick={() => onChange(adet - 1)}
      >
        −
      </Button>
      <Text minW="1.75rem" textAlign="center" fontWeight={700} color="gray.900" fontSize="sm" aria-live="polite">
        {adet}
      </Text>
      <Button
        size="xs"
        variant="ghost"
        borderRadius="full"
        color="brand.800"
        aria-label={`${ad} adedini artır`}
        disabled={adet >= max}
        onClick={() => onChange(adet + 1)}
      >
        +
      </Button>
    </Flex>
  );
}
