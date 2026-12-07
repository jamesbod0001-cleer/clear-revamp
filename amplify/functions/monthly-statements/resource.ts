import { defineFunction } from '@aws-amplify/backend';

/**
 * Schedule + SES permissions are added in backend.ts (see HANDOFF v6 · monthly statement email).
 * Fonts are fetched once per container from FONT_REGULAR_URL / FONT_BOLD_URL and cached in /tmp.
 * Add pdfkit to amplify/package.json: npm i pdfkit && npm i -D @types/pdfkit
 */
const fontBase = (process.env.PUBLIC_WEB_BASE || 'https://app.cleerpayments.com').replace(/\/$/, '') + '/assets/packages/cleer_ui/assets/fonts/Rethink_Sans';

export const monthlyStatements = defineFunction({
  name: 'monthly-statements',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 900,
  memoryMB: 1024,
  resourceGroupName: 'data',
  environment: {
    STATEMENT_FROM_EMAIL: process.env.STATEMENT_FROM_EMAIL || 'Cleer <statements@cleerpayments.com>',
    SES_CONFIGURATION_SET: process.env.SES_CONFIGURATION_SET || '',
    // Default to published Cleer app fonts; explicit private/static font URLs still override these.
    FONT_REGULAR_URL: process.env.FONT_REGULAR_URL || `${fontBase}/RethinkSans-Regular.ttf`,
    FONT_BOLD_URL: process.env.FONT_BOLD_URL || `${fontBase}/RethinkSans-SemiBold.ttf`,
  },
});
