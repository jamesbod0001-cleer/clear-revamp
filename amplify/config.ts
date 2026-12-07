// Deployment settings, read from the environment so each branch can differ.
const required = (name: string, sandboxDefault: string) => {
  const value = process.env[name];
  if (value) return value;
  if (process.env.AWS_BRANCH || process.env.BRANCH_NAME) throw new Error(`${name} must be set for hosted Amplify branches`);
  return sandboxDefault;
};

/** 'disabled' turns push off, so an environment shares no notification project with any other. */
export const pinpointAppId = () => required('PINPOINT_APP_ID', 'disabled');
export const pushEnabled = () => pinpointAppId() !== 'disabled';
