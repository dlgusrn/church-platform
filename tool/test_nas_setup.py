import contextlib
import io
from pathlib import Path
import runpy
import tempfile
import unittest

base = Path(__file__).resolve().parents[1] / 'deploy/pilot'
setup = runpy.run_path(str(base/'configure-nas.py'))
check = runpy.run_path(str(base/'check-nas.py'))['check']


class Client:
    reachable = True

    def __init__(self, *args, verify):
        assert verify

    def __enter__(self):
        return self

    def __exit__(self, *args):
        pass

    def list_directory(self, folder, limit):
        assert limit == 1
        if folder == '/bad':
            raise RuntimeError('PRIVATE')


class SetupTest(unittest.TestCase):
    def test_http(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/'local'
            url = 'http://example.test:5555'
            path.write_text(f'SYNOLOGY_BASE_URL={url}\nSYNOLOGY_USERNAME=test\n'
                            'SYNOLOGY_PASSWORD=PRIVATE\nSYNOLOGY_VIDEO_ROOT=/video\nSYNOLOGY_ALLOW_HTTP=1\n')
            read = setup['local_settings']
            with self.assertRaises(SystemExit):
                read(path,url,False)
            for bad in ['http://other', url+'0', 'http://example.test']:
                with self.assertRaises(SystemExit):
                    read(path,bad,False,True)
            for bad in ['http://u:p@host', url+'?token=x', url+'/#unknown', 'http://', 'ftp://host']:
                with self.assertRaises(ValueError):
                    read(path,bad,False,True)
            with contextlib.redirect_stderr(io.StringIO()) as err, contextlib.redirect_stdout(io.StringIO()) as log:
                env = read(path,url+'/#/signin',False,True)
                self.assertEqual(env['SYNOLOGY_BASE_URL'],url)
                self.assertEqual(env.pop('SYNOLOGY_ALLOW_HTTP'),'1')
                self.assertFalse(check(env,Client))
                self.assertTrue(check(dict(env,SYNOLOGY_ALLOW_HTTP='1'),Client))
                self.assertNotIn('SYNOLOGY_ALLOW_HTTP',read(path,'https://host',False,True))
            self.assertNotIn('PRIVATE',err.getvalue()+log.getvalue())

    def test_settings(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/'local'
            path.write_text("DATABASE_URL=PRIVATE_DB\nSYNOLOGY_USERNAME=test\nSYNOLOGY_PASSWORD='PRIVATE $ # !'\nSYNOLOGY_VIDEO_ROOT='/교회 영상'\n")
            read = setup['local_settings']
            for url in ['ftp://host', 'https://user:pass@host', 'https://host?token=abc', 'https://host:99999']:
                with self.assertRaises(ValueError):
                    read(path,url,False)
            env = read(path,'https://host:5001',False)
            self.assertEqual(len(env),5)
            self.assertNotIn('DATABASE_URL',env)
            self.assertEqual(env['SYNOLOGY_AUDIO_ROOT'],'/music')
            self.assertEqual(env['SYNOLOGY_VIDEO_ROOT'],'/교회 영상')
            self.assertIn(b'"PRIVATE $ # !"',setup['encode'](env))
            target = Path(tmp)/'target'
            setup['replace'](target,b'new')
            self.assertEqual(target.stat().st_mode & 0o777,0o600)
            setup['replace'](target,None)
            self.assertFalse(target.exists())
            with contextlib.redirect_stdout(io.StringIO()) as log:
                self.assertTrue(check(env,Client))
                self.assertFalse(check(dict(env,SYNOLOGY_VIDEO_ROOT='/bad'),Client))
                self.assertFalse(check({},Client))
            self.assertNotIn('PRIVATE',log.getvalue())


if __name__ == '__main__':
    unittest.main()
