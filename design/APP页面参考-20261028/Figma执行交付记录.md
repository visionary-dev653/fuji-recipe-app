# 胶片配方顾问 APP · Figma 执行与交付记录

日期：2026-10-28
状态：主要设计已保存；受 Figma Starter MCP 调用额度限制，最终收尾未完成。

## 直接打开

[打开可编辑 Figma 文件：配方库首页](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-4)

本次执行对象为 Android 优先的 Flutter APP。依据同目录的《给Figma的执行提示词.md》《设计交接说明.md》，保留配方库 / 玩法 / 我的配方三导航、圆形加号入口、微信登录和三步投稿流程。

## 已保存到 Figma

- 9 个主页面：配方库、详情、我的配方、社区目标态、玩法、照片与机型、配方参数、预览发布、相机选槽。
- 20 个状态画板：社区未开放、空收藏、空草稿、搜索无结果、样片失败、登录、登录暂不可用、表单错误、草稿保存失败、上传中 / 失败 / 成功、相机未连接 / 读取中 / 断连、部分导入、核验失败、恢复中 / 完成、完整导入。
- 5 个补充画板：未选槽、写入并回读、全部参数、胶片模拟选择面板、非色温白平衡。
- 6 个适配画板：详情和参数深色；参数和导入 360×800；参数和导入 200% 字号 / 长中文。
- 共 40 个画板（包含底部选择面板的原型容器）。正文文字可编辑，照片是独立图片填充。
- 9 组组件变体：Button、Add、Input、ParamRow、SlotRow、Notice、StepHeader、Navigation、PhotoCard。另有 Surface、指南针图标、ActionFooter 组件。
- 4 个变量集合：基础色、Light、Dark、尺寸；合计 68 个颜色变量、16 个尺寸变量；7 个文字样式、5 个阴影样式。
- 原型已设置浏览到导入、创建到发布、异常后核验 / 恢复，以及微信暂不可用、上传重试等起点。自动延迟只用于原型演示，不代表真实设备或服务。

## 材质处理

根据“材质方面不是很好”的反馈，画布调整为 #F1F2EE，面板 #FDFEFC，输入区域 #ECEEE9；用边界、轻阴影和压入式输入框区分层级。照片保持独立中性表面，导航和操作栏不透明。炭黑按钮与深绿选中状态保持原有方向。
这些是项目设计取值，并非 Apple 官方要求。

## 结构与视觉检查

| 项目 | 状态 | 证据 / 限制 |
|---|---|---|
| 页面、组件和变量已创建 | 已检查结构结果 | figma-state.json 保存返回的真实节点 ID |
| 首批 9 主页面 | 已检查结构结果 | 203 个文字节点，83 个实例，均为创建时计数 |
| 配方库、参数页首屏 | 已目视检查 | Figma 截图，390×844 |
| 导入选槽页、核验失败页 | 已目视检查，之后仍有局部修正 | 已发现并调整槽位宽度；最新修正未再次截图 |
| 全部 20 状态 | 已检查创建结果 | 只对核验失败页进行了目视检查 |
| 深色、360、200% 版本 | 结构已创建；视觉待检查 | 6 个真实画板，未完成最终截图验收 |
| 原型连线 | 已设置；实际点击待检查 | 未在演示模式完整点击三条路径 |
| 表单真实输入、相机能力校验 | 待实现 / 待真机验证 | Figma 选择面板只演示开关与样式 |
| 微信、社区上传、USB 写入与恢复 | 本次未验证 | 设计成功状态不等于真实业务成功 |

## 尚未完成的收尾

