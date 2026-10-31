import { defineFunction, secret } from "@aws-amplify/backend";

export const supportAiAgent = defineFunction({
  name: "support-ai-agent",
  timeoutSeconds: 30,
  resourceGroupName: "data",
  environment: { ANTHROPIC_API_KEY: secret("ANTHROPIC_API_KEY") },
});
