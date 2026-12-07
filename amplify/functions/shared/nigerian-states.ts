/** Nigeria's 36 states and the FCT, as couriers name them. */
export const NIGERIAN_STATES = ['Abia', 'Adamawa', 'Akwa Ibom', 'Anambra', 'Bauchi', 'Bayelsa', 'Benue', 'Borno', 'Cross River', 'Delta', 'Ebonyi', 'Edo', 'Ekiti', 'Enugu', 'FCT', 'Gombe',
  'Imo', 'Jigawa', 'Kaduna', 'Kano', 'Katsina', 'Kebbi', 'Kogi', 'Kwara', 'Lagos', 'Nasarawa', 'Niger', 'Ogun', 'Ondo', 'Osun', 'Oyo', 'Plateau', 'Rivers', 'Sokoto', 'Taraba', 'Yobe', 'Zamfara'] as const;
const ALIASES: Record<string, string> = { abuja: 'FCT', 'fct abuja': 'FCT', 'abuja fct': 'FCT', 'federal capital territory': 'FCT', 'f.c.t': 'FCT', fct: 'FCT', akwaibom: 'Akwa Ibom', 'cross-river': 'Cross River', nassarawa: 'Nasarawa' };

/** The state a person typed or picked, as couriers name it ("lagos state" → "Lagos", "Abuja" → "FCT"), or null. */
export function nigerianState(v: unknown): string | null {
  const t = String(v ?? '').trim().toLowerCase().replace(/\s+state$/, '').replace(/\s+/g, ' ');
  if (!t) return null;
  return ALIASES[t] ?? NIGERIAN_STATES.find(s => s.toLowerCase() === t) ?? null;
}
