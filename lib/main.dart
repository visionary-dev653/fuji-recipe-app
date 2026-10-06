/// 胶片配方顾问 · APP 入口。
///
/// 迁移自微信小程序「胶片配方顾问」。当前为**工程骨架 + 配方库列表页原型**，
/// 尚未实现：配方详情、取景分析、导入照片、收藏、水印边框（见迁移文档 §8 时间表）。
library;

import 'package:flutter/material.dart';

import 'core/recipe_repository.dart';
import 'ui/library/library_page.dart';

void main() {
  runApp(const FilmRecipeAdvisorApp());
}

class FilmRecipeAdvisorApp extends StatelessWidget {
  const FilmRecipeAdvisorApp({super.key, this.repository});

  /// 已加载的数据仓库。生产环境为 null，由 [BootstrapScreen] 自行加载；
  /// 测试可注入，以避开 `testWidgets` 的 fake-async 时区（真实 assets I/O
  /// 在该时区下不会完成，会让 FutureBuilder 永远停留在加载态）。
  final RecipeRepository? repository;

  /// 主色取自胶片暖棕调。
  static const Color seedColor = Color(0xFF6D4C41);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '胶片配方顾问',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seedColor),
        useMaterial3: true,
      ),
      home: BootstrapScreen(repository: repository),
    );
  }
}

/// 启动屏：加载 664KB 内置资产后再进入主界面。
///
/// 资产在本地，正常情况下几十毫秒完成；但仍显式处理失败分支 ——
/// 资产缺失属于构建配置错误，必须报错而不是静默空白页。
class BootstrapScreen extends StatefulWidget {
  const BootstrapScreen({super.key, this.repository});

  final RecipeRepository? repository;

  @override
  State<BootstrapScreen> createState() => _BootstrapScreenState();
}

class _BootstrapScreenState extends State<BootstrapScreen> {
  late Future<RecipeRepository> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.repository != null
        ? Future<RecipeRepository>.value(widget.repository)
        : RecipeRepository.load();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<RecipeRepository>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: Colors.red),
                    const SizedBox(height: 12),
                    const Text('配方数据加载失败'),
                    const SizedBox(height: 8),
                    Text(
                      '${snapshot.error}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return LibraryPage(repository: snapshot.data!);
      },
    );
  }
}
