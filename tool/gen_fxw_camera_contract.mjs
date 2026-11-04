/** 纯离线生成两端共享菜单值域夹具；不连接设备、不修改任何生产数据或编译器。 */
import { createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
// 可显式传入另一检出目录，避免在测试运行时依赖兄弟仓库。
const miniRoot = resolve(process.argv[2] || join(root, '../微信小程序大赛。'));
const require = createRequire(import.meta.url);
const dataFile = join(miniRoot, 'miniprogram/subpackages/detail/data/recipes.js');
const compilerFile = join(miniRoot, 'miniprogram/subpackages/detail/utils/cameraPreset.js');
const { recipes } = require(dataFile);
const { compileCameraRecipe } = require(compilerFile);
const shared = ['0xD190', '0xD192', '0xD195', '0xD196', '0xD197', '0xD199', '0xD19C', '0xD19A', '0xD19B', '0xD19D', '0xD19E', '0xD19F', '0xD1A0', '0xD1A1', '0xD1A2'];
const hash = text => createHash('sha256').update(text).digest('hex');
const input = recipes.map(row => ({ id: row.id, params: row.params }));
const cases = recipes.map(row => {
  const result = compileCameraRecipe(row);
  return { id: row.id, params: row.params,
    expectedWrites: Object.fromEntries(result.writes.filter(item => shared.includes(item.propertyCode)).map(item => [item.propertyCode, item.encodedValueHex])),
    reviewFields: result.unresolved.filter(item => item.sourceKey).map(item => ({ key: item.sourceKey, value: item.sourceValue })),
  };
});
const fixture = {
  _meta: { schemaVersion: 1, count: cases.length, source: 'FXW原文参数与小程序离线候选编译器；不比较设备可写状态',
    paramsSha256: hash(JSON.stringify(input)), compilerSha256: hash(readFileSync(compilerFile)), sharedPropertyCodes: shared }, cases,
};
const destination = join(root, 'test/golden/fxw_camera_contract.json');
writeFileSync(destination, JSON.stringify(fixture) + '\n');
console.log(`离线生成 ${cases.length} 条，${cases.reduce((n, row) => n + Object.keys(row.expectedWrites).length, 0)} 个共享属性；不改写生产数据。`);
