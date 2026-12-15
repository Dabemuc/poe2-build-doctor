import vue from '@vitejs/plugin-vue'
import { defineConfig } from 'vite'

export default defineConfig({
  plugins: [vue()],
  worker: { format: 'es' },
  server: {
    proxy: { '/api': 'http://127.0.0.1:8787' },
  },
})
