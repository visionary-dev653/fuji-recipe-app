# EXIF 回归素材

运行项目根目录的 `python3 test/fixtures/photo_metadata/generate.py` 可重建全部素材。
像素来自项目自己的 `assets/images/library-hero.jpg`，缩至 96 × 64；没有私人照片。
标准 EXIF 字段由 Python `struct` 明确写入 JPEG APP1，大小端、部分字段、非法数值、
无元数据、UTF-8 Artist、损坏偏移分别覆盖，所有 JPEG 像素都经 PIL 独立解码。

`cyclic-ifd.jpg` 的 TIFF 目录指针是 `8 → 14 → 8`，两目录均有零个字段。
review 对照 exif 3.3.0 的 `lib/src/reader.dart`：`_nextIfd()` 仅拒绝自身指针，
`listIfd()` 没有已访问目录集合，因此这个合法范围内的两节点环会永久同步循环。
不要在主 isolate 直接用上游 reader 读取此文件。产品 API 由独立 worker 读取，
主 isolate 的 2 秒截止会显式 kill worker、关闭端口并返回空元数据；测试只调用此 API。

`full-big.jpg` 的 Copyright 故意存在而 Artist 缺失，断言署名仍为空，避免把版权字段
误当成摄影师名字。`full-little.jpg` 同时有 Artist 与 Copyright，只显示实际 Artist。
