export class AnthropicBedrockMantle {
  messages = { create: (req: unknown) => (globalThis as any).__fakeClaude(req) };
}
