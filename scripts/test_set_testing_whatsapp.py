"""Offline security checks: no AWS, Meta or message delivery calls are made."""
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import stat
import subprocess
import time
import unittest
from unittest.mock import patch
from urllib.parse import urlparse

spec = importlib.util.spec_from_file_location('whatsapp_setup', Path(__file__).with_name('set-testing-whatsapp.py'))
setup = importlib.util.module_from_spec(spec)
spec.loader.exec_module(setup)


class SetupTests(unittest.TestCase):
    def run_setup(self, flags=(), valid=True, verified=False, expires=0, scopes=None, wrong_account=False, fail_save=False):
        writes, temp_paths = [], []
        debug = {'is_valid': valid, 'app_id': '1601367207979790', 'scopes': scopes if scopes is not None else ['whatsapp_business_messaging', 'whatsapp_business_management'], 'expires_at': expires}

        def aws(*args):
            if args[0] == 'sts':
                return {'Account': 'other' if wrong_account else setup.ACCOUNT}
            if args[:2] == ('amplify', 'get-branch'):
                return {'branch': {'environmentVariables': {'EMAIL_SIGNUP_ENABLED': 'true', 'FLW_PAYMENTS_READY': 'false', 'KEEP': 'unchanged'}}}
            if args[:2] == ('ssm', 'describe-parameters'):
                return {'Parameters': []}
            filename = args[args.index('--cli-input-json') + 1][7:]
            path = Path(filename)
            temp_paths.append(path)
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            if fail_save:
                raise RuntimeError('AWS request failed')
            writes.append((args[:2], json.loads(path.read_text())))
            return {}

        class Response:
            def __init__(self, data): self.data = data
            def __enter__(self): return self
            def __exit__(self, *unused): pass
            def read(self, *unused): return json.dumps(self.data).encode()

        class Opener:
            def open(self, request, timeout):
                path = urlparse(request.full_url).path
                if path.endswith('/debug_token'): return Response({'data': debug})
                if path.endswith('/phone_numbers'): return Response({'data': [{'id': '1412846335252816', 'code_verification_status': 'VERIFIED' if verified else 'NOT_VERIFIED'}]})
                if path.endswith('/message_templates'): return Response({'data': [{'name': 'cleer_otp', 'language': 'en', 'status': 'APPROVED', 'category': 'AUTHENTICATION', 'components': [{'type': 'BUTTONS', 'buttons': [{'type': 'URL'}]}]}]})
                raise AssertionError('Unexpected Meta endpoint')

        output = io.StringIO()
        result = None
        with patch.object(setup, 'aws', side_effect=aws), patch.object(setup.urllib.request, 'build_opener', return_value=Opener()), \
             patch.object(setup.subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, stdout='amplify-d13yzvq5dhw2v2-testing-branch-8a7e7bcb99\n')), \
             patch('builtins.input', side_effect=['1412846335252816', '1234567890', '1601367207979790', 'v27.0', 'cleer_otp', 'en']), \
             patch.object(setup.getpass, 'getpass', side_effect=['test-access-token-private', '1' * 32]), \
             patch('sys.argv', ['set-testing-whatsapp.py', *flags]), contextlib.redirect_stdout(output):
            try: setup.main()
            except RuntimeError as e: result = str(e)
        self.assertTrue(all(not p.exists() for p in temp_paths))
        self.assertNotIn('test-access-token-private', output.getvalue())
        self.assertNotIn('1' * 32, output.getvalue())
        return writes, result

    def test_webhook_staging_preserves_payment_email_settings_and_never_enables_sending(self):
        writes, error = self.run_setup(['--webhook-only'])
        self.assertIsNone(error)
        branch = writes[-1][1]
        self.assertEqual(branch['branchName'], 'testing')
        settings = branch['environmentVariables']
        self.assertEqual(settings['WHATSAPP_WEBHOOK_ENABLED'], 'true')
        self.assertEqual(settings['WHATSAPP_SUPPORT_ENABLED'], 'false')
        self.assertEqual(settings['WHATSAPP_OTP_ENABLED'], 'false')
        self.assertEqual(settings['FLW_PAYMENTS_READY'], 'false')
        self.assertEqual(settings['EMAIL_SIGNUP_ENABLED'], 'true')
        self.assertEqual(settings['KEEP'], 'unchanged')
        self.assertTrue(all(w[1]['Name'].startswith('/amplify/d13yzvq5dhw2v2/testing-branch-8a7e7bcb99/') for w in writes[:-1]))
        self.assertNotIn('test-access-token-private', json.dumps(settings))

    def test_read_only_checks_do_not_save_credentials(self):
        writes, error = self.run_setup(['--check-only', '--webhook-only'])
        self.assertIsNone(error); self.assertEqual(writes, [])

    def test_unverified_number_cannot_pass_full_setup(self):
        writes, error = self.run_setup()
        self.assertIn('not verified', error); self.assertEqual(writes, [])

    def test_bad_or_short_lived_token_never_reaches_aws_writes(self):
        for options in [{'valid': False}, {'expires': int(time.time()) + 3600}, {'scopes': []}, {'wrong_account': True}]:
            writes, error = self.run_setup(['--webhook-only'], **options)
            self.assertIsNotNone(error); self.assertEqual(writes, [])

    def test_secret_files_are_removed_when_aws_save_fails(self):
        writes, error = self.run_setup(['--webhook-only'], fail_save=True)
        self.assertIn('AWS request failed', error); self.assertEqual(writes, [])

    def test_full_setup_checks_verified_number_and_approved_template_without_enabling_sends(self):
        writes, error = self.run_setup(verified=True)
        self.assertIsNone(error)
        self.assertEqual(writes[-1][1]['environmentVariables']['WHATSAPP_OTP_ENABLED'], 'false')


if __name__ == '__main__': unittest.main()
