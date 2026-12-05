import 'package:material_ui/material_ui.dart';

import 'controller_app.dart';
import 'ctl_model.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final model = CtlModel();
  await model.init();
  runApp(ControllerShell(model: model));
}
