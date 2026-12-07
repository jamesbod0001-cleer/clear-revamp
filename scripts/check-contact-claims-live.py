#!/usr/bin/env python3
"""Live check on TESTING only: one email per account, Gmail spellings counted as one.

  python3 scripts/check-contact-claims-live.py

Creates two throwaway sign-in accounts with confirmed (made-up) Gmail addresses, opens a profile for the first,
and expects the second, using a dotted +tag spelling of the same address, to be refused with CONTACT_IN_USE.
Removes both accounts, their profile rows and claims, and the temporary sign-in client afterwards, whatever happens.
No codes or emails are sent (sign-in service told to suppress messages).
"""
import json, pathlib, secrets, subprocess, sys, tempfile, urllib.request, os, hashlib

POOL = 'eu-west-1_nxYdSXpxO'; ACCOUNT = '682718097244'; API_ID = 'lcq52hc3hfgvdjlwgrpy4dksay'; REGION = 'eu-west-1'
REPO = pathlib.Path(__file__).resolve().parent.parent
ENV = {**os.environ, 'AWS_REGION': REGION, 'AWS_DEFAULT_REGION': REGION}

def aws(*args, body=None):
    cmd = ['aws', *args, '--output', 'json']; path = None
    try:
        if body is not None:
            f = tempfile.NamedTemporaryFile('w', delete=False, suffix='.json'); json.dump(body, f); f.close(); path = f.name; os.chmod(path, 0o600)
            cmd += ['--cli-input-json', 'file://' + path]
        r = subprocess.run(cmd, env=ENV, capture_output=True, text=True)
        if r.returncode: raise RuntimeError('AWS ' + ' '.join(args[:2]) + ': ' + r.stderr.strip()[:300])
        return json.loads(r.stdout) if r.stdout.strip() else {}
    finally:
        if path: os.unlink(path)

def gql(url, token, query, variables):
    req = urllib.request.Request(url, data=json.dumps({'query': query, 'variables': variables}).encode(), headers={'Content-Type': 'application/json', 'Authorization': token})
    with urllib.request.urlopen(req, timeout=40) as r: return json.load(r)

def main():
    assert aws('sts', 'get-caller-identity')['Account'] == ACCOUNT, 'not the testing account'
    outputs = json.loads((REPO / 'amplify_outputs.json').read_text()); assert outputs['auth']['user_pool_id'] == POOL
    url = outputs['data']['url']
    tables = {s['name'][:-5]: s['dynamodbConfig']['tableName'] for s in aws('appsync', 'list-data-sources', '--api-id', API_ID)['dataSources'] if s['name'].endswith('Table') and s.get('dynamodbConfig')}
    tag = secrets.token_hex(4)
    local = 'cleerqa' + tag
    spellings = {'first': local + '@gmail.com', 'second': local[:4] + '.' + local[4:] + '+2@gmail.com'}
    client = aws('cognito-idp', 'create-user-pool-client', body={'UserPoolId': POOL, 'ClientName': 'contact-check-' + tag, 'GenerateSecret': False,
        'ExplicitAuthFlows': ['ALLOW_ADMIN_USER_PASSWORD_AUTH', 'ALLOW_REFRESH_TOKEN_AUTH'], 'AuthSessionValidity': 3})['UserPoolClient']['ClientId']
    made = {}; results = []
    try:
        for i, (role, email) in enumerate(spellings.items()):
            password = secrets.token_urlsafe(24) + 'aA1!'
            user = aws('cognito-idp', 'admin-create-user', body={'UserPoolId': POOL, 'Username': f'contactcheck_{tag}_{role}', 'MessageAction': 'SUPPRESS', 'TemporaryPassword': password,
                'UserAttributes': [{'Name': k, 'Value': v} for k, v in {'email': email, 'email_verified': 'true', 'phone_number': f'+1202555{secrets.randbelow(10000):04d}',
                'phone_number_verified': 'false', 'given_name': 'QA', 'family_name': role}.items()]})['User']
            sub = {a['Name']: a['Value'] for a in user['Attributes']}['sub']; made[role] = (user['Username'], sub)
            aws('cognito-idp', 'admin-set-user-password', body={'UserPoolId': POOL, 'Username': user['Username'], 'Password': password, 'Permanent': True})
            token = aws('cognito-idp', 'admin-initiate-auth', body={'UserPoolId': POOL, 'ClientId': client, 'AuthFlow': 'ADMIN_USER_PASSWORD_AUTH',
                'AuthParameters': {'USERNAME': user['Username'], 'PASSWORD': password}})['AuthenticationResult']['IdToken']
            identity = f'{REGION}:{secrets.token_hex(4)}-1111-4111-8111-{secrets.token_hex(6)}'
            r = gql(url, token, 'mutation($i: AWSJSON!) { clientWrite(action: "syncProfile", input: $i) }', {'i': json.dumps({'identityId': identity})})
            messages = [e.get('message', '') for e in r.get('errors') or []]
            results.append((role, email.split('@')[0][:6] + '…', 'profile created' if not messages else messages[0].split('|')[0]))
        print('\n'.join(f'{role}: {shown} -> {outcome}' for role, shown, outcome in results))
        ok = results[0][2] == 'profile created' and results[1][2] == 'CONTACT_IN_USE'
        print('PASS: the second spelling of the same Gmail address was refused' if ok else 'FAIL')
        return 0 if ok else 1
    finally:
        for username, sub in made.values():
            try: aws('cognito-idp', 'admin-delete-user', body={'UserPoolId': POOL, 'Username': username})
            except Exception as e: print('cleanup:', e)
            try: aws('dynamodb', 'delete-item', body={'TableName': tables['User'], 'Key': {'id': {'S': sub}}})
            except Exception as e: print('cleanup:', e)
        claims = aws('dynamodb', 'scan', '--table-name', tables['IdentityClaim'])['Items']
        for c in claims:
            if c.get('userId', {}).get('S') in {s for _, s in made.values()}:
                aws('dynamodb', 'delete-item', body={'TableName': tables['IdentityClaim'], 'Key': {'id': c['id']}})
        aws('cognito-idp', 'delete-user-pool-client', '--user-pool-id', POOL, '--client-id', client)

if __name__ == '__main__':
    sys.exit(main())
