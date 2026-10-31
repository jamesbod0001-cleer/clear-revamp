import { defineFunction } from '@aws-amplify/backend';

/**
 * Schedule + SES permissions are added in backend.ts (see HANDOFF v6 · monthly statement email).
 * Fonts are fetched once per container from FONT_REGULAR_URL / FONT_BOLD_URL and cached in /tmp.
 * Add pdfkit to amplify/package.json: npm i pdfkit && npm i -D @types/pdfkit
 */
export const monthlyStatements = defineFunction({
  name: 'monthly-statements',
  entry: './handler.ts',
  runtime: 24,
  timeoutSeconds: 900,
  memoryMB: 1024,
  resourceGroupName: 'data',
  environment: {
    STATEMENT_FROM_EMAIL: process.env.STATEMENT_FROM_EMAIL || 'Cleer <statements@cleer.ng>',
    SES_CONFIGURATION_SET: process.env.SES_CONFIGURATION_SET || '',
    // Required: static TTFs that contain ₦ (the same Rethink Sans files bundled in the Flutter app), hosted on your S3/CloudFront.
    FONT_REGULAR_URL: process.env.FONT_REGULAR_URL || '',
    FONT_BOLD_URL: process.env.FONT_BOLD_URL || '',
  },
});
