import 'package:flutter/material.dart';
import 'app_theme.dart';
import 'brand.dart';
import 'router.dart';

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: Brand.name,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      initialRoute: AppRouter.home,
      routes: AppRouter.routes,
    );
  }
}
