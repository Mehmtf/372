import axios from "axios";

const api = axios.create({
  baseURL: "/api",
});

export const authAPI = {
  register: (data) => api.post("/auth/register", data),
  login: (data) => api.post("/auth/login", data),
};
