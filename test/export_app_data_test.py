"""APP静态导出与源同源验证；只读小程序，负例写临时目录。"""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
MINI = ROOT.parent / '微信小程序大赛。'
SCRIPT = ROOT / 'tool/export_app_data.js'
FILES = ['recipes.json', 'recipes-lite.json', 'image-sizes.json', 'mock-recipes.json', 'recipe-selection.json', 'manifest.json']
SOURCES = ['miniprogram/subpackages/detail/data/recipes.js', 'miniprogram/data/recipes-lite.js', 'miniprogram/subpackages/detail/data/imageSizes.js', 'miniprogram/subpackages/detail/data/mockRecipes.js']

def source_json(relative):
    return json.loads(subprocess.check_output(['node', '-e', 'process.stdout.write(JSON.stringify(require(process.argv[1])))', str(MINI/relative)], text=True))

def run_export(out, source=MINI, facts=None):
    args = ['node', str(SCRIPT), str(source), str(out)]
    if facts is not None:
        args += ['--image-size-facts', str(facts)]
    return subprocess.run(args, text=True, capture_output=True)

class ExportDataTest(unittest.TestCase):
    def setUp(self):
        self.assertTrue(SCRIPT.exists(), '缺少APP内可重跑静态导出器')

    def test_selection_keeps_first_variant_without_changing_source_or_personal_data(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = run_export(tmp)
            self.assertEqual(result.returncode, 0, result.stderr)
            policy_path = Path(tmp)/'recipe-selection.json'
            self.assertTrue(policy_path.exists(), '缺少可重跑的静态展示选择规则')
            policy = json.loads(policy_path.read_text())
            source = source_json(SOURCES[0])['recipes']
            expected = [r['id'] for r in source if r['sourceFacts']['variant'] == 1]
            hidden = [r['id'] for r in source if r['sourceFacts']['variant'] != 1]
            self.assertEqual(policy['selectedIds'], expected)
            self.assertEqual(policy['hiddenIds'], hidden)
            self.assertEqual((len(expected), len(hidden)), (329, 31))
            self.assertEqual(len(policy['groups']), 14)
            self.assertEqual(json.loads((Path(tmp)/'recipes.json').read_text())['recipes'], source)

    def test_actual_assets_match_source_and_fixed_identity_migration(self):
        full = json.loads((ROOT/'assets/data/recipes.json').read_text())
        lite = json.loads((ROOT/'assets/data/recipes-lite.json').read_text())
        self.assertEqual(full, source_json(SOURCES[0]))
        self.assertEqual(lite, source_json(SOURCES[1]))
        old = set(json.loads((ROOT/'test/fixtures/static_recipe_ids_20260830.json').read_text())['ids'])
        new = {r['id'] for r in full['recipes']}
        self.assertEqual(len(new), 360)
        self.assertEqual((len(old & new), len(new-old), len(old-new)), (328, 32, 30))
        self.assertTrue(all(r['params'].get('Film Simulation') for r in full['recipes']))
        self.assertEqual(sum(len(r['params']) for r in full['recipes']), 4555)
        self.assertEqual(len({(r['url'], r['sourceFacts']['variant']) for r in full['recipes']}), 360)

    def test_export_preserves_source_objects_https_and_is_byte_idempotent(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp)/'data'; out.mkdir()
            sentinel = out/'curated-recipes.json'; sentinel.write_bytes(b'PERSONAL-DATA-UNCHANGED')
            result = run_export(out)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(json.loads((out/'recipes.json').read_text()), source_json(SOURCES[0]))
            self.assertEqual(json.loads((out/'recipes-lite.json').read_text()), source_json(SOURCES[1]))
            expected_sizes = source_json(SOURCES[2])
            actual_sizes = json.loads((out/'image-sizes.json').read_text())
            self.assertEqual(len(expected_sizes), 960)
            self.assertEqual(len(actual_sizes), 963)
            for key,value in expected_sizes.items(): self.assertEqual(actual_sizes[key], value)
            facts = json.loads((ROOT/'tool/fxw_image_sizes.json').read_text())['facts']
            for f in facts: self.assertEqual(actual_sizes[f['url']], [f['width'], f['height']])
            self.assertEqual(json.loads((out/'mock-recipes.json').read_text()), source_json(SOURCES[3])['MOCK_RECIPES'])
            first = {name:(out/name).read_bytes() for name in FILES}
            self.assertEqual(run_export(out).returncode, 0)
            self.assertEqual(first, {name:(out/name).read_bytes() for name in FILES})
            self.assertEqual(sentinel.read_bytes(), b'PERSONAL-DATA-UNCHANGED')
            manifest = json.loads(first['manifest.json'])
            self.assertEqual(manifest['imageSizes']['sourceCount'], 960)
            self.assertEqual(manifest['imageSizes']['supplementalCount'], 3)
            self.assertTrue(manifest['allPassed'])
            for f in manifest['files']:
                self.assertEqual(hashlib.sha256(first[f['file']]).hexdigest(), f['sha256'])

    def test_invalid_source_aborts_before_touching_existing_assets(self):
        with tempfile.TemporaryDirectory() as tmp:
            source=Path(tmp)/'source'; out=Path(tmp)/'out';out.mkdir()
            for relative in SOURCES:
                destination=source/relative;destination.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(MINI/relative,destination)
            full=source_json(SOURCES[0]);del full['recipes'][0]['params']['Film Simulation']
            (source/SOURCES[0]).write_text('module.exports = '+json.dumps(full)+';')
            for name in FILES:(out/name).write_bytes(b'EXISTING')
            result=run_export(out,source=source)
            self.assertNotEqual(result.returncode,0)
            self.assertIn('Film Simulation',result.stderr)
            self.assertTrue(all((out/name).read_bytes()==b'EXISTING' for name in FILES))

    def test_missing_or_unproven_supplemental_dimensions_abort_without_overwrite(self):
        with tempfile.TemporaryDirectory() as tmp:
            out=Path(tmp)/'out';out.mkdir();facts=Path(tmp)/'facts.json'
            for name in FILES:(out/name).write_bytes(b'EXISTING')
            facts.write_text('{"facts":[]}')
            self.assertNotEqual(run_export(out,facts=facts).returncode,0)
            self.assertTrue(all((out/name).read_bytes()==b'EXISTING' for name in FILES))
            bad=json.loads((ROOT/'tool/fxw_image_sizes.json').read_text());bad['facts'][0]['htmlSha256']='0'*64;facts.write_text(json.dumps(bad))
            self.assertNotEqual(run_export(out,facts=facts).returncode,0)
            self.assertTrue(all((out/name).read_bytes()==b'EXISTING' for name in FILES))

if __name__ == '__main__': unittest.main()
