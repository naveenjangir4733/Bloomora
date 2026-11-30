import { cpSync } from 'node:fs';
import { defineConfig } from 'tsup';

export default defineConfig({
  // `db/migrate` ships with the server so the container can migrate before it starts serving.
  entry: {
    server: 'src/server.ts',
    'db/migrate': 'src/db/migrate.ts',
  },
  outDir: 'dist',
  format: ['cjs'],
  target: 'node22',
  sourcemap: true,
  clean: true,
  onSuccess: async (): Promise<void> => {
    // The migration runner reads raw SQL files from `<dist>/db/migrations` at runtime.
    cpSync('src/db/migrations', 'dist/db/migrations', { recursive: true });
  },
});
