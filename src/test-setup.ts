// Jest setup file
import dotenv from 'dotenv';

// Load environment variables
dotenv.config();

// Set default timeout for tests
jest.setTimeout(30000);

// Global test helpers
global.console = {
  ...console,
  // Suppress console logs in tests unless explicitly needed
  log: jest.fn(),
  debug: jest.fn(),
  info: jest.fn(),
  warn: console.warn,
  error: console.error,
};
