#!/usr/bin/env python3
"""Read-only validation of testing live credentials. Never prints secrets or initiates payments."""
import json
import os
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

APP = 'd13yzvq5dhw2v2'
REGION = 'eu-west-1'

def aws(*args):
    result = subprocess.run(['aws', *args, '--region', REGION, '--output', 'json'], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError('AWS configuration check failed; renew the authorized AWS session.')
    return json.loads(result.stdout)

def request(url, data=None, headers=None):
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data=data, headers=headers or {}), timeout=20) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        raise RuntimeError(f'Flutterwave rejected the credential check (HTTP {error.code}).') from None

def main():
    if aws('sts', 'get-caller-identity')['Account'] != '682718097244':
        raise RuntimeError('Unexpected AWS account; stopping.')
    paths = [p['Name'] for p in aws('ssm', 'describe-parameters')['Parameters']]
    def secret(key):
        candidates = [p for p in paths if p.endswith('/' + key) and f'/{APP}/testing-branch-' in p]
        if not candidates:
            candidates = [p for p in paths if p.endswith('/' + key) and f'/shared/{APP}/' in p]
        if len(candidates) != 1:
            raise RuntimeError(f'{key} is missing or ambiguous for testing.')
        value = aws('ssm', 'get-parameter', '--name', candidates[0], '--with-decryption')['Parameter']['Value']
        if not value or value.lower().startswith(('placeholder', 'changeme', 'replace', 'disabled')):
            raise RuntimeError(f'{key} needs a valid live value.')
        return value
    client_id, client_secret = secret('FLW_PROD_CLIENT_ID'), secret('FLW_PROD_CLIENT_SECRET')
    secret('FLW_LIVE_SECRET_HASH')
    token = request('https://idp.flutterwave.com/realms/flutterwave/protocol/openid-connect/token',
                    urllib.parse.urlencode({'grant_type': 'client_credentials', 'client_id': client_id, 'client_secret': client_secret}).encode(),
                    {'Content-Type': 'application/x-www-form-urlencoded'}).get('access_token')
    if not token:
        raise RuntimeError('Production authentication returned no access token.')
    request('https://f4bexperience.flutterwave.com/banks?country=NG', headers={'Authorization': 'Bearer ' + token})
    if os.environ.get('FLW_HOSTED_CARDS_ENABLED') == 'true':
        hosted_key = secret('FLW_V3_LIVE_SECRET_KEY')
        secret('FLW_V3_LIVE_WEBHOOK_HASH')
        if 'TEST' in hosted_key.upper():
            raise RuntimeError('Optional legacy hosted checkout still has a sandbox key.')
        result = request('https://api.flutterwave.com/v3/balances', headers={'Authorization': 'Bearer ' + hosted_key})
        if result.get('status') != 'success':
            raise RuntimeError('Optional legacy hosted checkout credential validation failed.')
    print('Testing production v4 credentials passed read-only checks. No money moved.')
    print('Live webhook hash is present; verify the merchant dashboard routes testing events to the deployed testing webhook.')

if __name__ == '__main__':
    try:
        main()
    except Exception as error:
        print(str(error) if isinstance(error, RuntimeError) else 'Live readiness check could not complete.', file=sys.stderr)
        sys.exit(1)
