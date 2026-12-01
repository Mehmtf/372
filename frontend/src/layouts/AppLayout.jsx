import { useEffect } from "react";
import { NavLink, Outlet, useNavigate } from "react-router-dom";
import { Badge, Box, Button, Flex, Text } from "@chakra-ui/react";
import Logo from "../components/Logo.jsx";
import { getSession, clearSession } from "../auth/session.js";
import { setUnauthorizedHandler } from "../api/client.js";
import { MENUS, homePath } from "../navigation.js";
import { sepetAdedi, useSepet } from "../sepet/sepet.js";

// Giriş yapmış kullanıcıların tüm sayfalarını saran ortak düzen: üst menü + sayfa içeriği
export default function AppLayout() {
  const navigate = useNavigate();
  const session = getSession();
  const menu = MENUS[session.rol];
  // "Sepetim" menüsünde sepetteki toplam adet (sepet değişince kendiliğinden güncellenir)
  const sepetAdet = sepetAdedi(useSepet());

  // Herhangi bir API isteği 401 alırsa (client.js oturumu siler) login'e gidilir.
  // Neden de birlikte gönderilir ki login sayfası uygun mesajı göstersin.
  useEffect(() => {
    setUnauthorizedHandler((detail) => {
      navigate("/login", { replace: true, state: { oturumBitti: detail ?? true } });
    });
    return () => setUnauthorizedHandler(null);
  }, [navigate]);

  const handleLogout = () => {
    clearSession();
    // replace: geri tuşu çıkıştan sonra korumalı sayfaya dönmez
    navigate("/login", { replace: true });
  };

  return (
    <Box minH="100vh" bg="#FFFBF7">
      <Box as="header" bg="white" borderBottom="1px solid" borderColor="gray.200">
        <Flex
          maxW="6xl"
          mx="auto"
          px={{ base: 4, md: 8 }}
          py={3}
          gap={{ base: 3, md: 8 }}
          align="center"
          wrap={{ base: "wrap", md: "nowrap" }}
        >
          <NavLink to={homePath(session.rol)} aria-label="Ana sayfa">
            <Logo />
          </NavLink>

          {/* Mobilde ikinci satıra iner ve yatay kaydırılır */}
          <Flex
            as="nav"
            order={{ base: 3, md: 0 }}
            w={{ base: "full", md: "auto" }}
            flex={{ md: "1" }}
            gap={1}
            overflowX="auto"
            css={{ scrollbarWidth: "none", "&::-webkit-scrollbar": { display: "none" } }}
          >
            {menu.map((item) => (
              <Box
                key={item.path}
                asChild
                px={3}
                py={2}
                borderRadius="md"
                fontSize="sm"
                fontWeight={600}
                color="gray.600"
                whiteSpace="nowrap"
                _hover={{ bg: "brand.50", color: "brand.900" }}
                css={{ "&[aria-current=page]": { bg: "brand.100", color: "brand.900" } }}
              >
                <NavLink to={item.path}>
                  {item.label}
                  {item.path === "/sepet" && sepetAdet > 0 && (
                    <Badge
                      id="sepet-sayac"
                      ml={1.5}
                      bg="brand.500"
                      color="brand.950"
                      borderRadius="full"
                      px={1.5}
                      fontWeight={700}
                      aria-label={`sepette ${sepetAdet} ürün`}
                    >
                      {sepetAdet}
                    </Badge>
                  )}
                </NavLink>
              </Box>
            ))}
          </Flex>

          <Flex align="center" gap={3} ml="auto">
            <Text fontSize="sm" fontWeight={700} color="gray.900">{session.ad}</Text>
            <Button id="logout-btn" size="sm" variant="outline" onClick={handleLogout}>
              Çıkış
            </Button>
          </Flex>
        </Flex>
      </Box>

      <Box as="main" maxW="6xl" mx="auto" px={{ base: 4, md: 8 }} py={8}>
        <Outlet />
      </Box>
    </Box>
  );
}
