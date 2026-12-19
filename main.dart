import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_bluetooth_serial/flutter_bluetooth_serial.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:file_picker/file_picker.dart';

void main() => runApp(const TgSmartTechApp());

class TgSmartTechApp extends StatelessWidget {
  const TgSmartTechApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TG SMART TECHNOLOGY',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B111B),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF22D3EE),
          secondary: Color(0xFF34D399),
          surface: Color(0xFF162133),
        ),
      ),
      home: const SplashPage(),
    );
  }
}

// === SHARED BLUETOOTH MANAGER (Classic SPP -> TG_SMART_TECH_ESP32) ===
class EspBtService {
  static final EspBtService instance = EspBtService._();
  EspBtService._();

  BluetoothConnection? connection;
  String? deviceName;
  final StreamController<String> lineController = StreamController<String>.broadcast();
  String _rxBuffer = '';

  bool get isConnected => connection != null && connection!.isConnected;

  Future<void> requestPermissions() async {
    await [
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.locationWhenInUse,
    ].request();
  }

  Future<List<BluetoothDevice>> getPairedDevices() async {
    await requestPermissions();
    return FlutterBluetoothSerial.instance.getBondedDevices();
  }

  Future<bool> connect(BluetoothDevice device) async {
    try {
      await disconnect();
      connection = await BluetoothConnection.toAddress(device.address);
      deviceName = device.name ?? device.address;
      connection!.input!.listen((Uint8List data) {
        _rxBuffer += utf8.decode(data, allowMalformed: true);
        while (_rxBuffer.contains('\n')) {
          final idx = _rxBuffer.indexOf('\n');
          final line = _rxBuffer.substring(0, idx).trim();
          _rxBuffer = _rxBuffer.substring(idx + 1);
          if (line.isNotEmpty) lineController.add(line);
        }
      }, onDone: () {
        connection = null;
        deviceName = null;
      });
      send('PING');
      return true;
    } catch (_) {
      return false;
    }
  }

  void send(String cmd) {
    if (isConnected) {
      connection!.output.add(utf8.encode('$cmd\n'));
    }
  }

  Future<void> disconnect() async {
    try {
      await connection?.close();
    } catch (_) {}
    connection = null;
    deviceName = null;
  }
}

// === STARTUP SPLASH ===
class SplashPage extends StatefulWidget {
  const SplashPage({super.key});
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomePage()));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: const [
            Icon(Icons.memory, size: 74, color: Color(0xFF22D3EE)),
            SizedBox(height: 18),
            Text('TG SMART TECHNOLOGY', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: 1)),
            SizedBox(height: 6),
            Text('Powered by Tapas Ghosh', style: TextStyle(fontSize: 14, color: Color(0xFF22D3EE), fontWeight: FontWeight.w600)),
            SizedBox(height: 18),
            Text('100% Offline • AC PCB Tool', style: TextStyle(fontSize: 12, color: Colors.white54)),
          ],
        ),
      ),
    );
  }
}