1. 00 说明与规范页目前只有基础结构和上传素材节点，需排版封面、颜色 / 尺寸 / 材质说明与来源；素材节点尚未整理成正式资源展示区。
2. 最后一次补充组件调用被额度限制拒绝，以下内容没有保存：Button 的 Loading 变体、Input 的 Disabled 变体、SlotRow 的 Disabled 变体、PhotoCard 的 Saved 布尔属性及实心书签图标；现有页面已有相应文字或局部外观，但组件库未闭合。
3. 收藏卡片目前以“◆ 已收藏”文字提示状态，待替换为实心书签图标；槽位选中有实心圆与绿色背景，待补勾选标记。
4. ActionFooter 已有共用组件，但主页面已有操作栏尚未统一改成该组件实例。
5. 检查所有 40 个画板的长文、输入宽度、安全区、阴影、滚动末项及点击热区。尤其检查部分提示可能滚动到操作栏下方时是否仍可完整读到。
6. 单独检查深色对比度、360 窄屏、两页 200% 字号，修复后各取一次截图。
7. 试玩三条主原型；“模拟选择”面板目前点击选项只关闭，未实现选项值联动。补完真正需要演示的表单交互，不宣称真实输入逻辑已完成。
8. “社区目标态”和“已登录示例”是未来业务展示。给示例画板加画板外注释；保留当前“社区暂未开放”“登录暂不可用”入口。真实槽位数量与名称必须以设备读取为准。
9. 扩展参数页目前包含主要示例字段；每个机型的全部枚举和步进值仍需依据实际能力与业务规则逐项核对。

## 文件组织与环境限制

原提示要求五个页面；当前 Figma Starter 文件限制为三个页面，已经合并为：
- 00 说明与规范：基础规范与素材
- 01 Components：组件
- 02 页面与状态：主页面、状态和适配画板

Light 与 Dark 分开使用变量集合，适配当前套餐的模式限制。

阻塞返回原文：
> You've reached the Figma MCP tool call limit on the Starter plan.

服务没有提供本次额度恢复时间。继续编辑前需确认额度已恢复或套餐已调整。没有尝试其他入口绕过限制，也未购买 / 升级套餐。

## 接手方式

先读本记录，再读 figma-state.json。重新建立 Figma 会话并读取已知节点，基于现存画板做局部修改。不要整段重跑 figma-created-*.js，否则会重复创建页面。那些脚本是已执行操作的留档，不是幂等迁移脚本。

业务源码没有在此次 Figma 设计中修改。

## 节点索引

| 名称 | Node ID | 链接 |
|---|---|---|
| library | `9:4` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-4) |
| detail | `9:71` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-71) |
| mine | `9:112` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-112) |
| community | `9:181` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-181) |
| play | `9:228` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-228) |
| photos | `9:271` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-271) |
| params | `9:324` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-324) |
| preview | `9:405` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-405) |
| import | `9:457` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=9-457) |
| unavailable | `12:774` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-774) |
| emptySaved | `12:794` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-794) |
| emptyDraft | `12:814` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-814) |
| searchEmpty | `12:834` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-834) |
| imageError | `12:854` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-854) |
| login | `12:874` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-874) |
| loginUnavailable | `12:896` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-896) |
| formError | `12:918` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-918) |
| draftError | `12:942` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-942) |
| upload | `12:962` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-962) |
| uploadFail | `12:986` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-986) |
| publishSuccess | `12:1006` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1006) |
| cameraOff | `12:1026` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1026) |
| cameraRead | `12:1046` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1046) |
| disconnected | `12:1067` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1067) |
| partial | `12:1097` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1097) |
| verifyFail | `12:1133` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1133) |
| restore | `12:1165` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1165) |
| restored | `12:1196` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1196) |
| fullImport | `12:1226` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=12-1226) |
| unselected | `14:382` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=14-382) |
| writing | `14:443` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=14-443) |
| allParams | `14:476` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=14-476) |
| simulationPicker | `14:529` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=14-529) |
| wbInactive | `14:559` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=14-559) |
| detailDark | `15:465` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=15-465) |
| paramsDark | `15:506` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=15-506) |
| paramsCompact | `15:611` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=15-611) |
| importCompact | `15:716` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=15-716) |
| paramsLarge | `15:771` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=15-771) |
| importLarge | `15:811` | [打开](https://www.figma.com/design/lon5MdunslCWCH1tTpiwpS?node-id=15-811) |

