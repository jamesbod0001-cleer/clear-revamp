#!/usr/bin/env python3
"""Validate direct Meta access and save testing-only settings. Never sends a message or deploys."""
import argparse
import getpass
import json
import os
import re
import secrets
import subprocess
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

REGION = 'eu-west-1'
ACCOUNT = '682718097244'
APP = 'd13yzvq5dhw2v2'
ROOT = Path(__file__).resolve().parents[1]


def aws(*args):
    result = subprocess.run(['aws', '--region', REGION, '--no-cli-pager', *args],
                            capture_output=True, text=True, cwd=ROOT)
    if result.returncode:
        raise RuntimeError('AWS request failed. Check your AWS login and testing permissions; no error payload was printed.')
    return json.loads(result.stdout) if result.stdout.strip() else {}


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def put_secret(name, value):
    fd, filename = tempfile.mkstemp(prefix='cleer-whatsapp-secret-', suffix='.json')
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, 'w') as output:
            json.dump({'Name': name, 'Value': value, 'Type': 'SecureString', 'Overwrite': True}, output)
        aws('ssm', 'put-parameter', '--cli-input-json', 'file://' + filename)
    finally:
        os.unlink(filename)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check-only', action='store_true', help='Read-only validation; save no AWS settings.')
    parser.add_argument('--webhook-only', action='store_true', help='Stage inbound setup before migration; number verification/template approval may still be pending.')
    options = parser.parse_args()
    if aws('sts', 'get-caller-identity')['Account'] != ACCOUNT:
        raise RuntimeError('Wrong AWS account; nothing was saved.')
    branch = aws('amplify', 'get-branch', '--app-id', APP, '--branch-name', 'testing')['branch']
    settings = branch.get('environmentVariables', {})
    if any(settings.get(k, 'false') != 'false' for k in ['WHATSAPP_OTP_ENABLED', 'WHATSAPP_SUPPORT_ENABLED']):
        raise RuntimeError('Testing WhatsApp sending is already enabled; this tool will not modify an active sending integration.')
    phone_id = input('Dedicated sending Phone Number ID (not the phone number): ').strip()
    waba_id = input('WhatsApp Business Account ID (not the portfolio ID): ').strip()
    app_id = input('Meta developer App ID: ').strip()
    version = input('Graph API version shown in Meta API Setup [v27.0]: ').strip() or 'v27.0'
    template = input('Authentication template name [cleer_otp]: ').strip() or 'cleer_otp'
    language = input('Exact template language code [en]: ').strip() or 'en'
    if not (all(re.fullmatch(r'\d{5,30}', v) for v in [phone_id, waba_id, app_id])
            and re.fullmatch(r'[a-z0-9_]{1,512}', template)
            and re.fullmatch(r'[a-z]{2,3}(?:_[A-Z]{2})?', language)
            and re.fullmatch(r'v\d+\.0', version)):
        raise RuntimeError('Invalid IDs, template, language or API version; nothing was saved.')
    token = getpass.getpass('Meta system-user access token (hidden): ').strip()
    app_secret = getpass.getpass('Meta App secret for webhook signatures (hidden): ').strip()
    if not token or any(c.isspace() for c in token) or not re.fullmatch(r'[a-fA-F0-9]{32}', app_secret):
        raise RuntimeError('Invalid token/app-secret format; nothing was saved.')
    opener = urllib.request.build_opener(NoRedirect())

    def meta(path, params, bearer=token):
        url = f'https://graph.facebook.com/{version}/{path}?' + urllib.parse.urlencode(params)
        request = urllib.request.Request(url, headers={'Authorization': 'Bearer ' + bearer})
        try:
            with opener.open(request, timeout=15) as response:
                data = json.loads(response.read(1024 * 1024))
        except (urllib.error.URLError, ValueError):
            raise RuntimeError('Meta validation failed. Check token permissions, app/account access and API version. No provider payload was printed.') from None
        if not isinstance(data, dict) or 'error' in data:
            raise RuntimeError('Meta rejected credential validation; nothing was saved.')
        return data

    debug = meta('debug_token', {'input_token': token}, app_id + '|' + app_secret).get('data', {})
    if not debug.get('is_valid') or str(debug.get('app_id')) != app_id:
        raise RuntimeError('Token and App secret do not belong to the selected app; nothing was saved.')
    if not {'whatsapp_business_messaging', 'whatsapp_business_management'}.issubset(set(debug.get('scopes', []))):
        raise RuntimeError('Token needs WhatsApp messaging and management permissions; nothing was saved.')
    for key in ['expires_at', 'data_access_expires_at']:
        expiry = debug.get(key, 0)
        if expiry and expiry < time.time() + 7 * 86400:
            raise RuntimeError('Token expires too soon. Use a system-user token with sufficient lifetime; nothing was saved.')
    phones = meta(f'{waba_id}/phone_numbers', {'fields': 'id,display_phone_number,verified_name,code_verification_status', 'limit': '100'})
    phone = next((p for p in phones.get('data', []) if p.get('id') == phone_id), None)
    if not phone:
        raise RuntimeError('Sending number was not found in this WABA; nothing was saved.')
    if not options.webhook_only:
        if phone.get('code_verification_status') != 'VERIFIED':
            raise RuntimeError('Number is not verified yet. Use --webhook-only to stage setup without migrating the number.')
        templates = meta(f'{waba_id}/message_templates', {'name': template, 'fields': 'name,language,status,category,components', 'limit': '100'})
        approved = next((t for t in templates.get('data', []) if t.get('name') == template
                         and t.get('language') == language and t.get('status') == 'APPROVED'
                         and t.get('category') == 'AUTHENTICATION'), None)
        if not approved:
            raise RuntimeError('Approved authentication template with this exact name/language not found; nothing was saved.')
        buttons = [b for c in approved.get('components', []) if c.get('type') == 'BUTTONS' for b in c.get('buttons', [])]
        if not buttons or buttons[0].get('type') not in ('URL', 'OTP'):
            raise RuntimeError('Expected an authentication code button at index 0; nothing was saved.')
    if options.check_only:
        print('Meta access validated. No settings saved, deployment triggered or messages sent.')
        return
    conversion = subprocess.run(['node', '--input-type=module', '-e',
        "import { BackendIdentifierConversions as B } from '@aws-amplify/platform-core';"
        f"console.log(B.toStackName({{namespace:'{APP}',name:'testing',type:'branch'}}));"],
        cwd=ROOT, capture_output=True, text=True, check=True)
    match = re.fullmatch(r'amplify-' + APP + r'-testing-branch-([a-z0-9]+)', conversion.stdout.strip())
    if not match:
        raise RuntimeError('Could not determine testing secret scope; nothing was saved.')
    prefix = f'/amplify/{APP}/testing-branch-{match[1]}'
    put_secret(prefix + '/WHATSAPP_API_KEY', token)
    put_secret(prefix + '/WHATSAPP_META_APP_SECRET', app_secret)
    verify_path = prefix + '/WHATSAPP_WEBHOOK_VERIFY_TOKEN'
    exists = aws('ssm', 'describe-parameters', '--parameter-filters', f'Key=Name,Option=Equals,Values={verify_path}').get('Parameters')
    if not exists:
        put_secret(verify_path, secrets.token_urlsafe(32))
    settings.update({'WHATSAPP_OTP_URL': f'https://graph.facebook.com/{version}/{phone_id}/messages',
                     'WHATSAPP_OTP_TEMPLATE': template, 'WHATSAPP_OTP_LANGUAGE': language,
                     'WHATSAPP_BUSINESS_ACCOUNT_ID': waba_id, 'WHATSAPP_PHONE_NUMBER_ID': phone_id,
                     'WHATSAPP_WEBHOOK_ENABLED': 'true', 'WHATSAPP_SUPPORT_ENABLED': 'false', 'WHATSAPP_OTP_ENABLED': 'false'})
    fd, filename = tempfile.mkstemp(prefix='cleer-whatsapp-settings-', suffix='.json')
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, 'w') as output:
            json.dump({'appId': APP, 'branchName': 'testing', 'environmentVariables': settings}, output)
        aws('amplify', 'update-branch', '--cli-input-json', 'file://' + filename)
    finally:
        os.unlink(filename)
    print('Testing credentials saved; inbound webhook staged. Sending stays DISABLED. Nothing was deployed or sent.')
    print('After backend deployment, retrieve the verification token privately in your terminal:')
    print(f'aws ssm get-parameter --region {REGION} --name {verify_path} --with-decryption --query Parameter.Value --output text')
    print('Do not paste the verification token, access token or app secret into chat.')


if __name__ == '__main__':
    try:
        main()
    except (RuntimeError, subprocess.SubprocessError, KeyboardInterrupt) as error:
        print(str(error) if isinstance(error, RuntimeError) else 'Setup stopped; check AWS login and local prerequisites.')
        raise SystemExit(1)
