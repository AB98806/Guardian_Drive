import 'dart:async';
import 'dart:math';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:noise_meter/noise_meter.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:googleapis_auth/auth_io.dart' as auth;
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  } catch (e) {
    debugPrint("Firebase Error: $e");
  }
  runApp(const GuardianDriveApp());
}

class LogEntry {
  final String type;
  final String value;
  final DateTime timestamp;
  final String location;

  LogEntry({required this.type, required this.value, required this.timestamp, required this.location});
}

class GuardianDriveApp extends StatelessWidget {
  const GuardianDriveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: Colors.redAccent,
        colorScheme: const ColorScheme.dark(primary: Colors.redAccent, secondary: Colors.greenAccent),
        useMaterial3: true,
      ),
      home: const SensorMonitor(),
    );
  }
}

class SensorMonitor extends StatefulWidget {
  const SensorMonitor({super.key});
  @override
  State<SensorMonitor> createState() => _SensorMonitorState();
}

class _SensorMonitorState extends State<SensorMonitor> with SingleTickerProviderStateMixin {
  static const double gravity = 9.81;
  double _threshold = 1.5;
  double _noiseThreshold = 70.0;
  double _tiltThreshold = 15.0;
  final int _cooldownSeconds = 10;

  double _currentForce = 0.0;
  double _currentDb = 0.0;
  double _currentTilt = 0.0;

  double _baseTilt = 0.0;
  bool _isCalibrating = false;

  Position? _currentPosition;
  bool _isArmed = false;
  bool _alarmTriggered = false;
  bool _isCoolingDown = false;
  final List<LogEntry> _logs = [];

