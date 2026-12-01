import { Box, Text } from "@chakra-ui/react";

// Sayfa içi bilgi kutusu. tip="hata": kırmızı (role=alert), aksi halde yeşil başarı (role=status).
export default function Mesaj({ tip, children }) {
  const hata = tip === "hata";
  return (
    <Box
      role={hata ? "alert" : "status"}
      bg={hata ? "#FFF1F2" : "#ECFDF3"}
      borderLeft="4px solid"
      borderColor={hata ? "accent.red" : "#3DFA8C"}
      borderRadius="md"
      px={4}
      py={3}
    >
      <Text color={hata ? "#9F1239" : "#166534"} fontSize="sm" fontWeight={500}>{children}</Text>
    </Box>
  );
}
