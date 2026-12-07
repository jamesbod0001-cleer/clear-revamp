// Test harness state for the v7 cancel flow. Holds ONE agreement driven by the backend state machine (model.js).
// The phone renders only what a customer sees; the side panel (CancelTestPanel) is the developer/back-office view.
import { createStore } from '../../data/store.js';
import { createAgreement, advance, SCENARIOS } from './model.js';

const build = cfg => SCENARIOS.find(x => x[0] === cfg.scenario)[2](createAgreement({ amount: cfg.amount, feeBearer: cfg.feeBearer }));
const cfg0 = { scenario: 'buyer-created', amount: 40_000, feeBearer: 'SENDER' };

export const sim = createStore({ cfg: cfg0, s: build(cfg0), viewer: 'buyer', err: null, sheet: null });

export const simReset = patch => sim.set(st => { const cfg = { ...st.cfg, ...patch }; return { cfg, s: build(cfg), err: null, sheet: null }; });
/** Calls a backend action. Errors come back as the server's "CODE|message" text, shown to the user like the app does. */
export const simRun = (fn, ...args) => sim.set(st => { try { return { s: fn(st.s, ...args), err: null, sheet: null }; } catch (e) { return { err: e.message }; } });
export const simAdvance = ms => sim.set(st => ({ s: advance(st.s, ms), err: null }));
export const simView = viewer => sim.set({ viewer, err: null, sheet: null });
export const simSheet = sheet => sim.set({ sheet, err: null });
