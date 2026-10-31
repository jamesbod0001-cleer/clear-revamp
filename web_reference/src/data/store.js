// Demo store: sample data shaped like the Amplify models. Replace with API calls.
export const SAMPLE_AGREEMENT = {
  id: 'a1', code: 'K7P2QX', item: 'iPhone 15 Pro Max, 256GB', amount: 1_150_000,
  sellerFirst: 'Chioma', seller: 'Chioma Okafor', deliveryMethod: 'COURIER', isPerishable: false, sellerLevel: 'SILVER',
  status: 'READY_FOR_RELEASE', paused: false,
};

export function createStore(initial) {
  let state = initial; const subs = new Set();
  return {
    get: () => state,
    set: patch => { state = { ...state, ...(typeof patch === 'function' ? patch(state) : patch) }; subs.forEach(f => f(state)); },
    subscribe: f => (subs.add(f), () => subs.delete(f)),
  };
}
