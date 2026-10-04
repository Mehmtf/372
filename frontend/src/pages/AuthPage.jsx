import { useState } from "react";
import { useNavigate, Link } from "react-router-dom";
import { Box, Button, Field, Heading, Input, Stack, Text } from "@chakra-ui/react";
import { authAPI } from "../api/auth.js";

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
      setError(err.response?.data?.detail ?? (isLogin ? "Login failed" : "Registration failed"));
    } finally {
      setLoading(false);
    }
  };

  return (
    <Box
      minH="100vh"
      display="flex"
      alignItems="center"
      justifyContent="center"
      bg="gray.950"
    >
      <Box
        as="form"
        onSubmit={handleSubmit}
        bg="gray.900"
        border="1px solid"
        borderColor="gray.700"
        borderRadius="xl"
        p={10}
        w="full"
        maxW="md"
        boxShadow="0 0 40px rgba(0,0,0,0.6)"
      >
        <Stack gap={6}>
          <Heading size="2xl" color="white" textAlign="center">
            {isLogin ? "Welcome back" : "Create account"}
          </Heading>

          {error && (
            <Box bg="red.900" borderRadius="md" px={4} py={3}>
              <Text color="red.300" fontSize="sm">{error}</Text>
            </Box>
          )}

          <Field.Root>
            <Field.Label color="gray.300">Email</Field.Label>
            <Input
              id="auth-email"
              name="email"
              type="email"
              placeholder="you@example.com"
              value={form.email}
              onChange={handleChange}
              required
              bg="gray.800"
              borderColor="gray.600"
              color="white"
              _placeholder={{ color: "gray.500" }}
              _focus={{ borderColor: "purple.500" }}
            />
          </Field.Root>

          {!isLogin && (
            <Field.Root>
              <Field.Label color="gray.300">Username</Field.Label>
              <Input
                id="auth-username"
                name="username"
                type="text"
                placeholder="johndoe"
                value={form.username}
                onChange={handleChange}
                required
                bg="gray.800"
                borderColor="gray.600"
                color="white"
                _placeholder={{ color: "gray.500" }}
                _focus={{ borderColor: "purple.500" }}
              />
            </Field.Root>
          )}

          <Field.Root>
            <Field.Label color="gray.300">Password</Field.Label>
            <Input
              id="auth-password"
              name="password"
              type="password"
              placeholder="••••••••"
              value={form.password}
              onChange={handleChange}
              required
              bg="gray.800"
              borderColor="gray.600"
              color="white"
              _placeholder={{ color: "gray.500" }}
              _focus={{ borderColor: "purple.500" }}
            />
          </Field.Root>

          <Button
            id="auth-submit"
            type="submit"
            loading={loading}
            colorPalette="purple"
            size="lg"
            w="full"
          >
            {isLogin ? "Sign in" : "Register"}
          </Button>

          <Text color="gray.400" textAlign="center" fontSize="sm">
            {isLogin ? "Don't have an account? " : "Already have an account? "}
            <Link
              to={isLogin ? "/register" : "/login"}
              style={{ color: "#a855f7", fontWeight: 600 }}
            >
              {isLogin ? "Register" : "Sign in"}
            </Link>
          </Text>
        </Stack>
      </Box>
    </Box>
  );
}
