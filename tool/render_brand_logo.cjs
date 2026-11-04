// 从官网原始路径等比栅格化；不重描、变色或补齐斜切缺口。
const path = require('node:path');
const sharp = require(require.resolve('sharp', {
  paths: process.env.CODEX_NODE_PACKAGES ? [process.env.CODEX_NODE_PACKAGES] : [process.cwd()],
}));
const root = path.resolve(__dirname, '..');
sharp(path.join(__dirname, 'brand-source/fujifilm-wordmark.svg'), { density: 1440 })
  .resize(3530, 590)
  .png()
  .toFile(path.join(root, 'assets/brand/fujifilm-logo.png'))
  .then(({width,height}) => console.log(`FUJIFILM ${width}×${height}`))
  .catch((error) => { console.error(error); process.exitCode = 1; });
