import { defineFunction } from '@aws-amplify/backend';

export const previewAgreement = defineFunction({
    name: 'preview-agreement',
    entry: './handler.ts',
    runtime: 24,
    // About ten reads through the data API; the 3-second default timed out deal links on a cold start (30 Dec 2026).
    timeoutSeconds: 15,
    resourceGroupName: 'data'
});
