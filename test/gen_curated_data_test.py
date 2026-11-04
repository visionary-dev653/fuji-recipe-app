"""云端快照必须作为权威输入；测试不访问云端。"""
import contextlib
import importlib.util
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('gen_curated', ROOT / 'tool/gen_curated_data.py')
gen = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gen)


class CloudSnapshotTest(unittest.TestCase):
    def test_snapshot_filters_drafts_without_using_stale_cache(self):
        source = json.loads((ROOT / 'docs/evidence/线上收录快照-20261018.json').read_text())
        source[0]['params']['色彩'] = '+4'
        source.append({**source[0], 'id': 'draft-only', 'status': 'draft'})
        with tempfile.TemporaryDirectory() as tmp:
            snapshot = Path(tmp) / 'snapshot.json'
            snapshot.write_text(json.dumps(source))
            with patch.object(gen, 'OUT_DIR', tmp), patch.object(sys, 'argv', ['gen', '--cloud-snapshot', str(snapshot)]), contextlib.redirect_stdout(io.StringIO()):
                gen.main()
            full = json.loads((Path(tmp) / 'curated-recipes.json').read_text())
            lite = json.loads((Path(tmp) / 'curated-recipes-lite.json').read_text())
            self.assertEqual(full['meta']['count'], 27)
            self.assertEqual({r['id'] for r in full['recipes']}, {r['id'] for r in lite['recipes']})
            actual = next(r for r in full['recipes'] if r['id'] == source[0]['id'])
            self.assertEqual(actual['params'], source[0]['params'])
            self.assertEqual(actual['titleZh'], source[0]['titleZh'])
            self.assertRegex(actual['cameraName'], r'^[A-Z0-9 ]{1,14}$')
            self.assertEqual(full['meta']['source']['collection'], 'curated_recipes')

    def test_unknown_camera_name_aborts_before_replacing_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            snapshot = Path(tmp) / 'snapshot.json'
            snapshot.write_text(json.dumps([{'id': 'new-recipe', 'status': 'published'}]))
            with patch.object(gen, 'OUT_DIR', tmp), patch.object(sys, 'argv', ['gen', '--cloud-snapshot', str(snapshot)]), contextlib.redirect_stdout(io.StringIO()):
                with self.assertRaisesRegex(SystemExit, '相机名称'):
                    gen.main()
            self.assertFalse((Path(tmp) / 'curated-recipes.json').exists())


if __name__ == '__main__':
    unittest.main()