  StreamSubscription? _accelSub;
  StreamSubscription? _noiseSub;
  StreamSubscription? _gpsSub;
  NoiseMeter? _noiseMeter;

  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
  }

  Future<void> triggerAlarmNotification(String targetToken, String alarmType, String alarmVal) async {
    final String projectId = "guardiandrive-60a3a";
    final String url = "https://fcm.googleapis.com/v1/projects/$projectId/messages:send";

    try {
      final String response = await rootBundle.loadString('assets/service-account.json');
      final data = json.decode(response);

      final client = await auth.clientViaServiceAccount(
        auth.ServiceAccountCredentials.fromJson(data),
        ['https://www.googleapis.com/auth/firebase.messaging'],
      );

      final notificationData = {
        "message": {
          "token": targetToken,
          "notification": {
            "title": "🚨 ALARM: $alarmType",
            "body": "Wykryto zdarzenie: $alarmVal"
          },
          "android": {
            "priority": "high",
            "notification": {
              "channel_id": "high_importance_channel",
              "sound": "default"
            }
          }
        }
      };

      final result = await client.post(
        Uri.parse(url),
        headers: {'Content-Type': 'application/json'},
        body: json.encode(notificationData),
      );

      if (result.statusCode == 200) {
        debugPrint("🔔 Powiadomienie wysłane pomyślnie!");
      } else {
        debugPrint("❌ Błąd FCM: ${result.body}");
      }

      client.close();
    } catch (e) {
      debugPrint("❌ Krytyczny błąd wysyłki: $e");
    }
  }

  Future<void> _initGps() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;
    try {
      Position pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      if (mounted) setState(() => _currentPosition = pos);
    } catch (e) {
      debugPrint("GPS Error: $e");
    }
  }

  Future<void> _checkPermissions() async {
    await [Permission.microphone, Permission.location, Permission.sensors].request();
  }

  void _toggleGuard() async {
    if (!_isArmed) {
      await _checkPermissions();
      await _initGps();

      setState(() {
        _isArmed = true;
        _isCalibrating = true;
        _alarmTriggered = false;
      });

      _addLog("SYSTEM", "⏳ KALIBRACJA SENSORÓW (5s)...", sendToCloud: false);
      _startListening();

      Timer(const Duration(seconds: 5), () {
        if (mounted && _isArmed) {
          setState(() {
            _baseTilt = _currentTilt;
            _isCalibrating = false;
          });
          _addLog("SYSTEM", "🛡️ UZBROJONO (Baza: ${_baseTilt.toStringAsFixed(1)}°)", sendToCloud: false);
        }
      });
    } else {
      _stopListening();
      setState(() {
        _isArmed = false;
        _isCalibrating = false;
        _baseTilt = 0.0;
      });
      _addLog("SYSTEM", "🔓 SYSTEM ROZBROJONY", sendToCloud: false);
    }
  }

  void _startListening() {
    _accelSub = accelerometerEventStream().listen((event) {
      double totalForce = sqrt(pow(event.x, 2) + pow(event.y, 2) + pow(event.z, 2));
      double impactForce = (totalForce - gravity).abs();
      double rawTilt = acos((event.z / totalForce).clamp(-1.0, 1.0)) * (180 / pi);

      if (mounted) {
        setState(() {
          _currentForce = impactForce;
          _currentTilt = rawTilt;
        });
      }

      if (_isArmed && !_isCalibrating && !_isCoolingDown) {
        double tiltDiff = (rawTilt - _baseTilt).abs();

        if (impactForce > _threshold) {
          _triggerAlarm("WSTRZĄS", "${impactForce.toStringAsFixed(2)} m/s²");
        }
        // NOWA LOGIKA PRZECHYŁU: Zapamiętuje nową pozycję po alarmie
        else if (tiltDiff > _tiltThreshold) {
          String valString = "+${tiltDiff.toStringAsFixed(1)}° (Nowa baza: ${rawTilt.toStringAsFixed(1)}°)";

          // Kluczowa zmiana: aktualizujemy _baseTilt, aby nie spamować
          setState(() {
            _baseTilt = rawTilt;
          });

          _triggerAlarm("PRZECHYŁ", valString);
          debugPrint("🔄 Zaktualizowano bazę przechyłu na: ${rawTilt.toStringAsFixed(1)}°");
        }
      }
    });

    _noiseMeter = NoiseMeter();
    _noiseSub = _noiseMeter?.noise.listen((noiseReading) {
      if (mounted) setState(() => _currentDb = noiseReading.meanDecibel);
      if (_currentDb > _noiseThreshold && _isArmed && !_isCalibrating && !_isCoolingDown) {
        _triggerAlarm("HAŁAS", "${_currentDb.toStringAsFixed(1)} dB");
      }
    });

    _gpsSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 5),
    ).listen((pos) {
      if (mounted) setState(() => _currentPosition = pos);
    });
  }

  void _triggerAlarm(String type, String val) {
    setState(() {
      _alarmTriggered = true;
      _isCoolingDown = true;
    });

    _addLog("🚨 ALARM: $type", val, sendToCloud: true);

    Timer(Duration(seconds: _cooldownSeconds), () {
      if (mounted && _isArmed) {
        setState(() {
          _alarmTriggered = false;
          _isCoolingDown = false;
        });
      }
    });
  }

  void _addLog(String type, String val, {required bool sendToCloud}) {
    final now = DateTime.now();
    final String formattedTime =
        "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}";

    final loc = _currentPosition != null
        ? "${_currentPosition!.latitude.toStringAsFixed(4)}, ${_currentPosition!.longitude.toStringAsFixed(4)}"
        : "Szukanie GPS...";

    setState(() {
      _logs.insert(0, LogEntry(type: type, value: val, timestamp: now, location: loc));
    });

    if (sendToCloud) {
      FirebaseFirestore.instance.collection('guardian_logs').add({
        'type': type,
        'value': val,
        'timestamp': FieldValue.serverTimestamp(),
        'exact_time': formattedTime,
        'date_iso': now.toIso8601String(),
        'location': loc,
        'status': 'DANGER',
      }).then((_) async {
        debugPrint("✅ Log wysłany do Firestore");

        try {
          DocumentSnapshot doc = await FirebaseFirestore.instance
              .collection('user_devices')
              .doc('main_client')
              .get();

          if (doc.exists) {
            String? targetToken = (doc.data() as Map<String, dynamic>)['token'];
            if (targetToken != null) {
              triggerAlarmNotification(targetToken, type, val);
            }
          }
        } catch (e) {
          debugPrint("❌ Błąd pobierania tokenu: $e");
        }
      }).catchError((e) => debugPrint("❌ Błąd zapisu: $e"));
    }
  }

  void _stopListening() {
    _accelSub?.cancel();
    _noiseSub?.cancel();
    _gpsSub?.cancel();
  }

  @override
  void dispose() {
    _stopListening();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text("GuardianDrive Cloud"),
          centerTitle: true,
          bottom: const TabBar(tabs: [Tab(text: "MONITOR"), Tab(text: "USTAWIENIA")]),
        ),
        body: TabBarView(children: [_buildMonitorTab(), _buildSettingsTab()]),
      ),
    );
  }

  Widget _buildMonitorTab() {
    Color statusColor = _alarmTriggered ? Colors.red : (_isArmed ? Colors.greenAccent : Colors.grey);
    if (_isCoolingDown && !_alarmTriggered) statusColor = Colors.orangeAccent;
    if (_isCalibrating) statusColor = Colors.blueAccent;

    return Column(
      children: [
        Container(
          width: double.infinity,
          color: statusColor.withOpacity(0.1),
          padding: const EdgeInsets.symmetric(vertical: 15),
          child: Center(
            child: Text(
              _alarmTriggered
                  ? "!!! NARUSZENIE !!!"
                  : (_isCalibrating
                  ? "⏳ KALIBRACJA... NIE RUSZAJ"
                  : (_isCoolingDown ? "RESETOWANIE SENSORÓW..." : (_isArmed ? "SYSTEM AKTYWNY" : "SYSTEM WYŁĄCZONY"))),
              style: TextStyle(color: statusColor, fontWeight: FontWeight.bold, fontSize: 18, letterSpacing: 2),
            ),
          ),
        ),
        const SizedBox(height: 20),
        ScaleTransition(
          scale: _isArmed && !_alarmTriggered && !_isCalibrating
              ? Tween(begin: 1.0, end: 1.05).animate(_pulseController)
              : const AlwaysStoppedAnimation(1.0),
          child: Container(
            padding: const EdgeInsets.all(25),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: statusColor, width: 4),
              boxShadow: [BoxShadow(color: statusColor.withOpacity(0.2), blurRadius: 20, spreadRadius: 5)],
            ),
            child: Icon(
              _alarmTriggered ? Icons.report_problem : (_isCalibrating ? Icons.hourglass_top : (_isArmed ? Icons.shield : Icons.shield_outlined)),
              size: 80, color: statusColor,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _sensorValue("WSTRZĄS", _currentForce.toStringAsFixed(1), "m/s²"),
            _sensorValue("HAŁAS", _currentDb.toStringAsFixed(0), "dB"),
            _sensorValue("PRZECHYŁ",
                _isCalibrating ? "--" : (_currentTilt - _baseTilt).abs().toStringAsFixed(1), "°"),
          ],
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: ElevatedButton(
            onPressed: _toggleGuard,
            style: ElevatedButton.styleFrom(
              backgroundColor: _isArmed ? Colors.red.withOpacity(0.8) : Colors.green.withOpacity(0.8),
              minimumSize: const Size(double.infinity, 55),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
            ),
            child: Text(_isArmed ? "ROZBRÓJ" : "UZBRÓJ", style: const TextStyle(fontSize: 18, color: Colors.white)),
          ),
        ),
        const Divider(height: 30),
        Expanded(
          child: ListView.builder(
            itemCount: _logs.length,
            itemBuilder: (context, index) {
              final log = _logs[index];
              final String timeLabel = "${log.timestamp.hour.toString().padLeft(2, '0')}:"
                  "${log.timestamp.minute.toString().padLeft(2, '0')}:"
                  "${log.timestamp.second.toString().padLeft(2, '0')}";
              final String dateLabel = "${log.timestamp.day.toString().padLeft(2, '0')}.${log.timestamp.month.toString().padLeft(2, '0')}";

              return ListTile(
                dense: true,
                leading: Icon(
                    log.type.contains("ALARM") ? Icons.warning_amber_rounded : Icons.info_outline,
                    color: log.type.contains("ALARM") ? Colors.redAccent : Colors.blueAccent
                ),
                title: Text(log.type, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("${log.value} | 📍 ${log.location}"),
                    Text("$dateLabel | $timeLabel", style: const TextStyle(color: Colors.grey, fontSize: 10)),
                  ],
                ),
                isThreeLine: true,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _sensorValue(String label, String val, String unit) {
    return Column(
      children: [
        Text(label, style: const TextStyle(color: Colors.grey, fontSize: 10)),
        Text("$val $unit", style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }

  Widget _buildSettingsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(25.0),
      child: Column(
        children: [
          _settingSlider("CZUŁOŚĆ WSTRZĄSÓW", _threshold, 0.2, 5.0, (v) => setState(() => _threshold = v), "m/s²"),
          const SizedBox(height: 25),
          _settingSlider("PRÓG HAŁASU", _noiseThreshold, 40, 110, (v) => setState(() => _noiseThreshold = v), "dB"),
          const SizedBox(height: 25),
          _settingSlider("PRÓG PRZECHYŁU", _tiltThreshold, 2.0, 45.0, (v) => setState(() => _tiltThreshold = v), "°"),
          const SizedBox(height: 40),
          const Icon(Icons.history_toggle_off, color: Colors.grey, size: 30),
          const SizedBox(height: 10),
          const Text(
            "System kalibruje przechył przez 5 sekund po uzbrojeniu.\nPo każdym alarmie przechyłu baza jest resetowana do aktualnej pozycji.",
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _settingSlider(String title, double val, double min, double max, Function(double) onChanged, String unit) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent, fontSize: 12)),
            Text("${val.toStringAsFixed(1)} $unit", style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ],
        ),
        Slider(
          value: val,
          min: min,
          max: max,
          onChanged: onChanged,
          activeColor: Colors.redAccent,
        ),
      ],
    );
  }
}