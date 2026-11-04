# 经典白边三栏页脚验收

- 2026-10-19：按用户第二张白条图1280×155重排；机身/镜头在左，官网原字标在中，浅灰竖线后为曝光/署名。去掉错位的by署名与时间行。
- 官方SVG前9个path原样提取，I红色#FB0020及I/F斜切缺口未改；PNG3530×590。原始SVG/提取SVG/渲染命令及来源留在tool/brand-source。
- 真红态：red-test.log，旧中栏红标质心0.8259，按期望失败；新版针对测试target-tests.log共92项通过。
- 全量all-tests.log：700项通过。analyze.log：No issues found。build.log：arm64 debug APK成功。
- 新版实际安装到PHK110；apk-delivery.json记录安装包、桌面包与构建包一致的SHA256。
- 手机首次导入本项目横图、切经典白边、镜头字段输入、参数/署名编辑、相册保存成功。真机输入示例仅为排版测试参数，不是读取EXIF结果。
- save-verification.json：800×622PNG，相册与私有成片逐字节一致，存在#FB0020鲜红像素。
- reference-landscape.png/reference-portrait.png/reference-footer.png：直接调用产品Painter及真实素材的本机视觉对照；字体环境另记，不冒充真机截图。
- phone-final-review.png：实际手机屏幕截图，已放入Codex侧边栏用于原生批注。
- 两张临时导入图已精确清理，保留本轮导出的相册照片和私有成片供用户查看；未改动原有用户照片或收藏。

本轮未操作富士相机；社交卡、拍立得和旧默认JSON/小程序版面不参与此次改动。
