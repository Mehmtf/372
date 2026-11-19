import { Box, Heading, Text } from "@chakra-ui/react";

// Menüdeki sayfalar yazılana kadar gösterilen geçici sayfa
export default function PlaceholderPage({ title }) {
  return (
    <Box>
      <Heading as="h1" fontSize="2xl" fontWeight={800} color="gray.900" mb={4}>
        {title}
      </Heading>
      <Box
        bg="white"
        border="1px dashed"
        borderColor="gray.300"
        borderRadius="xl"
        px={6}
        py={12}
        textAlign="center"
      >
        <Text color="gray.500">Bu sayfa yakında.</Text>
      </Box>
    </Box>
  );
}
