#!/usr/bin/env python3
"""Switches "Cleer asks shops for buyers" on or off for the testing environment.

The feature (amplify/functions/shared/shop-ask.ts) is off until the approved WhatsApp template's Termii id is saved
in the small key-value table as CONFIG#shopAsk. No deploy is needed: the next search or question reads it.

  scripts/shop-ask-switch.py status
  scripts/shop-ask-switch.py on <termii-template-id>
  scripts/shop-ask-switch.py off
  scripts/shop-ask-switch.py unstop +2348012345678     (a shop that said STOP by mistake and asks to be messaged again)

Testing only: the table is found from the testing branch's growth-action function, and any other branch is refused.
"""
import json, re, subprocess, sys

APP, BRANCH, REGION = 'd13yzvq5dhw2v2', 'testing', 'eu-west-1'


def aws(*args):
    return json.loads(subprocess.run(['aws', *args, '--region', REGION, '--output', 'json'], check=True, capture_output=True, text=True).stdout or 'null')


def table():
    names = []
    token = None
    while True:
        page = aws('lambda', 'list-functions', *(['--starting-token', token] if token else []))
        names += [f['FunctionName'] for f in page['Functions']]
        token = page.get('NextToken')
        if not token:
            break
    prefix = f'amplify-{APP}-{BRANCH[:2]}'
    fn = next((n for n in names if n.startswith(prefix) and 'growthactionlambda' in n.lower()), None)
    if not fn:
        sys.exit('The testing growth-action function was not found. Are you signed in to the right AWS account?')
    env = aws('lambda', 'get-function-configuration', '--function-name', fn)['Environment']['Variables']
    if env.get('AWS_BRANCH', BRANCH) != BRANCH or not env.get('AI_BUDGET_TABLE'):
        sys.exit('That function is not the testing branch, or has no key-value table. Nothing was changed.')
    return env['AI_BUDGET_TABLE']


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'status'
    name = table()
    key = json.dumps({'id': {'S': 'CONFIG#shopAsk'}})
    if cmd == 'status':
        item = aws('dynamodb', 'get-item', '--table-name', name, '--key', key, '--consistent-read') or {}
        template = item.get('Item', {}).get('template', {}).get('S')
        print(f'ON, template {template}' if template else 'OFF')
    elif cmd == 'on':
        template = sys.argv[2] if len(sys.argv) > 2 else ''
        if not re.fullmatch(r'[A-Za-z0-9-]{4,64}', template):
            sys.exit('Give the approved template\'s Termii id: scripts/shop-ask-switch.py on <id>')
        aws('dynamodb', 'put-item', '--table-name', name, '--item', json.dumps({'id': {'S': 'CONFIG#shopAsk'}, 'template': {'S': template}}))
        print(f'ON, template {template}')
    elif cmd == 'off':
        aws('dynamodb', 'delete-item', '--table-name', name, '--key', key)
        print('OFF')
    elif cmd == 'unstop':
        number = sys.argv[2] if len(sys.argv) > 2 else ''
        if not re.fullmatch(r'\+234[789]\d{9}', number):
            sys.exit('Give the shop\'s number as +234XXXXXXXXXX.')
        aws('dynamodb', 'delete-item', '--table-name', name, '--key', json.dumps({'id': {'S': f'SHOPSTOP#{number}'}}))
        print(f'{number} can be asked again.')
    else:
        sys.exit(__doc__)


if __name__ == '__main__':
    main()
