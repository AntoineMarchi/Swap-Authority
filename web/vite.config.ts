import react from "@vitejs/plugin-react";
import { defineConfig } from "vite";

// BASE_PATH is set by the GitHub Pages workflow, which serves the site under /Swap-Authority/
export default defineConfig({ base: process.env.BASE_PATH || "/", plugins: [react()] });
