import type { Server } from 'node:http';
import { createApp } from '@/app';
import { config } from '@/config/env.config';
import { db } from '@/db/postgres';

const SHUTDOWN_TIMEOUT_MS = 10_000;
const SHUTDOWN_SIGNALS: readonly NodeJS.Signals[] = ['SIGTERM', 'SIGINT'];

const toMessage = (error: unknown): string => (error instanceof Error ? error.message : String(error));

/** Binds the app built by `createApp()` to the configured port; rejects on errors such as EADDRINUSE. */
const listen = (): Promise<Server> =>
  new Promise<Server>((resolve, reject): void => {
    const server = createApp().listen(config.port);
    server.once('listening', (): void => resolve(server));
    server.once('error', reject);
  });

/** Non-fatal startup probe: the API still serves (health reports DEGRADED) while the DB is down. */
const reportDatabaseStatus = async (): Promise<void> => {
  const { database, host, port } = config.db;
  if (await db.ping()) {
    console.info(`🐘 [PostgreSQL]: Connected to "${database}" on ${host}:${port}`);
  } else {
    console.warn('⚠️ [PostgreSQL]: Unreachable — check backend/.env, then run `pnpm db:setup`.');
  }
};

const closeServer = (server: Server): Promise<void> =>
  new Promise<void>((resolve, reject): void => {
    server.close((error?: Error): void => (error ? reject(error) : resolve()));
  });

/** Stops accepting connections, drains in-flight requests, then releases the DB pool. */
const shutdown = async (server: Server, reason: string, exitCode: number): Promise<void> => {
  console.info(`\n🛑 [Server]: ${reason} — shutting down gracefully...`);
  const forceExit = setTimeout((): void => {
    console.error('⚠️ [Server]: Forcing shutdown after timeout.');
    process.exit(1);
  }, SHUTDOWN_TIMEOUT_MS);
  forceExit.unref();

  try {
    await closeServer(server);
    await db.close();
  } catch (error) {
    console.error('⚠️ [Server]: Error during shutdown:', toMessage(error));
    process.exit(1);
  }
  process.exit(exitCode);
};

const registerProcessHandlers = (server: Server): void => {
  let isShuttingDown = false;
  const stop = (reason: string, exitCode: number): void => {
    if (isShuttingDown) {
      return;
    }
    isShuttingDown = true;
    void shutdown(server, reason, exitCode);
  };

  SHUTDOWN_SIGNALS.forEach((signal: NodeJS.Signals): void => {
    process.once(signal, (): void => stop(`Received ${signal}`, 0));
  });
  process.on('unhandledRejection', (reason: unknown): void => {
    console.error('💥 [Process]: Unhandled promise rejection:', reason);
    stop('Unhandled promise rejection', 1);
  });
  process.on('uncaughtException', (error: Error): void => {
    console.error('💥 [Process]: Uncaught exception:', error);
    stop('Uncaught exception', 1);
  });
};

const bootstrap = async (): Promise<void> => {
  const server = await listen();
  registerProcessHandlers(server);
  console.info(`⚡ [Server]: http://localhost:${config.port}${config.apiPrefix} (${config.nodeEnv})`);
  await reportDatabaseStatus();
};

bootstrap().catch((error: unknown): void => {
  console.error('❌ [Server]: Failed to start:', toMessage(error));
  void db.close().finally((): void => process.exit(1));
});
