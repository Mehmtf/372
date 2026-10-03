import { useState } from "react";
import { useNavigate, Link } from "react-router-dom";
import {
  Box,
  Button,
  Field,
  Heading,
  Input,
  Stack,
  Text,
} from "@chakra-ui/react";
import { authAPI } from "../api/auth.js";

export default function LoginPage() {
  const navigate = useNavigate();
  const [form, setForm] = useState({ email: "", password: "" });
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(false);

  const handleChange = (e) =>
    setForm((prev) => ({ ...prev, [e.target.name]: e.target.value }));

  const handleSubmit = async (e) => {
    e.preventDefault();
    setError("");
    setLoading(true);
    try {
      const res = await authAPI.login(form);
      localStorage.setItem("token", res.data.access_token);
      navigate("/dashboard"); // update when dashboard page is ready
    } catch (err) {
      setError(err.response?.data?.detail ?? "Login failed");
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
            Welcome back
          </Heading>

          {error && (
            <Box bg="red.900" borderRadius="md" px={4} py={3}>
              <Text color="red.300" fontSize="sm">
                {error}
              </Text>
            </Box>
          )}

          <Field.Root>
            <Field.Label color="gray.300">Email</Field.Label>
            <Input
              id="login-email"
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
              _focus={{ borderColor: "purple.500", boxShadow: "0 0 0 1px purple" }}
            />
          </Field.Root>

          <Field.Root>
            <Field.Label color="gray.300">Password</Field.Label>
            <Input
              id="login-password"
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
              _focus={{ borderColor: "purple.500", boxShadow: "0 0 0 1px purple" }}
            />
          </Field.Root>

          <Button
            id="login-submit"
            type="submit"
            loading={loading}
            colorPalette="purple"
            size="lg"
            w="full"
          >
            Sign in
          </Button>

          <Text color="gray.400" textAlign="center" fontSize="sm">
            Don&apos;t have an account?{" "}
            <Link to="/register" style={{ color: "#a855f7", fontWeight: 600 }}>
              Register
            </Link>
          </Text>
        </Stack>
      </Box>
    </Box>
  );
}
