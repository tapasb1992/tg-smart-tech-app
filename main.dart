import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TgSmartTechApp());
}

// ======================= IEEE 802.3 CRC32 =======================
int computeCrc32(List<int> bytes) {
  int crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc ^= (b & 0xFF);
    for (int i = 0; i < 8; i++) {
      if ((crc & 1) != 0) {
        crc = (crc >> 1) ^ 0xEDB88320;
      } else {
        crc >>= 1;
      }
    }
  }
  return (~crc) & 0xFFFFFFFF;
}

String formatHexCrc(int crc) =>
    '0x${crc.toRadixString(16).toUpperCase().padLeft(8, '0')}';

// ======================= APP THEME =======================
class TgSmartTechApp extends StatelessWidget {
  const TgSmartTechApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TG SMART TECHNOLOGY',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true).copyWith(
        scaffoldBackgroundColor: const Color(0xFF0A0F1A),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00D4FF),
          secondary: Color(0xFF00E676),
          surface: Color(0xFF111927),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0D1522),
          elevation: 0,
        ),
        cardTheme: CardTheme(
          color: const Color(0xFF111927),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: const Color(0xFF00D4FF).withOpacity(0.18)),
          ),
        ),
      ),
      home: const SplashScreen(),
    );
  }
}

// ======================= VECTOR TG LOGO =======================
class TgLogoMark extends StatelessWidget {
  final double size;
  const TgLogoMark({super.key, this.size = 44});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _TgLogoPainter()),
    );
  }
}

class _TgLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.min(size.width, size.height) * 0.44;

    final hex = Path();
    for (int i = 0; i < 6; i++) {
      final a = (math.pi / 3) * i - math.pi / 2;
      final px = cx + r * math.cos(a);
      final py = cy + r * math.sin(a);
      if (i == 0) {
        hex.moveTo(px, py);
      } else {
        hex.lineTo(px, py);
      }
    }
    hex.close();

    canvas.drawPath(hex, Paint()..color = const Color(0xFF0E1B2E));
    canvas.drawPath(
      hex,
      Paint()
        ..color = const Color(0xFF00D4FF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.8, size.width * 0.045),
    );

    final pinPaint = Paint()..color = const Color(0xFF00E676);
    for (int i = 0; i < 6; i++) {
      final a = (math.pi / 3) * i - math.pi / 2;
      canvas.drawCircle(
        Offset(cx + (r * 0.80) * math.cos(a), cy + (r * 0.80) * math.sin(a)),
        math.max(1.2, size.width * 0.03),
        pinPaint,
      );
    }

    final tp = TextPainter(
      text: TextSpan(
        text: 'TG',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
          fontSize: size.width * 0.34,
          letterSpacing: 0.5,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, cy - tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ======================= BLUETOOTH SERVICE =======================
class BtService extends ChangeNotifier {
  static final BtService instance = BtService._();
  BtService._();

  BluetoothConnection? _connection;
  bool get isConnected => _connection != null && _connection!.isConnected;
  String connectedDeviceName = 'Offline';
  String _rxBuffer = '';

  final StreamController<String> lineStream =
      StreamController<String>.broadcast();

  Future<void> connectDialog(BuildContext context) async {
    if (isConnected) {
      await disconnect();
      return;
    }
    try {
      final bonded = await FlutterBluetoothSerial.instance.getBondedDevices();
      if (!context.mounted) return;
      final selected = await showDialog<BluetoothDevice>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF111927),
          title: const Text('Select Hardware Device'),
          content: SizedBox(
            width: double.maxFinite,
            child: bonded.isEmpty
                ? const Text(
                    'No paired Bluetooth devices found.\nPair TG_SMART_TECH_ESP32 in Android Settings first.',
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: bonded.length,
                    itemBuilder: (_, i) {
                      final d = bonded[i];
                      return ListTile(
                        leading: const Icon(Icons.bluetooth,
                            color: Color(0xFF00D4FF)),
                        title: Text(d.name ?? 'ESP32 Device'),
                        subtitle: Text(d.address),
                        onTap: () => Navigator.pop(ctx, d),
                      );
                    },
                  ),
          ),
        ),
      );
      if (selected == null) return;
      _connection = await BluetoothConnection.toAddress(selected.address);
      connectedDeviceName = selected.name ?? selected.address;
      notifyListeners();

      _connection!.input!.listen(
        (Uint8List data) {
          _rxBuffer += utf8.decode(data, allowMalformed: true);
          while (_rxBuffer.contains('\n')) {
            final idx = _rxBuffer.indexOf('\n');
            final line = _rxBuffer.substring(0, idx).trim();
            _rxBuffer = _rxBuffer.substring(idx + 1);
            if (line.isNotEmpty) lineStream.add(line);
          }
        },
        onDone: () {
          _connection = null;
          connectedDeviceName = 'Offline';
          notifyListeners();
        },
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Bluetooth Error: $e')),
        );
      }
    }
  }

  Future<void> disconnect() async {
    await _connection?.close();
    _connection = null;
    connectedDeviceName = 'Offline';
    notifyListeners();
  }

  void send(String cmd) {
    if (isConnected) {
      _connection!.output.add(Uint8List.fromList(utf8.encode('$cmd\n')));
    }
  }
}

