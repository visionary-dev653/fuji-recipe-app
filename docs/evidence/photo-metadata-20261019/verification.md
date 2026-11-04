# 照片真实 EXIF 水印验收（2026-10-19）

- APP 从本次所选原文件读取机型、镜头型号、焦距、光圈、快门、ISO、曝光补偿与 Artist。不能读取的字段不输出，不从文件名/演示数据/版权声明/当前时间补齐。
- 技术信息与署名输入框改为只读，照片与元数据一起提交；取消选择或拒绝重复加框保留原照片原信息，换入缺EXIF或读取失败的新照片清空所有旧信息。
- 默认reader使用可终止的后台Isolate，2秒截止；测试覆盖真实JPEG小端、大端、部分缺项、无EXIF、损坏偏移、非法数值、UTF8署名和IFD链环。不会因坏EXIF永久卡在导入中。
- 新页脚文字列宽、Logo路径/红色/缺口及整体布局保持上一轮结果。长拍摄信息保留完整原值，版面按列宽省略；设置可查看全部读取值。
- target-tests-final.log：25项通过；all-tests-final.log：716项通过；analyze-final.log：No issues found；iOS Info.plist lint通过，补照片读取用途说明，未做iOS实机验证。
- 默认真实reader的额外ImportPage端到端测试见default-reader-integration.log（该文件6项全部通过），不注入reader/imageDecoder，直接读取full-little.jpg后换同尺寸no-exif.jpg，核对实际Painter。
- build.log：arm64 debug APK已成功构建；ADB install-r返回Success。桌面APK位置与SHA256见apk-delivery.json，桌面与构建文件一致。
- 手机首次系统相册返回no_valid_image_uri，重选后照片成功导入；此时尚未完成成片/只读字段与换无EXIF的真机最终验证。
- 用户随后要求“先不操作手机”，已停止所有手机操作。手机中的两张临时测试源及相册导出测试均不继续操作；test-sources.txt记录仅本轮创建的两个源文件，供将来得到操作授权后精确清理。未操作富士相机。
