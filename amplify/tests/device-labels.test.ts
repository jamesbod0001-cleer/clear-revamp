import test from 'node:test';
import assert from 'node:assert/strict';
import { cleanDeviceLabel, labelsOf, myDeviceLabels, rememberCallerDevice, saveDeviceLabel } from '../functions/shared/device-labels';

/** Ngozi signs in on her Tecno and on a new iPhone; each phone sends its own label right after signing in. */
const ON = { ACCOUNT_SECURITY_TABLE: 'security', USER_POOL_ID: 'pool' };
const TECNO = 'eu-west-1_tecno', IPHONE = 'eu-west-1_iphone';

class Table {
  rows = new Map<string, any>();
  async send(command: any): Promise<any> {
    const kind = command.constructor.name, input = command.input;
    if (kind === 'PutCommand') { this.rows.set(input.Item.id, { ...input.Item }); return {}; }
    if (kind === 'BatchGetCommand') {
      const [table, { Keys }] = Object.entries(input.RequestItems)[0] as [string, { Keys: { id: string }[] }];
      return { Responses: { [table]: Keys.map(k => this.rows.get(k.id)).filter(Boolean) } };
    }
    throw new Error(`unexpected ${kind}`);
  }
}

class SignIn {
  sent: [string, any][] = [];
  constructor(public devices: any[]) {}
  async send(command: any): Promise<any> {
    const kind = command.constructor.name, input = command.input;
    this.sent.push([kind, input]);
    if (kind === 'ListUsersCommand') return { Users: [{ Username: 'ngozi' }] };
    if (kind === 'AdminListDevicesCommand') return { Devices: this.devices };
    return {};
  }
}

test('a label is cleaned to a short plain name', () => {
  assert.equal(cleanDeviceLabel('iPhone 15 · iOS 27.2'), 'iPhone 15 · iOS 27.2');
  assert.equal(cleanDeviceLabel('  Tecno   Camon 20 (Android 14) '), 'Tecno Camon 20 (Android 14)');
  assert.equal(cleanDeviceLabel('<b>Your usual phone</b>\n'), 'b Your usual phone b');
  assert.equal(cleanDeviceLabel('x'.repeat(80))!.length, 40);
  for (const bad of ['', '   ', '<>{}', null, 42, undefined]) assert.equal(cleanDeviceLabel(bad), null);
});

test('labels are filed under the device in the sign-in token, and the devices page gets only its own account\'s', async () => {
  const store = new Table();
  assert.equal(await saveDeviceLabel('ngozi', IPHONE, 'iPhone 15 · iOS 27.2', { store, source: ON, now: 1 }), true);
  assert.equal(await saveDeviceLabel('ngozi', TECNO, 'Tecno Camon 20', { store, source: ON, now: 1 }), true);
  // Someone else's label on a key Ngozi's account doesn't list is never shown to her.
  await saveDeviceLabel('emeka', 'eu-west-1_emeka', 'Emeka phone', { store, source: ON, now: 1 });
  // Nothing without a device key or a usable label.
  assert.equal(await saveDeviceLabel('ngozi', null, 'iPhone', { store, source: ON }), false);
  assert.equal(await saveDeviceLabel('ngozi', TECNO, '<>', { store, source: ON }), false);
  const cognito = new SignIn([{ DeviceKey: TECNO }, { DeviceKey: IPHONE }, { DeviceKey: 'eu-west-1_no-label' }]);
  assert.deepEqual(await myDeviceLabels('ngozi', { cognito, store, source: ON }), { labels: { [IPHONE]: 'iPhone 15 · iOS 27.2', [TECNO]: 'Tecno Camon 20' } });
  assert.deepEqual(await labelsOf('ngozi', ['eu-west-1_emeka'], { store, source: ON }), {});
});

test('"remember this phone" marks the device in the sign-in token, never a key the phone keeps', async () => {
  const cognito = new SignIn([{ DeviceKey: TECNO }, { DeviceKey: IPHONE }]);
  assert.deepEqual(await rememberCallerDevice('ngozi', IPHONE, { cognito, source: ON }), { ok: true, remembered: true });
  const updates = cognito.sent.filter(s => s[0] === 'AdminUpdateDeviceStatusCommand').map(s => s[1]);
  assert.deepEqual(updates, [{ UserPoolId: 'pool', Username: 'ngozi', DeviceKey: IPHONE, DeviceRememberedStatus: 'remembered' }]);
  // A token that names no device, or one this account doesn't list, changes nothing.
  for (const key of [null, 'eu-west-1_other-account']) {
    const quiet = new SignIn([{ DeviceKey: TECNO }]);
    await assert.rejects(rememberCallerDevice('ngozi', key, { cognito: quiet, source: ON }), /DEVICE_UNKNOWN/);
    assert.equal(quiet.sent.filter(s => s[0] === 'AdminUpdateDeviceStatusCommand').length, 0);
  }
});
