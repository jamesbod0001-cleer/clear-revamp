import { defineFunction } from "@aws-amplify/backend";
import { idRequiredFromDayOne } from '../shared/business-env';

export const supportAiAgent = defineFunction({
  name: "support-ai-agent",
  timeoutSeconds: 30,
  resourceGroupName: "data",
  environment: {
    ID_REQUIRED_FROM_DAY_ONE: idRequiredFromDayOne(),
    // Set SUPPORT_LLM_MODEL_ID per branch to change model without a code change.
    SUPPORT_LLM_MODEL_ID: process.env.SUPPORT_LLM_MODEL_ID || "anthropic.claude-opus-5-5",
    SUPPORT_LLM_REGION: process.env.SUPPORT_LLM_REGION || "",
  },
});