// === HOME MENU (EXACT 6 MODULES) ===
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final bt = EspBtService.instance;

  Future<void> _pickDevice() async {
    final devices = await bt.getPairedDevices();
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF131D2D),
      builder: (_) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Select Paired ESP32', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          if (bt.isConnected)
            ListTile(
              leading: const Icon(Icons.link_off, color: Colors.redAccent),
              title: Text('Disconnect ${bt.deviceName ?? ""}'),
              onTap: () async {
                await bt.disconnect();
                if (mounted) { Navigator.pop(context); setState(() {}); }
              },
            ),
          if (devices.isEmpty)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('No paired devices found. Pair TG_SMART_TECH_ESP32 in Android Bluetooth Settings first.'),
            ),
          ...devices.map((d) => ListTile(
                leading: const Icon(Icons.bluetooth, color: Color(0xFF22D3EE)),
                title: Text(d.name ?? 'Unknown'),
                subtitle: Text(d.address),
                onTap: () async {
                  final ok = await bt.connect(d);
                  if (!mounted) return;
                  Navigator.pop(context);
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ok ? 'Connected to ${d.name}' : 'Connection failed'),
                  ));
                },
              )),
        ],
      ),
    );
  }

  Widget _card(String badge, String title, String sub, IconData icon, Color color, Widget page) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF162133),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF24334A)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(icon, color: color, size: 30),
                Text(badge, style: const TextStyle(fontSize: 11, color: Colors.white54, fontWeight: FontWeight.w700)),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                const SizedBox(height: 3),
                Text(sub, style: const TextStyle(fontSize: 11, color: Colors.white60)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B111B),
        elevation: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Text('TG SMART TECHNOLOGY', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            Text('Powered by Tapas Ghosh', style: TextStyle(fontSize: 11, color: Color(0xFF22D3EE))),
          ],
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 12),
            child: Chip(label: Text('OFFLINE', style: TextStyle(fontSize: 10, color: Color(0xFF34D399)))),
          )
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            InkWell(
              onTap: _pickDevice,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: bt.isConnected ? const Color(0xFF103229) : const Color(0xFF162133),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: bt.isConnected ? const Color(0xFF34D399) : const Color(0xFF24334A)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.bluetooth, color: bt.isConnected ? const Color(0xFF34D399) : const Color(0xFF22D3EE)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        bt.isConnected ? '${bt.deviceName} Connected' : 'Tap to Connect ESP32 Bluetooth',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(bt.isConnected ? 'Linked' : 'Connect', style: const TextStyle(color: Color(0xFF22D3EE))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: GridView.count(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.08,
                children: [
                  _card('01', 'UVW Tester', '3-Phase Hz (6-Pin)', Icons.waves, const Color(0xFF34D399), const UvwPage()),
                  _card('02', 'Comm Generator', 'Unlimited Loop TX', Icons.send, const Color(0xFFFBBF24), const CommGenPage()),
                  _card('03', 'Comm Recorder', 'Max 10:00 Capture', Icons.fiber_manual_record, const Color(0xFF60A5FA), const CommRecPage()),
                  _card('04', 'EEPROM', '24Cxx / 93Cxx ISP', Icons.memory, const Color(0xFF22D3EE), const EepromPage()),
                  _card('05', 'Resistance Calc', 'Color / SMD / NTC', Icons.calculate, const Color(0xFFA78BFA), const ResistorPage()),
                  _card('06', 'IC Data', 'PDF & IMG Search', Icons.menu_book, const Color(0xFFFB7185), const IcDataPage()),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// === 01 UVW TESTER ===
class UvwPage extends StatefulWidget {
  const UvwPage({super.key});
  @override
  State<UvwPage> createState() => _UvwPageState();
}

class _UvwPageState extends State<UvwPage> {
  double u = 0, v = 0, w = 0;
  bool running = false;
  StreamSubscription<String>? sub;

  @override
  void initState() {
    super.initState();
    sub = EspBtService.instance.lineController.stream.listen((line) {
      if (line.startsWith('UVW:')) {
        try {
          final m = jsonDecode(line.substring(4));
          setState(() {
            u = (m['u'] as num).toDouble();
            v = (m['v'] as num).toDouble();
            w = (m['w'] as num).toDouble();
          });
        } catch (_) {}
      }
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    EspBtService.instance.send('UVW_STOP');
    super.dispose();
  }

  void _toggle() {
    setState(() => running = !running);
    EspBtService.instance.send(running ? 'UVW_START' : 'UVW_STOP');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('01 UVW Tester')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                _phase('U', u, const Color(0xFF22D3EE)),
                const SizedBox(width: 10),
                _phase('V', v, const Color(0xFF34D399)),
                const SizedBox(width: 10),
                _phase('W', w, const Color(0xFFFBBF24)),
              ],
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _toggle,
              style: ElevatedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
              child: Text(running ? 'Stop UVW Test' : 'Start UVW Test'),
            ),
            const SizedBox(height: 16),
            const Text('Pins: U+(34) U-(35) V+(33) V-(32) W+(25) W-(26) • 10kΩ Pull-up', style: TextStyle(color: Colors.white60, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  Widget _phase(String label, double hz, Color color) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: const Color(0xFF162133), borderRadius: BorderRadius.circular(14), border: Border.all(color: color)),
          child: Column(children: [
            Text('PHASE $label', style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 11)),
            const SizedBox(height: 6),
            Text(hz.toStringAsFixed(1), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            const Text('Hz', style: TextStyle(color: Colors.white54, fontSize: 11)),
          ]),
        ),
      );
}

// === 02 COMM GENERATOR (UNLIMITED LOOP) ===
class CommGenPage extends StatefulWidget {
  const CommGenPage({super.key});
  @override
  State<CommGenPage> createState() => _CommGenPageState();
}

class _CommGenPageState extends State<CommGenPage> {
  List<Map<String, dynamic>> profiles = [];
  String q = '';
  String? activeId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('comm_profiles');
    if (raw != null) setState(() => profiles = List<Map<String, dynamic>>.from(jsonDecode(raw)));
  }

  Future<void> _del(String id) async {
    profiles.removeWhere((e) => e['id'] == id);
    final p = await SharedPreferences.getInstance();
    await p.setString('comm_profiles', jsonEncode(profiles));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shown = profiles.where((e) => (e['company'] ?? '').toString().toLowerCase().contains(q.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('02 Comm Generator (∞ Loop)')),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(labelText: 'Search Company Name', border: OutlineInputBorder()),
              onChanged: (v) => setState(() => q = v),
            ),
            const SizedBox(height: 12),
            if (activeId != null)
              ElevatedButton(
                onPressed: () { EspBtService.instance.send('COMM_STOP'); setState(() => activeId = null); },
                child: const Text('Stop Continuous TX (GPIO 27)'),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) {
                  final item = shown[i];
                  return Card(
                    child: ListTile(
                      title: Text(item['company'] ?? ''),
                      subtitle: Text('${item['model'] ?? ''} • ${(item['pulses'] as List).length} pulses'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          icon: Icon(activeId == item['id'] ? Icons.stop : Icons.play_arrow, color: const Color(0xFFFBBF24)),
                          onPressed: () {
                            if (activeId == item['id']) {
                              EspBtService.instance.send('COMM_STOP');
                              setState(() => activeId = null);
                            } else {
                              final csv = (item['pulses'] as List).take(256).join(',');
                              EspBtService.instance.send('COMM_PLAY:200:$csv');
                              setState(() => activeId = item['id']);
                            }
                          },
                        ),
                        IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: () => _del(item['id'])),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// === 03 COMM RECORDER (MAX 10 MIN STREAMING) ===
class CommRecPage extends StatefulWidget {
  const CommRecPage({super.key});
  @override
  State<CommRecPage> createState() => _CommRecPageState();
}

class _CommRecPageState extends State<CommRecPage> {
  final companyCtrl = TextEditingController();
  final modelCtrl = TextEditingController();
  final List<int> pulses = [];
  bool recording = false;
  int seconds = 0;
  Timer? timer;
  StreamSubscription<String>? sub;

  @override
  void initState() {
    super.initState();
    sub = EspBtService.instance.lineController.stream.listen((line) {
      if (line.startsWith('COMM_CHUNK:')) {
        final parts = line.substring(11).split(',');
        for (final s in parts) {
          final v = int.tryParse(s);
          if (v != null && pulses.length < 20000) pulses.add(v);
        }
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    sub?.cancel();
    super.dispose();
  }

  void _toggleRec() {
    if (recording) {
      recording = false;
      timer?.cancel();
      EspBtService.instance.send('COMM_REC_STOP');
    } else {
      pulses.clear();
      seconds = 0;
      recording = true;
      EspBtService.instance.send('COMM_REC_START');
      timer = Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() => seconds++);
        if (seconds >= 600) _toggleRec(); // 10 min max
      });
    }
    setState(() {});
  }

  Future<void> _save() async {
    if (companyCtrl.text.trim().isEmpty || pulses.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('comm_profiles');
    final list = raw != null ? List<Map<String, dynamic>>.from(jsonDecode(raw)) : <Map<String, dynamic>>[];
    list.insert(0, {
      'id': 'c_${DateTime.now().millisecondsSinceEpoch}',
      'company': companyCtrl.text.trim(),
      'model': modelCtrl.text.trim(),
      'pulses': pulses,
    });
    await p.setString('comm_profiles', jsonEncode(list));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved offline!')));
      companyCtrl.clear();
      modelCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final mm = (seconds ~/ 60).toString().padLeft(2, '0');
    final ss = (seconds % 60).toString().padLeft(2, '0');
    return Scaffold(
      appBar: AppBar(title: const Text('03 Comm Recorder (Max 10m)')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Text('Timer: $mm:$ss / 10:00  •  Pulses: ${pulses.length}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          ElevatedButton(onPressed: _toggleRec, child: Text(recording ? 'Stop Record' : 'Start Record (GPIO 16)')),
          const SizedBox(height: 16),
          TextField(controller: companyCtrl, decoration: const InputDecoration(labelText: 'Company Name *', border: OutlineInputBorder())),
          const SizedBox(height: 10),
          TextField(controller: modelCtrl, decoration: const InputDecoration(labelText: 'Model / Notes', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: _save, child: const Text('Save Signal Offline')),
        ],
      ),
    );
  }
}

// === 04 EEPROM (24Cxx & 93Cxx + 4-CHAR SEARCH + HEX MONITOR) ===
class EepromPage extends StatefulWidget {
  const EepromPage({super.key});
  @override
  State<EepromPage> createState() => _EepromPageState();
}

class _EepromPageState extends State<EepromPage> {
  String series = '24C';
  String chip = '24C08';
  String org = '16';
  String status = 'IDLE';
  String hexBuffer = '';
  StreamSubscription<String>? sub;

  @override
  void initState() {
    super.initState();
    sub = EspBtService.instance.lineController.stream.listen((line) {
      if (line.startsWith('EEPROM_DATA:')) {
        setState(() => hexBuffer = line.substring(12));
      } else if (line.startsWith('EEPROM_STATUS:')) {
        setState(() => status = line.substring(14));
      }
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chips = series == '24C'
        ? ['24C02', '24C04', '24C08', '24C16', '24C32', '24C64', '24C128', '24C256']
        : ['93C46', '93C56', '93C66', '93C76', '93C86'];
    final sizes = {'24C02': 256, '24C04': 512, '24C08': 1024, '24C16': 2048, '24C32': 4096, '24C64': 8192, '24C128': 16384, '24C256': 32768};

    return Scaffold(
      appBar: AppBar(title: const Text('04 EEPROM Programmer')),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(children: [
            Expanded(child: ElevatedButton(onPressed: () => setState(() { series = '24C'; chip = '24C08'; }), child: const Text('24Cxx (I2C)'))),
            const SizedBox(width: 8),
            Expanded(child: ElevatedButton(onPressed: () => setState(() { series = '93C'; chip = '93C46'; }), child: const Text('93Cxx (Microwire)'))),
          ]),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: chips.contains(chip) ? chip : chips.first,
            items: chips.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
            onChanged: (v) => setState(() => chip = v ?? chips.first),
            decoration: const InputDecoration(labelText: 'EEPROM IC', border: OutlineInputBorder()),
          ),
          if (series == '93C') ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: org,
              items: const [DropdownMenuItem(value: '16', child: Text('16-bit (ORG=VCC)')), DropdownMenuItem(value: '8', child: Text('8-bit (ORG=GND)'))],
              onChanged: (v) => setState(() => org = v ?? '16'),
              decoration: const InputDecoration(labelText: '93Cxx Mode', border: OutlineInputBorder()),
            ),
          ],
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: ElevatedButton(
                onPressed: () {
                  setState(() => status = 'RECEIVING...');
                  if (series == '24C') {
                    EspBtService.instance.send('EEPROM_READ_24C:${sizes[chip] ?? 1024}');
                  } else {
                    EspBtService.instance.send('EEPROM_READ_93C:$chip:$org');
                  }
                },
                child: const Text('Read IC'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ElevatedButton(
                onPressed: () {
                  if (hexBuffer.isEmpty) return;
                  setState(() => status = 'SENDING...');
                  if (series == '24C') {
                    EspBtService.instance.send('EEPROM_WRITE_24C:${sizes[chip] ?? 1024}:$hexBuffer');
                  } else {
                    EspBtService.instance.send('EEPROM_WRITE_93C:$chip:$org:$hexBuffer');
                  }
                },
                child: const Text('Write IC'),
              ),
            ),
          ]),
          const SizedBox(height: 12),
          Text('Status: $status', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF34D399))),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0xFF060D16), borderRadius: BorderRadius.circular(10)),
            child: Text(hexBuffer.isEmpty ? 'No HEX data loaded.' : hexBuffer.substring(0, hexBuffer.length.clamp(0, 240)),
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12, color: Color(0xFF7DD3FC))),
          ),
        ],
      ),
    );
  }
}

