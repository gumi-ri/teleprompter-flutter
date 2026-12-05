import 'package:material_ui/material_ui.dart';

import 'pc_app.dart';
import 'pc_server.dart';
import 'win32.dart';
import '../shared/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final server = PcServer();
  await server.boot();

  runApp(PcShell(server: server));

  // 窗口就绪后再套几何：右半屏、贴顶、置顶（user32 直调，不依赖插件）
  WidgetsBinding.instance.addPostFrameCallback((_) {
    Win.setTitle('提词器 · ${server.port}');
    Win.halfRightTop();
  });
}

class PcShell extends StatelessWidget {
  const PcShell({super.key, required this.server});

  final PcServer server;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: server,
        builder: (context, _) => MaterialApp(
          title: '提词器',
          debugShowCheckedModeBanner: false,
          theme: tpTheme(light: true),
          darkTheme: tpTheme(),
          themeMode: tpThemeMode(server.st.themeMode),
          builder: (context, child) => TpBrightness(child: child),
          home: PcHome(server: server),
        ),
      );
}
