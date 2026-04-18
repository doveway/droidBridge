import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'screens/usb_transfer_screen.dart';
import 'screens/wifi_transfer_screen.dart';
import 'services/auto_launch_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Mac2AndroidApp());
}

class Mac2AndroidApp extends StatefulWidget {
  const Mac2AndroidApp({super.key});

  static _Mac2AndroidAppState? of(BuildContext context) =>
      context.findAncestorStateOfType<_Mac2AndroidAppState>();

  @override
  State<Mac2AndroidApp> createState() => _Mac2AndroidAppState();
}

class _Mac2AndroidAppState extends State<Mac2AndroidApp> {
  ThemeMode _themeMode = ThemeMode.dark;
  bool _autoLaunch = false;
  final _autoLaunchService = AutoLaunchService();

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = await _autoLaunchService.isEnabled();
    setState(() {
      _themeMode = (prefs.getBool('darkMode') ?? true)
          ? ThemeMode.dark
          : ThemeMode.light;
      _autoLaunch = enabled;
    });
  }

  void toggleTheme() async {
    final next = _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    setState(() => _themeMode = next);
    final prefs = await SharedPreferences.getInstance();
    prefs.setBool('darkMode', next == ThemeMode.dark);
  }

  bool get isDark => _themeMode == ThemeMode.dark;

  bool get autoLaunch => _autoLaunch;

  Future<void> toggleAutoLaunch(BuildContext context) async {
    try {
      if (_autoLaunch) {
        await _autoLaunchService.disable();
        setState(() => _autoLaunch = false);
      } else {
        await _autoLaunchService.enable();
        setState(() => _autoLaunch = true);
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Auto-launch error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'droidBridge',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: _buildTheme(Brightness.light),
      darkTheme: _buildTheme(Brightness.dark),
      home: const AppShell(),
    );
  }

  ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF6C63FF),
        brightness: brightness,
      ).copyWith(
        surface: isDark ? const Color(0xFF1A1B2E) : const Color(0xFFF8F9FF),
        surfaceContainerHighest:
            isDark ? const Color(0xFF252640) : const Color(0xFFEEEFF8),
        surfaceContainerLow:
            isDark ? const Color(0xFF1E1F35) : const Color(0xFFF2F3FC),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        color: isDark ? const Color(0xFF252640) : Colors.white,
      ),
      dividerTheme: DividerThemeData(
        color: isDark
            ? Colors.white.withAlpha(20)
            : Colors.black.withAlpha(12),
        thickness: 1,
        space: 1,
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final appState = Mac2AndroidApp.of(context);

    return Scaffold(
      backgroundColor: scheme.surface,
      body: Column(
        children: [
          // Top bar
          Container(
            height: 56,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              border: Border(
                bottom: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Image.asset(
                  'assets/app_icon.png',
                  width: 28,
                  height: 28,
                ),
                const SizedBox(width: 10),
                Text('droidBridge',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                      color: scheme.onSurface,
                      letterSpacing: -0.3,
                    )),
                const SizedBox(width: 32),
                _NavTab(
                  icon: Icons.usb_rounded,
                  label: 'USB Transfer',
                  selected: _tab == 0,
                  onTap: () => setState(() => _tab = 0),
                ),
                const SizedBox(width: 4),
                _NavTab(
                  icon: Icons.wifi_rounded,
                  label: 'WiFi Transfer',
                  selected: _tab == 1,
                  onTap: () => setState(() => _tab = 1),
                ),
                const Spacer(),
                Tooltip(
                  message: appState?.autoLaunch == true
                      ? 'Auto-open on device connect: ON — click to disable'
                      : 'Auto-open on device connect: OFF — click to enable',
                  child: IconButton(
                    icon: Icon(
                      Icons.phonelink_rounded,
                      size: 20,
                      color: appState?.autoLaunch == true
                          ? scheme.primary
                          : scheme.onSurface.withAlpha(100),
                    ),
                    onPressed: () =>
                        appState?.toggleAutoLaunch(context),
                    style: IconButton.styleFrom(
                      backgroundColor: appState?.autoLaunch == true
                          ? scheme.primary.withAlpha(25)
                          : Colors.transparent,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: Icon(
                    appState?.isDark == true
                        ? Icons.light_mode_rounded
                        : Icons.dark_mode_rounded,
                    size: 20,
                  ),
                  onPressed: appState?.toggleTheme,
                  tooltip: 'Toggle theme',
                  style: IconButton.styleFrom(
                    foregroundColor: scheme.onSurface.withAlpha(160),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: const [
                UsbTransferScreen(),
                WifiTransferScreen(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NavTab extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _NavTab({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withAlpha(20)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon,
                size: 16,
                color: selected
                    ? scheme.primary
                    : scheme.onSurface.withAlpha(140)),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight:
                    selected ? FontWeight.w600 : FontWeight.normal,
                color: selected
                    ? scheme.primary
                    : scheme.onSurface.withAlpha(140),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
