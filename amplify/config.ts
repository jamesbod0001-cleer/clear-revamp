// Deployment settings, read from the environment so each branch can differ.
const required = (name: string, sandboxDefault: string) => {
  const value = process.env[name];
  if (value) return value;
  if (process.env.AWS_BRANCH || process.env.BRANCH_NAME) throw new Error(`${name} must be set for hosted Amplify branches`);
  return sandboxDefault;
};

export const pinpointAppId = () => required('PINPOINT_APP_ID', 'local-sandbox');