// === 05 RESISTANCE CALCULATOR (SMD DECODER) ===
class ResistorPage extends StatefulWidget {
  const ResistorPage({super.key});
  @override
  State<ResistorPage> createState() => _ResistorPageState();
}

class _ResistorPageState extends State<ResistorPage> {
  String smdOut = '10 kΩ';

  void _decode(String raw) {
    final c = raw.trim().toUpperCase();
    if (c.isEmpty) { setState(() => smdOut = '--'); return; }
    if (RegExp(r'^0+$').hasMatch(c)) { setState(() => smdOut = '0 Ω Jumper'); return; }
    if (c.contains('R')) {
      final v = double.tryParse(c.replaceAll('R', '.'));
      setState(() => smdOut = v != null ? '$v Ω' : 'Invalid');
      return;
    }
    if (RegExp(r'^\d{3}$').hasMatch(c)) {
      final base = int.parse(c.substring(0, 2));
      final exp = int.parse(c[2]);
      double ohms = base.toDouble();
      for (int i = 0; i < exp; i++) { ohms *= 10; }
      setState(() => smdOut = ohms >= 1000000 ? '${ohms / 1000000} MΩ' : (ohms >= 1000 ? '${ohms / 1000} kΩ' : '$ohms Ω'));
      return;
    }
    setState(() => smdOut = 'Use 3-digit / R-notation');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('05 Resistance Calculator')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(labelText: 'SMD Code (e.g. 103, 472, 4R7)', border: OutlineInputBorder()),
              onChanged: _decode,
            ),
            const SizedBox(height: 18),
            Text(smdOut, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Color(0xFF22D3EE))),
          ],
        ),
      ),
    );
  }
}