// ======================= 1. SPLASH SCREEN (5 SECONDS) =======================
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 5000),
    )..forward();

    Timer(const Duration(milliseconds: 5150), () {
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const HomeShell()),
      );
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF060B14), Color(0xFF0E1D33), Color(0xFF060B14)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const TgLogoMark(size: 108),
            const SizedBox(height: 22),
            const Text(
              'TG SMART TECHNOLOGY',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.8,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'AC PCB DIAGNOSTIC & EEPROM SUITE',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.4,
                color: const Color(0xFF00D4FF).withOpacity(0.9),
              ),
            ),
            const SizedBox(height: 40),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 54),
              child: AnimatedBuilder(
                animation: _ctrl,
                builder: (_, __) => Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: _ctrl.value,
                        minHeight: 6,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF00D4FF),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Initializing Hardware Modules  ${(_ctrl.value * 100).toInt()}%',
                      style:
                          const TextStyle(color: Colors.white60, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ======================= HOME SHELL =======================
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  final List<Widget> _pages = const [
    UvwScreen(),
    CommGenScreen(),
    CommRecordScreen(),
    EepromScreen(),
    ResistorScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: BtService.instance,
      builder: (_, __) {
        final connected = BtService.instance.isConnected;
        return Scaffold(
          appBar: AppBar(
            titleSpacing: 12,
            title: const Row(
              children: [
                TgLogoMark(size: 32),
                SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'TG SMART TECH',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        letterSpacing: 0.8,
                      ),
                    ),
                    Text(
                      'Professional Service Tool',
                      style: TextStyle(fontSize: 10, color: Colors.white54),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: connected
                        ? const Color(0xFF00E676)
                        : const Color(0xFFFFCA28),
                    side: BorderSide(
                      color: connected
                          ? const Color(0xFF00E676).withOpacity(0.5)
                          : const Color(0xFFFFCA28).withOpacity(0.5),
                    ),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    minimumSize: Size.zero,
                  ),
                  onPressed: () => BtService.instance.connectDialog(context),
                  icon: Icon(
                    connected
                        ? Icons.bluetooth_connected
                        : Icons.bluetooth_disabled,
                    size: 15,
                  ),
                  label: Text(
                    connected ? 'ESP32 ON' : 'Connect BT',
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
          body: IndexedStack(index: _index, children: _pages),
          bottomNavigationBar: NavigationBar(
            backgroundColor: const Color(0xFF0D1522),
            height: 64,
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.rotate_right), label: 'UVW'),
              NavigationDestination(
                  icon: Icon(Icons.waves), label: 'Comm Gen'),
              NavigationDestination(
                  icon: Icon(Icons.analytics_outlined), label: 'DSO Rec'),
              NavigationDestination(icon: Icon(Icons.memory), label: 'EEPROM'),
              NavigationDestination(icon: Icon(Icons.tune), label: 'Resistor'),
            ],
          ),
        );
      },
    );
  }
}

// ======================= 2. UVW TESTER (AUTO, NO START/STOP) =======================
class UvwScreen extends StatefulWidget {
  const UvwScreen({super.key});

  @override
  State<UvwScreen> createState() => _UvwScreenState();
}

