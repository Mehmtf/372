import { useNavigate } from "react-router-dom";
import { Box, Button, Heading, Text, Stack, Image } from "@chakra-ui/react";

function getUsername() {
  try {
    const token = localStorage.getItem("token");
    if (!token) return null;
    // JWT payload is the second part (base64 encoded)
    const payload = JSON.parse(atob(token.split(".")[1]));
    return payload.username ?? null;
  } catch {
    return null;
  }
}

export default function DashboardPage() {
  const navigate = useNavigate();
  const username = getUsername();

  const handleLogout = () => {
    localStorage.removeItem("token");
    navigate("/login");
  };

  return (
    <Box
      minH="100vh"
      bg="gray.950"
      display="flex"
      flexDirection="column"
      alignItems="center"
      justifyContent="center"
      px={4}
    >
      {/* Top bar */}
      <Box
        position="fixed"
        top={0}
        left={0}
        right={0}
        px={8}
        py={4}
        display="flex"
        alignItems="center"
        justifyContent="space-between"
        bg="gray.900"
        borderBottom="1px solid"
        borderColor="gray.700"
      >
        <Text color="purple.300" fontWeight={700} fontSize="lg">
          372 Project
        </Text>
        <Stack direction="row" align="center" gap={4}>
          <Text color="gray.400" fontSize="sm">
            👋 Hoşgeldin,{" "}
            <Text as="span" color="white" fontWeight={600}>
              {username ?? "kullanıcı"}
            </Text>
          </Text>
          <Button
            id="logout-btn"
            size="sm"
            variant="outline"
            colorPalette="red"
            onClick={handleLogout}
          >
            Logout
          </Button>
        </Stack>
      </Box>

      {/* Main content */}
      <Stack align="center" gap={6} mt={16}>
        <Image
          src="/under-construction.png"
          alt="Under Construction"
          maxW="3600px"
          w="full"
        />
      </Stack>
    </Box>
  );
}