// === 06 IC DATA (ADD PDF/IMG + 4-CHAR SEARCH) ===
class IcDataPage extends StatefulWidget {
  const IcDataPage({super.key});
  @override
  State<IcDataPage> createState() => _IcDataPageState();
}

class _IcDataPageState extends State<IcDataPage> {
  List<Map<String, String>> items = [];
  String q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('ic_data_list');
    if (raw != null) setState(() => items = List<Map<String, String>>.from((jsonDecode(raw) as List).map((e) => Map<String, String>.from(e))));
  }

  Future<void> _addFile() async {
    final res = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg']);
    if (res == null || res.files.isEmpty) return;
    final f = res.files.first;
    items.insert(0, {'name': f.name, 'path': f.path ?? ''});
    final p = await SharedPreferences.getInstance();
    await p.setString('ic_data_list', jsonEncode(items));
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shown = items.where((e) => (e['name'] ?? '').toLowerCase().contains(q.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('06 IC Data (PDF / IMG)')),
      floatingActionButton: FloatingActionButton(onPressed: _addFile, child: const Icon(Icons.add)),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(labelText: 'Search IC (First 4 chars)', border: OutlineInputBorder()),
              onChanged: (v) => setState(() => q = v),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: shown.length,
                itemBuilder: (_, i) => ListTile(
                  leading: Icon((shown[i]['name'] ?? '').toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf : Icons.image, color: const Color(0xFFFB7185)),
                  title: Text(shown[i]['name'] ?? ''),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
