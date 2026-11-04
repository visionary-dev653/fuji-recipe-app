# 经典白边 FUJIFILM 字标与三栏页脚（2026-10-19）

当前素材 `assets/brand/fujifilm-logo.png` 来自富士官网矢量字标，不再使用此前的 AI 近似版本。

- 说明页：https://holdings.fujifilm.com/en/about/brand/logo
- 官网原文件：https://holdings.fujifilm.com/themes/custom/fujifilm_com_g2/common/img/fujifilm_corporate_logo.svg
- 原文件存档：`fujifilm-corporate-official.svg`，原 viewBox 为 `0 0 180 50`。
- `fujifilm-wordmark.svg` 仅提取原 SVG 前 9 条字标路径，去掉下方口号，路径 d/fill 不变；viewBox 为 `1.7 1 176.5 29.5`。
- 第四个字母 I 的红色为原文件 `#FB0020`，斜切、留白、邻近 F 的轮廓均由原始路径保留，不重描、不填补缺口。
- PNG 以同一矢量等比栅格化到 `3530×590`，透明背景。预览及导出取完整字面，无旧 AI 留白裁样。
- 可复现命令：`node tool/render_brand_logo.cjs`，运行环境需安装 sharp（或以 CODEX_NODE_PACKAGES 指向含 sharp 的 node_modules）。

经典白边新页脚按用户参考白条 `1280×155` 比例计算：左侧机身和镜头，中间字标，右侧分隔线、拍摄参数、署名。没有时间行，不给署名额外加 by。未提供的信息留空。

旧小程序原 PNG 和此前 AI 素材的证据保留；`tool/make_crisp_logo.py` 只适用于历史版本，不用于本字标构建。

本轮证据：`docs/evidence/footer-reference-20261019/`。
