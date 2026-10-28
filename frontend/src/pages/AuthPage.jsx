import { useState } from "react";
import { useNavigate, Link } from "react-router-dom";
import { Box, Button, Field, Flex, Heading, Input, Stack, Text } from "@chakra-ui/react";
import { authAPI } from "../api/auth.js";

const ERROR_MESSAGES = {
  "Invalid email or password": "E-posta veya şifre hatalı.",
  "Email already registered": "Bu e-posta adresi zaten kayıtlı.",
  "Username already taken": "Bu kullanıcı adı alınmış.",
};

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

function Logo({ onBrand }) {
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

function BrandPanel() {
  return (
    <Flex
      display={{ base: "none", lg: "flex" }}
      flex="1"
      direction="column"
      bg="brand.500"
      p={12}
      position="relative"
      overflow="hidden"
    >
      {/* Dekoratif daireler: paletteki analog renkler */}
      <Box position="absolute" top="-120px" right="-120px" w="380px" h="380px"
        borderRadius="full" bg="accent.yellow" opacity={0.55} />
      <Box position="absolute" bottom="-160px" left="-100px" w="420px" h="420px"
        borderRadius="full" bg="accent.red" opacity={0.3} />

      <Box position="relative">
        <Logo onBrand />
      </Box>

      <Stack position="relative" gap={4} maxW="md" my="auto">
        <Heading
          as="h2"
          fontSize="5xl"
          lineHeight="1.05"
          fontWeight={800}
          letterSpacing="-0.03em"
          color="brand.950"
        >
          Alışverişin dakikalar içinde kapında.
        </Heading>
        <Text fontSize="lg" color="brand.900">
          Siparişini ver, gerisini bize bırak.
        </Text>
      </Stack>

    </Flex>
  );
}

export default function AuthPage({ mode }) {
  const isLogin = mode === "login";
  const navigate = useNavigate();
  const [form, setForm] = useState({ email: "", username: "", password: "" });
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  const handleChange = (e) =>
    setForm((prev) => ({ ...prev, [e.target.name]: e.target.value }));

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError("");
    setLoading(true);
    try {
      if (isLogin) {
        const res = await authAPI.login({ email: form.email, password: form.password });
        localStorage.setItem("token", res.data.access_token);
        navigate("/dashboard"); // burası ilerleyen haftalarda güncellenecek
      } else {
        await authAPI.register(form);
        navigate("/login");
      }
    } catch (err) {
      // 422 hatalarında detail bir dizi olarak gelir, sadece metin olanı gösteriyoruz
      const detail = err.response?.data?.detail;
      const fallback = isLogin ? "Giriş yapılamadı. Lütfen tekrar deneyin." : "Kayıt oluşturulamadı.";
      setError(typeof detail === "string" ? ERROR_MESSAGES[detail] ?? detail : fallback);
    } finally {
      setLoading(false);
    }
  };

  const inputProps = {
    size: "lg",
    bg: "white",
    borderColor: "gray.300",
    color: "gray.900",
    _placeholder: { color: "gray.400" },
    _hover: { borderColor: "gray.400" },
    onChange: handleChange,
    required: true,
  };

  return (
    <Flex minH="100vh" bg="#FFFBF7">
      <BrandPanel />

      <Flex flex="1" align="center" justify="center" px={4} py={12}>
        {/* key sayesinde mod değişince form yeniden monte olur ve animasyon tekrar oynar */}
        <Box
          key={mode}
          as="form"
          onSubmit={handleSubmit}
          w="full"
          maxW="sm"
          colorPalette="brand"
          animationName={isLogin ? "fade-in, slide-from-left" : "fade-in, slide-from-right"}
          animationDuration="0.4s"
          animationTimingFunction="cubic-bezier(0.22, 1, 0.36, 1)"
          css={{ "--slide-from-left-distance": "32px", "--slide-from-right-distance": "32px" }}
          _motionReduce={{ animation: "none" }}
        >
          <Stack gap={6}>
            <Box display={{ base: "block", lg: "none" }} mb={2}>
              <Logo />
            </Box>

            <Stack gap={2}>
              <Heading as="h1" fontSize="3xl" fontWeight={800} letterSpacing="-0.02em" color="gray.900">
                {isLogin ? "Tekrar hoş geldin" : "Hesap oluştur"}
              </Heading>
              <Text color="gray.600">
                {isLogin
                  ? "Devam etmek için hesabına giriş yap."
                  : "Birkaç saniyede kaydol, alışverişe başla."}
              </Text>
            </Stack>

            {error && (
              <Box
                role="alert"
                bg="#FFF1F2"
                borderLeft="4px solid"
                borderColor="accent.red"
                borderRadius="md"
                px={4}
                py={3}
              >
                <Text color="#9F1239" fontSize="sm" fontWeight={500}>{error}</Text>
              </Box>
            )}

            <Field.Root>
              <Field.Label color="gray.700" fontWeight={600}>E-posta</Field.Label>
              <Input
                {...inputProps}
                id="auth-email"
                name="email"
                type="email"
                autoComplete="email"
                placeholder="ornek@mail.com"
                value={form.email}
              />
            </Field.Root>

            {!isLogin && (
              <Field.Root>
                <Field.Label color="gray.700" fontWeight={600}>Kullanıcı adı</Field.Label>
                <Input
                  {...inputProps}
                  id="auth-username"
                  name="username"
                  type="text"
                  autoComplete="username"
                  placeholder="kullaniciadi"
                  value={form.username}
                />
              </Field.Root>
            )}

            <Field.Root>
              <Field.Label color="gray.700" fontWeight={600}>Şifre</Field.Label>
              <Input
                {...inputProps}
                id="auth-password"
                name="password"
                type="password"
                autoComplete={isLogin ? "current-password" : "new-password"}
                placeholder="••••••••"
                value={form.password}
              />
            </Field.Root>

            <Button
              id="auth-submit"
              type="submit"
              loading={loading}
              size="lg"
              w="full"
              fontWeight={700}
              _hover={{ bg: "brand.600" }}
            >
              {isLogin ? "Giriş yap" : "Kayıt ol"}
            </Button>

            <Text color="gray.600" textAlign="center" fontSize="sm">
              {isLogin ? "Hesabın yok mu? " : "Zaten hesabın var mı? "}
              <Box
                asChild
                color="brand.700"
                fontWeight={700}
                _hover={{ textDecoration: "underline" }}
              >
                <Link to={isLogin ? "/register" : "/login"} onClick={() => setError("")}>
                  {isLogin ? "Kayıt ol" : "Giriş yap"}
                </Link>
              </Box>
            </Text>
          </Stack>
        </Box>
      </Flex>
    </Flex>
  );
}
