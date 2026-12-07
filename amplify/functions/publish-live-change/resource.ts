import { defineFunction } from '@aws-amplify/backend';
export const publishLiveChange = defineFunction({ name: 'publish-live-change', entry: './handler.ts', runtime: 24, resourceGroupName: 'data', timeoutSeconds: 60 });
