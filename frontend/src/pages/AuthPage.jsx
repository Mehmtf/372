import { useState } from "react";
import { useNavigate, useLocation, Link } from "react-router-dom";
import { Box, Button, Field, Flex, Heading, Input, Stack, Text } from "@chakra-ui/react";
import { authAPI } from "../api/auth.js";
import { saveToken, getSession } from "../auth/session.js";
import { homePath } from "../navigation.js";
import Logo from "../components/Logo.jsx";

const ERROR_MESSAGES = {
  "Invalid email or password": "E-posta veya şifre hatalı.",
  "Email already registered": "Bu e-posta adresi zaten kayıtlı.",
  "Account is inactive": "Bu hesap pasif durumda.",
};

const EMPTY_FORM = { ad: "", soyad: "", email: "", telefon: "", sifre: "", sifreTekrar: "" };

// "05321234567" -> "0532 123 45 67". Başta 0 yoksa eklenir, en fazla 11 hane alınır.
function formatTelefon(value) {
  let digits = value.replace(/\D/g, "");
  if (digits && digits[0] !== "0") digits = "0" + digits;
  digits = digits.slice(0, 11);
  return [digits.slice(0, 4), digits.slice(4, 7), digits.slice(7, 9), digits.slice(9, 11)]
    .filter(Boolean)
    .join(" ");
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
  const location = useLocation();
  // Kayıttan sonra giriş sayfasına yönlendirilirken başarı mesajı için gönderilir
  const justRegistered = isLogin && location.state?.registered;
  // Bir API isteği 401 aldığında AppLayout buraya oturumBitti ile yönlendirir
  const oturumBitti = isLogin && location.state?.oturumBitti;
  const [form, setForm] = useState(EMPTY_FORM);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  const handleChange = (e) => {
    const { name, value } = e.target;
    setForm((prev) => ({ ...prev, [name]: name === "telefon" ? formatTelefon(value) : value }));
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError("");

    // Veritabanına boşluksuz rakam olarak gider: "05321234567"
    const telefonRakam = form.telefon.replace(/\D/g, "");

    if (!isLogin && telefonRakam && telefonRakam.length !== 11) {
      setError("Telefon numarası 11 haneli olmalı.");
      return;
    }

    if (!isLogin && form.sifre !== form.sifreTekrar) {
      setError("Şifreler eşleşmiyor.");
      return;
    }

    setLoading(true);
    try {
      if (isLogin) {
        const res = await authAPI.login({ email: form.email, sifre: form.sifre });
        saveToken(res.data.access_token);
        // replace: login sayfası geçmişten çıkar, geri tuşu buraya dönmez
        navigate(homePath(getSession()?.rol), { replace: true });
      } else {
        // sifreTekrar yalnız arayüzde kontrol edilir, backend'e gönderilmez
        await authAPI.register({
          ad: form.ad,
          soyad: form.soyad,
          email: form.email,
          telefon: telefonRakam || null,
          sifre: form.sifre,
        });
        setForm(EMPTY_FORM);
        // replace: login ve register geçmişte tek kayıt kaplar
        navigate("/login", { replace: true, state: { registered: true } });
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

            {justRegistered && !error && (
              <Box
                role="status"
                bg="#ECFDF3"
                borderLeft="4px solid"
                borderColor="#3DFA8C"
                borderRadius="md"
                px={4}
                py={3}
              >
                <Text color="#166534" fontSize="sm" fontWeight={500}>
                  Hesabın oluşturuldu. Şimdi giriş yapabilirsin.
                </Text>
              </Box>
            )}

            {oturumBitti && !error && (
              <Box
                role="status"
                bg="brand.50"
                borderLeft="4px solid"
                borderColor="brand.500"
                borderRadius="md"
                px={4}
                py={3}
              >
                <Text color="brand.900" fontSize="sm" fontWeight={500}>
                  {oturumBitti === "Account is inactive"
                    ? "Hesabın pasife alınmış. Bilgi için yöneticiyle iletişime geç."
                    : "Oturumun sona erdi. Devam etmek için tekrar giriş yap."}
                </Text>
              </Box>
            )}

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

            {/* maxLength değerleri kullanici tablosundaki VARCHAR boyutlarıyla aynı */}
            {!isLogin && (
              <Flex gap={4}>
                <Field.Root flex="1">
                  <Field.Label color="gray.700" fontWeight={600}>Ad</Field.Label>
                  <Input
                    {...inputProps}
                    id="auth-ad"
                    name="ad"
                    autoComplete="given-name"
                    maxLength={50}
                    value={form.ad}
                  />
                </Field.Root>
                <Field.Root flex="1">
                  <Field.Label color="gray.700" fontWeight={600}>Soyad</Field.Label>
                  <Input
                    {...inputProps}
                    id="auth-soyad"
                    name="soyad"
                    autoComplete="family-name"
                    maxLength={50}
                    value={form.soyad}
                  />
                </Field.Root>
              </Flex>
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
                maxLength={100}
                value={form.email}
              />
            </Field.Root>

            {!isLogin && (
              <Field.Root>
                <Field.Label color="gray.700" fontWeight={600}>
                  Telefon{" "}
                  <Text as="span" color="gray.500" fontWeight={400}>(isteğe bağlı)</Text>
                </Field.Label>
                <Input
                  {...inputProps}
                  required={false}
                  id="auth-telefon"
                  name="telefon"
                  type="tel"
                  inputMode="numeric"
                  autoComplete="tel"
                  placeholder="05xx xxx xx xx"
                  maxLength={14}
                  value={form.telefon}
                />
              </Field.Root>
            )}

            <Field.Root>
              <Field.Label color="gray.700" fontWeight={600}>Şifre</Field.Label>
              <Input
                {...inputProps}
                id="auth-sifre"
                name="sifre"
                type="password"
                autoComplete={isLogin ? "current-password" : "new-password"}
                placeholder="••••••••"
                minLength={isLogin ? undefined : 8}
                value={form.sifre}
              />
              {!isLogin && (
                <Field.HelperText color="gray.500">En az 8 karakter.</Field.HelperText>
              )}
            </Field.Root>

            {!isLogin && (
              <Field.Root>
                <Field.Label color="gray.700" fontWeight={600}>Şifre tekrar</Field.Label>
                <Input
                  {...inputProps}
                  id="auth-sifre-tekrar"
                  name="sifreTekrar"
                  type="password"
                  autoComplete="new-password"
                  placeholder="••••••••"
                  value={form.sifreTekrar}
                />
              </Field.Root>
            )}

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
                <Link to={isLogin ? "/register" : "/login"} replace onClick={() => setError("")}>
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
