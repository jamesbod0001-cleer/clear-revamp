export class AnthropicBedrock {
  messages = { create: (req: unknown) => (globalThis as any).__fakeClaude(req) };
}
