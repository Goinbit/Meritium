/** @type {import('tailwindcss').Config} */
export default {
  content: [
    "./index.html",
    "./src/**/*.{js,ts,jsx,tsx}",
  ],
  theme: {
    extend: {
      colors: {
        meritium: {
          primary: '#6366f1',  // 靛蓝色
          dark: '#0f172a',     // 深色背景
          darker: '#020617',   // 更深的背景
          accent: '#8b5cf6',   // 紫色强调
        },
      },
    },
  },
  plugins: [],
}