class _UvwScreenState extends State<UvwScreen>
    with SingleTickerProviderStateMixin {
  double _freqU = 0, _freqV = 0, _freqW = 0, _maxFreq = 0;
  String _direction = 'STOP';
  List<String> _history = [];

  StreamSubscription<String>? _sub;
  Timer? _watchdog;
  late final AnimationController _rotCtrl;

  @override
  void initState() {
    super.initState();
    _rotCtrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 3));
    _loadHistory();

    _sub = BtService.instance.lineStream.stream.listen((line) {
      if (!line.startsWith('UVW:')) return;
      final parts = line.substring(4).split(',');
      if (parts.length < 3) return;
      final u = double.tryParse(parts[0]) ?? 0;
      final v = double.tryParse(parts[1]) ?? 0;
      final w = double.tryParse(parts[2]) ?? 0;
      final dir = parts.length >= 4 ? parts[3].toUpperCase() : 'STOP';

      _watchdog?.cancel();
      _watchdog = Timer(const Duration(milliseconds: 1200), () {
        if (!mounted) return;
        setState(() {
          _freqU = 0;
          _freqV = 0;
          _freqW = 0;
          _direction = 'STOP';
          _rotCtrl.stop();
        });
      });

      final peak = math.max(u, math.max(v, w));
      bool newMax = false;
      if (peak > _maxFreq && peak > 0) {
        _maxFreq = peak;
        newMax = true;
      }

      if (!mounted) return;
      setState(() {
        _freqU = u;
        _freqV = v;
        _freqW = w;
        _direction = peak > 0 ? dir : 'STOP';
      });

      if (_direction == 'CW' || _direction == 'CCW') {
        if (!_rotCtrl.isAnimating) _rotCtrl.repeat();
      } else {
        _rotCtrl.stop();
      }

      if (newMax) {
        final now = DateTime.now();
        final stamp =
            '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
        _history.insert(
            0, '${_maxFreq.toStringAsFixed(1)} Hz  ($_direction)  [$stamp]');
        if (_history.length > 15) _history = _history.sublist(0, 15);
        _saveHistory();
      }
    });
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _maxFreq = prefs.getDouble('uvw_max_freq') ?? 0;
      _history = prefs.getStringList('uvw_max_history') ?? [];
    });
  }

  Future<void> _saveHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('uvw_max_freq', _maxFreq);
    await prefs.setStringList('uvw_max_history', _history);
  }

  Future<void> _clearHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('uvw_max_freq');
    await prefs.remove('uvw_max_history');
    setState(() {
      _maxFreq = 0;
      _history.clear();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _watchdog?.cancel();
    _rotCtrl.dispose();
    super.dispose();
  }

  Widget _phaseCard(String label, double hz, Color color) {
    final active = hz > 0.1;
    return Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(
            children: [
              Text(label,
                  style: TextStyle(
                      color: color, fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 6),
              Text(
                active ? '${hz.toStringAsFixed(1)} Hz' : '---',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: active ? Colors.white : Colors.white38,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                active ? 'ACTIVE' : 'NO SIGNAL',
                style: TextStyle(
                  fontSize: 9.5,
                  letterSpacing: 0.6,
                  color: active ? const Color(0xFF00E676) : Colors.white38,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        const Text('UVW Phase Frequency Monitor',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        const Text(
          'Auto-detect enabled: displays live Hz on signal and clears when stopped.',
          style: TextStyle(fontSize: 11.5, color: Colors.white54),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            _phaseCard('U', _freqU, Colors.redAccent),
            _phaseCard('V', _freqV, Colors.amberAccent),
            _phaseCard('W', _freqW, const Color(0xFF00D4FF)),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const Text('MOTOR ROTATION VECTOR',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.0,
                        color: Colors.white70)),
                const SizedBox(height: 12),
                SizedBox(
                  width: 140,
                  height: 140,
                  child: AnimatedBuilder(
                    animation: _rotCtrl,
                    builder: (_, __) {
                      final angle = _direction == 'CW'
                          ? _rotCtrl.value * 2 * math.pi
                          : _direction == 'CCW'
                              ? -_rotCtrl.value * 2 * math.pi
                              : 0.0;
                      return Transform.rotate(
                        angle: angle,
                        child: CustomPaint(
                          painter: _RotationArrowPainter(
                            direction: _direction,
                            color: _direction == 'CW'
                                ? const Color(0xFF00E676)
                                : _direction == 'CCW'
                                    ? const Color(0xFFFFCA28)
                                    : Colors.white24,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _direction == 'CW'
                      ? 'CLOCKWISE (CW)'
                      : _direction == 'CCW'
                          ? 'COUNTER-CLOCKWISE (CCW)'
                          : 'STANDBY — NO PHASE SIGNAL',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: _direction == 'STOP'
                        ? Colors.white54
                        : const Color(0xFF00D4FF),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'MAX PEAK: ${_maxFreq.toStringAsFixed(1)} Hz',
                      style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF00E676)),
                    ),
                    TextButton.icon(
                      onPressed: _clearHistory,
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Reset'),
                    ),
                  ],
                ),
                const Divider(height: 10),
                if (_history.isEmpty)
                  const Text('No peak records stored yet.',
                      style: TextStyle(color: Colors.white54, fontSize: 12))
                else
                  ..._history.map(
                    (e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(e,
                          style: const TextStyle(
                              fontSize: 12, fontFamily: 'monospace')),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RotationArrowPainter extends CustomPainter {
  final String direction;
  final Color color;
  _RotationArrowPainter({required this.direction, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2 - 14;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r),
      -math.pi / 2,
      math.pi * 1.55,
      false,
      p,
    );

    final ccw = direction == 'CCW';
    final ang = ccw ? -math.pi / 2 : -math.pi / 2 + math.pi * 1.55;
    final tip = Offset(c.dx + r * math.cos(ang), c.dy + r * math.sin(ang));
    final tan = ccw ? ang - math.pi / 2 : ang + math.pi / 2;
    final p1 = Offset(tip.dx + 15 * math.cos(tan + 2.5),
        tip.dy + 15 * math.sin(tan + 2.5));
    final p2 = Offset(tip.dx + 15 * math.cos(tan - 2.5),
        tip.dy + 15 * math.sin(tan - 2.5));
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..close(),
      Paint()..color = color,
    );
    canvas.drawCircle(c, 9, Paint()..color = color.withOpacity(0.45));
  }

  @override
  bool shouldRepaint(covariant _RotationArrowPainter oldDelegate) =>
      oldDelegate.direction != direction || oldDelegate.color != color;
}

// ======================= 3. COMM GENERATOR (TABS, NO SEARCH) =======================
class CommGenScreen extends StatefulWidget {
  const CommGenScreen({super.key});

  @override
  State<CommGenScreen> createState() => _CommGenScreenState();
}

class _CommGenScreenState extends State<CommGenScreen> {
  List> _companies = [];
  int _selectedIdx = 0;
  bool _generating = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('comm_companies_v3');
    if (raw != null) {
      final list = jsonDecode(raw) as List<dynamic>;
      setState(() {
        _companies =
            list.map((e) => Map<String, String>.from(e as Map)).toList();
      });
    } else {
      setState(() {
        _companies = [
          {'name': 'LG Dual', 'pattern': '1,0,1,0,1,1,0,0,1,0'},
          {'name': 'Voltas', 'pattern': '1,1,0,0,1,0,1,0,1,1'},
          {'name': 'Daikin', 'pattern': '1,0,1,1,0,0,1,0,0,1'},
        ];
      });
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('comm_companies_v3', jsonEncode(_companies));
  }

  Future<void> _importSignalFile() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any);
    if (res == null || res.files.single.path == null) return;
    final file = File(res.files.single.path!);
    final data = await file.readAsString();
    final name = res.files.single.name.replaceAll(RegExp(r'\.[^.]+$'), '');
    setState(() {
      _companies.add({'name': name, 'pattern': data.trim()});
      _selectedIdx = _companies.length - 1;
    });
    await _save();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Loaded tab: $name')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _companies.isNotEmpty ? _companies[_selectedIdx] : null;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Saved Company Tabs',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              OutlinedButton.icon(
                onPressed: _importSignalFile,
                icon: const Icon(Icons.folder_open, size: 16),
                label: const Text('Load File'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: List.generate(_companies.length, (i) {
              final active = i == _selectedIdx;
              return ChoiceChip(
                label: Text(_companies[i]['name'] ?? ''),
                selected: active,
                selectedColor: const Color(0xFF00D4FF),
                labelStyle: TextStyle(
                  color: active ? Colors.black : Colors.white,
                  fontWeight: FontWeight.bold,
                ),
                onSelected: (_) {
                  setState(() {
                    _selectedIdx = i;
                    _generating = false;
                  });
                  BtService.instance.send('CMD:COMM_STOP');
                },
              );
            }),
          ),
          const SizedBox(height: 16),
          if (selected != null)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      selected['name'] ?? '',
                      style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF00D4FF)),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Frames: ${(selected['pattern'] ?? '').split(',').length} bits  |  Output: GPIO 27',
                      style:
                          const TextStyle(fontSize: 12, color: Colors.white60),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _generating
                            ? Colors.redAccent
                            : const Color(0xFF00E676),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed: () {
                        setState(() => _generating = !_generating);
                        if (_generating) {
                          BtService.instance
                              .send('CMD:COMM_PLAY:${selected['pattern']}');
                        } else {
                          BtService.instance.send('CMD:COMM_STOP');
                        }
                      },
                      icon: Icon(_generating ? Icons.stop : Icons.play_arrow),
                      label: Text(
                        _generating
                            ? 'STOP OUTPUT'
                            : 'GENERATE ${selected['name']}',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ======================= 4. COMM RECORD (DSO SQUARE WAVE) =======================
class CommRecordScreen extends StatefulWidget {
  const CommRecordScreen({super.key});

  @override
  State<CommRecordScreen> createState() => _CommRecordScreenState();
}

class _CommRecordScreenState extends State<CommRecordScreen> {
  final List<int> _samples = List<int>.filled(80, 0, growable: true);
  final List<int> _recorded = [];
  bool _recording = false;
  StreamSubscription<String>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = BtService.instance.lineStream.stream.listen((line) {
      if (!line.startsWith('DSO:')) return;
      final bits = line
          .substring(4)
          .split(',')
          .map((e) => int.tryParse(e.trim()) == 1 ? 1 : 0)
          .toList();
      if (!mounted) return;
      setState(() {
        for (final b in bits) {
          _samples.add(b);
          if (_samples.length > 80) _samples.removeAt(0);
          if (_recording) _recorded.add(b);
        }
      });
    });
  }

  Future<void> _saveSignalFile() async {
    if (_recorded.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No DSO waveform recorded yet.')),
      );
      return;
    }
    final dir = await FilePicker.platform
        .getDirectoryPath(dialogTitle: 'Select Folder to Save DSO File');
    if (dir == null || !mounted) return;

    final nameCtrl = TextEditingController(
      text: 'comm_${DateTime.now().millisecondsSinceEpoch}.txt',
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF111927),
        title: const Text('Save Communication Signal'),
        content: TextField(
          controller: nameCtrl,
          decoration: const InputDecoration(labelText: 'File Name'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save')),
        ],
      ),
    );

    if (ok == true && nameCtrl.text.trim().isNotEmpty) {
      final fullPath = '$dir/${nameCtrl.text.trim()}';
      final dataStr = _recorded.join(',');
      await File(fullPath).writeAsString(dataStr);

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('comm_companies_v3');
      final list = raw != null ? (jsonDecode(raw) as List<dynamic>) : [];
      list.add({
        'name': nameCtrl.text.trim().replaceAll(RegExp(r'\.[^.]+$'), ''),
        'pattern': dataStr,
      });
      await prefs.setString('comm_companies_v3', jsonEncode(list));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved: $fullPath')),
      );
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('DSO Digital Square Wave Monitor',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Container(
            height: 220,
            decoration: BoxDecoration(
              color: const Color(0xFF040912),
              borderRadius: BorderRadius.circular(10),
              border:
                  Border.all(color: const Color(0xFF00E676).withOpacity(0.5)),
            ),
            child: CustomPaint(
                painter: _DsoPainter(samples: List<int>.from(_samples))),
          ),
          const SizedBox(height: 10),
          Text(
            'Captured Bits: ${_recorded.length}  |  State: ${_recording ? "RECORDING" : "IDLE"}',
            style: const TextStyle(fontSize: 12, color: Colors.white70),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _recording
                        ? Colors.redAccent
                        : const Color(0xFF00D4FF),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: () {
                    setState(() {
                      _recording = !_recording;
                      if (_recording) {
                        _recorded.clear();
                        BtService.instance.send('CMD:COMM_DSO_START');
                      } else {
                        BtService.instance.send('CMD:COMM_DSO_STOP');
                      }
                    });
                  },
                  icon:
                      Icon(_recording ? Icons.stop : Icons.fiber_manual_record),
                  label: Text(_recording ? 'STOP DSO' : 'START DSO'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E676),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: _saveSignalFile,
                  icon: const Icon(Icons.save),
                  label: const Text('SAVE FILE'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DsoPainter extends CustomPainter {
  final List<int> samples;
  _DsoPainter({required this.samples});

  @override
  void paint(Canvas canvas, Size size) {
    final g = Paint()
      ..color = Colors.white10
      ..strokeWidth = 1;
    for (int i = 1; i < 8; i++) {
      canvas.drawLine(Offset(size.width * i / 8, 0),
          Offset(size.width * i / 8, size.height), g);
    }
    for (int i = 1; i < 4; i++) {
      canvas.drawLine(Offset(0, size.height * i / 4),
          Offset(size.width, size.height * i / 4), g);
    }
    if (samples.length < 2) return;

    final w = Paint()
      ..color = const Color(0xFF00E676)
      ..strokeWidth = 2.4
      ..style = PaintingStyle.stroke;

    final step = size.width / (samples.length - 1);
    final hi = size.height * 0.22;
    final lo = size.height * 0.78;
    final path = Path();
    for (int i = 0; i < samples.length; i++) {
      final x = i * step;
      final y = samples[i] == 1 ? hi : lo;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        final py = samples[i - 1] == 1 ? hi : lo;
        if (py != y) path.lineTo(x, py);
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, w);
  }

  @override
  bool shouldRepaint(covariant _DsoPainter oldDelegate) => true;
}

// ======================= 5. EEPROM PROGRAMMER + IN-APP VAULT + UNIFIED HEX MONITOR =======================
class EepromScreen extends StatefulWidget {
  const EepromScreen({super.key});

  @override
  State<EepromScreen> createState() => _EepromScreenState();
}

class _EepromScreenState extends State<EepromScreen> {
  String _mode = 'ISP';
  String _exportFolder = '';
  String _activeFileLabel = 'No file selected';
  String _detectedChip = 'Waiting for hardware/file...';
  String _detectedSize = '---';
  String _statusText = 'READY';
  String _verifyBadge = 'IDLE';

  final TextEditingController _readSearchCtrl = TextEditingController();
  final TextEditingController _writeSearchCtrl = TextEditingController();

  List<File> _vaultFiles = [];
  List<File> _readMatches = [];
  List<File> _writeMatches = [];

  final List<int> _bufferBytes = [];
  int _bufPct = 0, _copyPct = 0, _writePct = 0, _erasePct = 0;
  int _ffCount = 0;
  int _crc32 = 0;
  StreamSubscription<String>? _sub;

  @override
  void initState() {
    super.initState();
    _initStorage();

    _sub = BtService.instance.lineStream.stream.listen((line) {
      if (!mounted) return;
      if (line.startsWith('EEP_CHIP:')) {
        final p = line.substring(9).split(',');
        setState(() {
          _detectedChip = p[0].trim();
          _detectedSize = p.length > 1 ? '${p[1].trim()} B' : '---';
        });
      } else if (line.startsWith('EEP_BUF:')) {
        setState(() => _bufPct = int.tryParse(line.substring(8)) ?? _bufPct);
      } else if (line.startsWith('EEP_COPY:')) {
        setState(() => _copyPct = int.tryParse(line.substring(9)) ?? _copyPct);
      } else if (line.startsWith('EEP_WRITE:')) {
        setState(
            () => _writePct = int.tryParse(line.substring(10)) ?? _writePct);
      } else if (line.startsWith('EEP_ERASE:')) {
        setState(
            () => _erasePct = int.tryParse(line.substring(10)) ?? _erasePct);
      } else if (line.startsWith('EEP_HEX:')) {
        final vals = line.substring(8).split(',');
        for (final v in vals) {
          final parsed = int.tryParse(v.trim(), radix: 16);
          if (parsed != null) _bufferBytes.add(parsed & 0xFF);
        }
        _recomputeHexStats();
      } else if (line.startsWith('EEP_DONE:')) {
        _onHardwareReadDone();
      }
    });
  }

  Future<Directory> _getVaultDir() async {
    final docDir = await getApplicationDocumentsDirectory();
    final vault = Directory('${docDir.path}/eeprom_vault');
    if (!vault.existsSync()) {
      vault.createSync(recursive: true);
    }
    return vault;
  }

  Future<void> _initStorage() async {
    final prefs = await SharedPreferences.getInstance();
    _exportFolder = prefs.getString('eeprom_export_folder') ?? '';
    await _refreshVault();
  }

  Future<void> _refreshVault() async {
    final vault = await _getVaultDir();
    final files = vault
        .listSync()
        .whereType<File>()
        .where((f) {
          final n = f.path.toLowerCase();
          return n.endsWith('.bin') || n.endsWith('.hex') || n.endsWith('.eep');
        })
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (mounted) {
      setState(() => _vaultFiles = files);
    }
  }

  String _fileBaseName(File f) => f.path.split(Platform.pathSeparator).last;

  void _updateSearch(String query, bool isRead) {
    final q = query.trim().toLowerCase();
    if (q.length < 4) {
      setState(() {
        if (isRead) {
          _readMatches = [];
        } else {
          _writeMatches = [];
        }
      });
      return;
    }
    final prefix = q.substring(0, 4);
    final matches = _vaultFiles
        .where((f) => _fileBaseName(f).toLowerCase().startsWith(prefix))
        .toList();
    setState(() {
      if (isRead) {
        _readMatches = matches;
      } else {
        _writeMatches = matches;
      }
    });
  }

  void _recomputeHexStats() {
    int ff = 0;
    for (final b in _bufferBytes) {
      if (b == 0xFF) ff++;
    }
    final crc = _bufferBytes.isEmpty ? 0 : computeCrc32(_bufferBytes);
    setState(() {
      _ffCount = ff;
      _crc32 = crc;
      _detectedSize = '${_bufferBytes.length} B';
      if (_bufferBytes.isEmpty) {
        _verifyBadge = 'EMPTY';
      } else if (ff == _bufferBytes.length) {
        _verifyBadge = 'BLANK (FF)';
      } else if (ff > _bufferBytes.length * 0.4) {
        _verifyBadge = 'CHECK MISSING FF';
      } else {
        _verifyBadge = 'CRC OK';
      }
    });
  }

  Future<void> _saveBufferToVault(String nameInput) async {
    final vault = await _getVaultDir();
    final safe = nameInput.trim().isNotEmpty
        ? nameInput.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_')
        : 'eeprom_${DateTime.now().millisecondsSinceEpoch}';
    final finalName = safe.toLowerCase().endsWith('.bin') ||
            safe.toLowerCase().endsWith('.hex')
        ? safe
        : '$safe.bin';
    final file = File('${vault.path}/$finalName');
    await file.writeAsBytes(_bufferBytes, flush: true);

    // Optional backup copy in user-chosen phone folder
    if (_exportFolder.isNotEmpty) {
      try {
        await File('$_exportFolder${Platform.pathSeparator}$finalName')
            .writeAsBytes(_bufferBytes, flush: true);
      } catch (_) {}
    }

    await _refreshVault();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved inside App Vault: $finalName')),
      );
    }
  }

  Future<void> _onHardwareReadDone() async {
    if (_bufferBytes.isNotEmpty) {
      await _saveBufferToVault(_readSearchCtrl.text);
    }
    setState(() => _statusText = 'READ COMPLETE');
  }

  Future<void> _browseExportFolder() async {
    final dir = await FilePicker.platform
        .getDirectoryPath(dialogTitle: 'Select Backup Folder');
    if (dir == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('eeprom_export_folder', dir);
    setState(() => _exportFolder = dir);
  }

  Future<void> _importToVaultAndLoad() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.any);
    if (res == null || res.files.single.path == null) return;
    final src = File(res.files.single.path!);
    final bytes = await src.readAsBytes();
    final name = res.files.single.name;

    // Store copy permanently inside App Vault
    final vault = await _getVaultDir();
    await File('${vault.path}/$name').writeAsBytes(bytes, flush: true);
    await _refreshVault();

    setState(() {
      _activeFileLabel = '$name (In-App Vault)';
      _detectedChip = name;
      _bufferBytes
        ..clear()
        ..addAll(bytes);
      _statusText = 'IMPORTED TO VAULT';
    });
    _recomputeHexStats();
  }

  Future<void> _loadVaultFile(File f) async {
    final bytes = await f.readAsBytes();
    final name = _fileBaseName(f);
    setState(() {
      _writeSearchCtrl.text = name;
      _writeMatches = [];
      _activeFileLabel = '$name (In-App Vault)';
      _detectedChip = name;
      _bufferBytes
        ..clear()
        ..addAll(bytes);
      _statusText = 'LOADED FROM VAULT';
    });
    _recomputeHexStats();
  }

  Future<void> _deleteVaultFile(File f) async {
    final name = _fileBaseName(f);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF111927),
        title: const Text('Delete Vault File'),
        content: Text('Remove "$name" from In-App Vault?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await f.delete();
      await _refreshVault();
    }
  }

  void _startRead() {
    setState(() {
      _bufferBytes.clear();
      _bufPct = 0;
      _copyPct = 0;
      _ffCount = 0;
      _crc32 = 0;
      _statusText = 'READING ($_mode)...';
      _verifyBadge = 'READING';
    });
    BtService.instance.send('CMD:EEP_READ:$_mode');
  }

  void _startWrite() {
    if (_bufferBytes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Load a .bin/.hex file from Vault or Browse first.')),
      );
      return;
    }
    setState(() {
      _bufPct = 0;
      _writePct = 0;
      _statusText = 'WRITING ($_mode)...';
      _verifyBadge = 'WRITING';
    });
    final hexPayload = _bufferBytes
        .take(512)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(',');
    BtService.instance.send('CMD:EEP_WRITE:$_mode:$hexPayload');
  }

  Future<void> _startErase() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF111927),
        title: const Text('Confirm Chip Erase'),
        content: Text('Erase entire $_mode EEPROM to 0xFF?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ERASE'),
          ),
        ],
      ),
    );
    if (ok == true) {
      setState(() {
        _erasePct = 0;
        _statusText = 'ERASING ($_mode)...';
        _verifyBadge = 'ERASING';
      });
      BtService.instance.send('CMD:EEP_ERASE:$_mode');
    }
  }

  Widget _miniProg(String label, int pct, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 10.5)),
            Text('$pct%',
                style: TextStyle(
                    fontSize: 10.5, fontWeight: FontWeight.bold, color: color)),
          ],
        ),
        const SizedBox(height: 2),
        LinearProgressIndicator(
          value: (pct.clamp(0, 100)) / 100.0,
          minHeight: 6,
          backgroundColor: Colors.white12,
          valueColor: AlwaysStoppedAnimation<Color>(color),
        ),
      ],
    );
  }

  Widget _buildHexDump() {
    if (_bufferBytes.isEmpty) {
      return const Center(
        child: Text(
          'Read an EEPROM or select a file from the App Vault\nto inspect HEX bytes, FF gaps, and CRC32.',
          textAlign: TextAlign.center,
          style: TextStyle(
              color: Color(0xFF5F86B8), fontSize: 11, fontFamily: 'monospace'),
        ),
      );
    }
    final rowCount = (_bufferBytes.length / 8).ceil();
    return ListView.builder(
      itemCount: rowCount,
      itemBuilder: (_, r) {
        final start = r * 8;
        final end = math.min(start + 8, _bufferBytes.length);
        final addr = start.toRadixString(16).toUpperCase().padLeft(4, '0');
        final spans = <TextSpan>[
          TextSpan(
            text: '$addr: ',
            style: const TextStyle(color: Color(0xFF5F86B8)),
          ),
        ];
        final asciiBuf = StringBuffer();
        for (int i = start; i < end; i++) {
          final b = _bufferBytes[i];
          final hx = b.toRadixString(16).toUpperCase().padLeft(2, '0');
          spans.add(
            TextSpan(
              text: '$hx ',
              style: TextStyle(
                color: b == 0xFF ? const Color(0xFFFFCA28) : Colors.white,
                fontWeight: b == 0xFF ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          );
          asciiBuf.write((b >= 32 && b <= 126) ? String.fromCharCode(b) : '.');
        }
        spans.add(
          TextSpan(
            text: ' |$asciiBuf',
            style: const TextStyle(color: Color(0xFF00E676)),
          ),
        );
        return RichText(
          text: TextSpan(
            style: const TextStyle(fontFamily: 'monospace', fontSize: 10.5),
            children: spans,
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    _readSearchCtrl.dispose();
    _writeSearchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final badgeColor = _verifyBadge == 'CRC OK'
        ? const Color(0xFF00E676)
        : _verifyBadge.contains('MISSING') || _verifyBadge.contains('BLANK')
            ? const Color(0xFFFFCA28)
            : const Color(0xFF00D4FF);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'ISP', label: Text('ISP (4-Wire)')),
            ButtonSegment(value: 'SOCKET', label: Text('Socket / Open')),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        const SizedBox(height: 10),

        // UNIFIED EEPROM MONITOR
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFF040912),
            borderRadius: BorderRadius.circular(12),
            border:
                Border.all(color: const Color(0xFF00D4FF).withOpacity(0.55)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('EEPROM MONITOR — $_statusText',
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF00D4FF))),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: badgeColor.withOpacity(0.16),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: badgeColor.withOpacity(0.55)),
                    ),
                    child: Text(_verifyBadge,
                        style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: badgeColor)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF0C1729),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text('CHIP: $_detectedChip',
                          style: const TextStyle(
                              fontSize: 10.5, fontFamily: 'monospace'),
                          overflow: TextOverflow.ellipsis),
                    ),
                    Text('$_detectedSize | $_mode',
                        style: const TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF00D4FF),
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                      child: _miniProg(
                          'Buffering', _bufPct, const Color(0xFF00D4FF))),
                  const SizedBox(width: 8),
                  Expanded(
                      child:
                          _miniProg('Read/Copy', _copyPct, Colors.blueAccent)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                      child: _miniProg(
                          'Writing', _writePct, const Color(0xFF00E676))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _miniProg('Erasing', _erasePct, Colors.redAccent)),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                height: 148,
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF02060B),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                      color: const Color(0xFF00E676).withOpacity(0.35)),
                ),
                child: _buildHexDump(),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('FF Blank/Missing: $_ffCount',
                      style: const TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                          color: Colors.white70)),
                  Text(
                      'CRC32: ${_bufferBytes.isEmpty ? '----' : formatHexCrc(_crc32)}',
                      style: const TextStyle(
                          fontSize: 10.5,
                          fontFamily: 'monospace',
                          color: Color(0xFF00E676))),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        // READ / COPY TO APP VAULT + OPTIONAL BACKUP FOLDER
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('READ / COPY TO APP VAULT',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF00D4FF))),
                    OutlinedButton(
                      onPressed: _browseExportFolder,
                      child: const Text('Backup Folder',
                          style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
                TextField(
                  controller: _readSearchCtrl,
                  onChanged: (v) => _updateSearch(v, true),
                  decoration: const InputDecoration(
                    labelText: 'Company / File Name (4 letters search Vault)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_readMatches.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    children: _readMatches
                        .map((f) => ActionChip(
                              label: Text(_fileBaseName(f),
                                  style: const TextStyle(fontSize: 11)),
                              onPressed: () {
                                setState(() {
                                  _readSearchCtrl.text = _fileBaseName(f);
                                  _readMatches = [];
                                });
                              },
                            ))
                        .toList(),
                  ),
                const SizedBox(height: 4),
                Text(
                  _exportFolder.isEmpty
                      ? 'Backup Folder: Internal Vault only'
                      : 'Backup Folder: $_exportFolder',
                  style: const TextStyle(fontSize: 10.5, color: Colors.white60),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _startRead,
                    icon: const Icon(Icons.download, size: 18),
                    label: const Text('READ & SAVE TO VAULT'),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // WRITE / ERASE FROM APP VAULT OR IMPORT
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('WRITE / ERASE EEPROM',
                        style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF00E676))),
                    OutlinedButton(
                      onPressed: _importToVaultAndLoad,
                      child: const Text('Import File',
                          style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
                TextField(
                  controller: _writeSearchCtrl,
                  onChanged: (v) => _updateSearch(v, false),
                  decoration: const InputDecoration(
                    labelText: 'Search App Vault (first 4 letters)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_writeMatches.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    children: _writeMatches
                        .map((f) => ActionChip(
                              label: Text(_fileBaseName(f),
                                  style: const TextStyle(fontSize: 11)),
                              onPressed: () => _loadVaultFile(f),
                            ))
                        .toList(),
                  ),
                const SizedBox(height: 4),
                Text('Selected: $_activeFileLabel',
                    style:
                        const TextStyle(fontSize: 10.5, color: Colors.white60),
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00E676),
                          foregroundColor: Colors.black,
                        ),
                        onPressed: _startWrite,
                        icon: const Icon(Icons.upload, size: 18),
                        label: const Text('WRITE'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.redAccent,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _startErase,
                      icon: const Icon(Icons.delete_forever, size: 18),
                      label: const Text('ERASE'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // IN-APP EEPROM VAULT LIST
        Card(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'IN-APP EEPROM VAULT (${_vaultFiles.length} files stored offline)',
                  style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.amberAccent),
                ),
                const Divider(height: 10),
                if (_vaultFiles.isEmpty)
                  const Text(
                    'No files stored yet. Read an EEPROM or tap "Import File" to save permanently inside the app.',
                    style: TextStyle(fontSize: 11.5, color: Colors.white54),
                  )
                else
                  ..._vaultFiles.map(
                    (f) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.insert_drive_file_outlined,
                          color: Color(0xFF00D4FF), size: 20),
                      title: Text(_fileBaseName(f),
                          style: const TextStyle(fontSize: 12)),
                      subtitle: Text('${f.lengthSync()} bytes',
                          style: const TextStyle(fontSize: 10)),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.redAccent, size: 18),
                        onPressed: () => _deleteVaultFile(f),
                      ),
                      onTap: () => _loadVaultFile(f),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ======================= 6. RESISTOR (COLOR CODE + SMD + NTC) =======================
class ResistorScreen extends StatefulWidget {
  const ResistorScreen({super.key});

  @override
  State<ResistorScreen> createState() => _ResistorScreenState();
}

class _ResistorScreenState extends State<ResistorScreen> {
  int _bands = 4;
  int _b1 = 1, _b2 = 0, _mul = 2, _tol = 0;

  final List> _digitColors = [
    {'name': 'Black', 'color': Colors.black},
    {'name': 'Brown', 'color': const Color(0xFF795548)},
    {'name': 'Red', 'color': Colors.red},
    {'name': 'Orange', 'color': Colors.orange},
    {'name': 'Yellow', 'color': Colors.yellow},
    {'name': 'Green', 'color': Colors.green},
    {'name': 'Blue', 'color': Colors.blue},
    {'name': 'Violet', 'color': Colors.purple},
    {'name': 'Grey', 'color': Colors.grey},
    {'name': 'White', 'color': Colors.white},
  ];

  final List> _tolColors = [
    {'name': 'Gold (±5%)', 'color': const Color(0xFFFFD700), 'tol': '±5%'},
    {'name': 'Silver (±10%)', 'color': const Color(0xFFC0C0C0), 'tol': '±10%'},
    {'name': 'Brown (±1%)', 'color': const Color(0xFF795548), 'tol': '±1%'},
    {'name': 'Red (±2%)', 'color': Colors.red, 'tol': '±2%'},
  ];

  final TextEditingController _smdCtrl = TextEditingController();
  String _smdResult = 'Enter SMD code (103, 4702, 4R7)';

  String _fmt(double v) {
    if (v >= 1e6) return '${(v / 1e6).toStringAsFixed(2)} MΩ';
    if (v >= 1e3) return '${(v / 1e3).toStringAsFixed(2)} kΩ';
    return '${v.toStringAsFixed(2)} Ω';
  }

  void _calcSmd(String raw) {
    final code = raw.trim().toUpperCase();
    if (code.isEmpty) {
      setState(() => _smdResult = 'Enter SMD code (103, 4702, 4R7)');
      return;
    }
    if (code.contains('R')) {
      final v = double.tryParse(code.replaceAll('R', '.'));
      setState(() => _smdResult = v != null ? _fmt(v) : 'Invalid Code');
      return;
    }
    if (RegExp(r'^\d{3}$').hasMatch(code)) {
      final s = int.parse(code.substring(0, 2));
      final e = int.parse(code.substring(2));
      setState(() => _smdResult = _fmt(s * math.pow(10, e).toDouble()));
      return;
    }
    if (RegExp(r'^\d{4}$').hasMatch(code)) {
      final s = int.parse(code.substring(0, 3));
      final e = int.parse(code.substring(3));
      setState(() => _smdResult = _fmt(s * math.pow(10, e).toDouble()));
      return;
    }
    setState(() => _smdResult = 'Unsupported Code');
  }

  @override
  void dispose() {
    _smdCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final val = ((_b1 * 10) + _b2) * math.pow(10, _mul).toDouble();
    final tol = _bands == 3 ? '±20%' : _tolColors[_tol]['tol'] as String;

    return DefaultTabController(
      length: 3,
      child: Column(
        children: [
          const TabBar(
            tabs: [
              Tab(text: 'Color Code'),
              Tab(text: 'SMD Code'),
              Tab(text: 'NTC Chart'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(value: 3, label: Text('3-Band')),
                        ButtonSegment(value: 4, label: Text('4-Band')),
                      ],
                      selected: {_bands},
                      onSelectionChanged: (s) =>
                          setState(() => _bands = s.first),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 105,
                      child: CustomPaint(
                        painter: _ResistorPainter(
                          b1: _digitColors[_b1]['color'] as Color,
                          b2: _digitColors[_b2]['color'] as Color,
                          mul: _digitColors[_mul]['color'] as Color,
                          tol: _bands == 4
                              ? _tolColors[_tol]['color'] as Color
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: Text(
                        '${_fmt(val)}  $tol',
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF00E676),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      value: _b1,
                      decoration: const InputDecoration(
                          labelText: 'Band 1', border: OutlineInputBorder()),
                      items: List.generate(
                        _digitColors.length,
                        (i) => DropdownMenuItem(
                            value: i,
                            child: Text(_digitColors[i]['name'] as String)),
                      ),
                      onChanged: (v) => setState(() => _b1 = v ?? 1),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      value: _b2,
                      decoration: const InputDecoration(
                          labelText: 'Band 2', border: OutlineInputBorder()),
                      items: List.generate(
                        _digitColors.length,
                        (i) => DropdownMenuItem(
                            value: i,
                            child: Text(_digitColors[i]['name'] as String)),
                      ),
                      onChanged: (v) => setState(() => _b2 = v ?? 0),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      value: _mul,
                      decoration: const InputDecoration(
                          labelText: 'Multiplier (Band 3)',
                          border: OutlineInputBorder()),
                      items: List.generate(
                        _digitColors.length,
                        (i) => DropdownMenuItem(
                            value: i,
                            child:
                                Text('${_digitColors[i]['name']} (×10^$i)')),
                      ),
                      onChanged: (v) => setState(() => _mul = v ?? 2),
                    ),
                    if (_bands == 4) ...[
                      const SizedBox(height: 8),
                      DropdownButtonFormField<int>(
                        value: _tol,
                        decoration: const InputDecoration(
                            labelText: 'Tolerance (Band 4)',
                            border: OutlineInputBorder()),
                        items: List.generate(
                          _tolColors.length,
                          (i) => DropdownMenuItem(
                              value: i,
                              child: Text(_tolColors[i]['name'] as String)),
                        ),
                        onChanged: (v) => setState(() => _tol = v ?? 0),
                      ),
                    ],
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      TextField(
                        controller: _smdCtrl,
                        onChanged: _calcSmd,
                        decoration: const InputDecoration(
                          labelText: 'SMD Code (103, 4702, 4R7)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              _smdResult,
                              style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF00D4FF)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ListView(
                  padding: const EdgeInsets.all(14),
                  children: const [
                    ListTile(
                        title: Text('5K NTC Sensor (25°C)'),
                        trailing: Text('5.0 kΩ')),
                    Divider(),
                    ListTile(
                        title: Text('10K NTC Sensor (25°C)'),
                        trailing: Text('10.0 kΩ')),
                    Divider(),
                    ListTile(
                        title: Text('15K NTC Sensor (25°C)'),
                        trailing: Text('15.0 kΩ')),
                    Divider(),
                    ListTile(
                        title: Text('20K NTC Sensor (25°C)'),
                        trailing: Text('20.0 kΩ')),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ResistorPainter extends CustomPainter {
  final Color b1, b2, mul;
  final Color? tol;
  _ResistorPainter(
      {required this.b1, required this.b2, required this.mul, this.tol});

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    canvas.drawLine(
      Offset(12, cy),
      Offset(size.width - 12, cy),
      Paint()
        ..color = Colors.grey.shade400
        ..strokeWidth = 6,
    );
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(
          center: Offset(size.width / 2, cy),
          width: size.width * 0.62,
          height: 58),
      const Radius.circular(16),
    );
    canvas.drawRRect(body, Paint()..color = const Color(0xFFD8B888));

    void band(double ratio, Color c) {
      final bx = body.left + body.width * ratio;
      canvas.drawRect(
        Rect.fromCenter(center: Offset(bx, cy), width: 14, height: 58),
        Paint()..color = c,
      );
    }

    band(0.20, b1);
    band(0.38, b2);
    band(0.56, mul);
    if (tol != null) band(0.80, tol!);
  }

  @override
  bool shouldRepaint(covariant _ResistorPainter oldDelegate) => true;
}
