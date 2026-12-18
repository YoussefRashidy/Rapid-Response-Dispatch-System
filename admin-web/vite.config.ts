import react from '@vitejs/plugin-react';
import { defineConfig } from 'vite';

export default defineConfig({
  plugins: [react()],
  // The server only accepts browsers from this address (CORS_ALLOWED_ORIGINS), so do not move to another port
  server: { port: 5173, strictPort: true },
  preview: { port: 5173, strictPort: true },
  build: { chunkSizeWarningLimit: 1500 }, // the map library is large
});
