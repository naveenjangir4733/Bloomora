import cors from 'cors';
import express, { type Application } from 'express';
import helmet from 'helmet';
import { config } from '@/config/env.config';
import { createControllers, type Controllers } from '@/container';
import { errorMiddleware, notFoundMiddleware } from '@/middlewares/error.middleware';
import { loggerMiddleware } from '@/middlewares/logger.middleware';
import { createApiRouter } from '@/routes/api.router';

const JSON_BODY_LIMIT = '100kb';
const ALLOWED_METHODS: readonly string[] = ['GET', 'POST', 'PATCH', 'DELETE', 'OPTIONS'];

export interface CreateAppOptions {
  /** Inject pre-built controllers (e.g. test doubles). Defaults to the real composition root. */
  controllers?: Controllers;
}

/**
 * Application factory: builds a fully configured Express app without binding a port.
 * Keeping this free of `listen()` lets the server entry point and tests share one setup.
 */
export const createApp = ({ controllers = createControllers() }: CreateAppOptions = {}): Application => {
  const app = express();

  // Security & transport
  app.disable('x-powered-by');
  if (config.isProduction) {
    // Behind a reverse proxy / load balancer in production: trust the first hop for req.ip & protocol.
    app.set('trust proxy', 1);
  }
  app.use(helmet());
  app.use(cors({ origin: config.corsOrigins, methods: [...ALLOWED_METHODS] }));

  // Parsing & logging
  app.use(express.json({ limit: JSON_BODY_LIMIT }));
  app.use(loggerMiddleware);

  // Routes
  app.use(config.apiPrefix, createApiRouter(controllers));

  // Fallbacks — must be registered last
  app.use(notFoundMiddleware);
  app.use(errorMiddleware);

  return app;
};
