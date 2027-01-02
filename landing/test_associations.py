import json
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from build import build_associations


class Associations(unittest.TestCase):
    def test_each_host_and_missing_configuration(self):
        with TemporaryDirectory() as tmp, patch.dict(os.environ, clear=True):
            www, app = Path(tmp) / 'landing', Path(tmp) / 'web'
            team = 'AB12345678'
            fp = ':'.join(['ab'] * 32)
            os.environ.update(APPLE_TEAM_ID=team,
                              ANDROID_SHA256_CERT_FINGERPRINTS=fp + ',' + fp.replace('ab', 'cd'))
            build_associations(www, app)
            for root, paths in [(www, ['/invite/*', '/pray/*']), (app, ['/invite/*'])]:
                well = root / '.well-known'
                apple = json.loads((well / 'apple-app-site-association').read_text())
                self.assertEqual(apple['applinks']['details'], [
                    {'appID': team + '.com.amenmoa.app', 'paths': paths}])
                android = json.loads((well / 'assetlinks.json').read_text())
                self.assertEqual(android[0]['target']['package_name'], 'com.amenmoa.app')
                self.assertEqual(android[0]['target']['sha256_cert_fingerprints'],
                                 [fp.upper(), fp.upper().replace('AB', 'CD')])
            os.environ.clear()
            build_associations(www, app)
            for root in (www, app):
                well = root / '.well-known'
                apple = json.loads((well / 'apple-app-site-association').read_text())
                self.assertEqual(apple['applinks']['details'], [])
                self.assertEqual(json.loads((well / 'assetlinks.json').read_text()), [])
            os.environ['ANDROID_SHA256_CERT_FINGERPRINTS'] = 'AA:BB'
            with self.assertRaises(ValueError):
                build_associations(www, app)
