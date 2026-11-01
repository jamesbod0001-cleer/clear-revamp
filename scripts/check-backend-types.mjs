import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

// CI does not have Amplify's deploy-time env modules. Ignore only those missing-module diagnostics.
export function typecheckExitCode(result) {
  if (result.error || result.signal || result.status === null) return 1;
  if (result.status === 0) return 0;
  const output = `${result.stdout ?? ''}\n${result.stderr ?? ''}`;
  const diagnostics = output.split('\n').filter((line) => /error TS\d+:/.test(line));
  return diagnostics.length > 0 && diagnostics.every((line) =>
    /error TS2307: Cannot find module '\$amplify\/env\/[^']+' or its corresponding type declarations\./.test(line)) ? 0 : 1;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const result = spawnSync(process.execPath, [
    fileURLToPath(new URL('../node_modules/typescript/bin/tsc', import.meta.url)),
    '--noEmit', '-p', 'amplify/tsconfig.json', '--types', 'node', '--pretty', 'false',
  ], { encoding: 'utf8', cwd: fileURLToPath(new URL('..', import.meta.url)) });
  process.stdout.write(result.stdout ?? '');
  process.stderr.write(result.stderr ?? '');
  if (result.error) console.error(result.error.message);
  process.exitCode = typecheckExitCode(result);
}
