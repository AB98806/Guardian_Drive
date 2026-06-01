import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart'; // Dodano import
import 'firebase_options.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  print("Otrzymano powiadomienie w tle: ${message.notification?.title}");
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
  runApp(const GuardianClientApp());
}

class GuardianClientApp extends StatelessWidget {
  const GuardianClientApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Guardian Klient',
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: Colors.blueAccent,
        colorScheme: const ColorScheme.dark(
          primary: Colors.blueAccent,
          secondary: Colors.redAccent,
        ),
        useMaterial3: true,
      ),
      home: const ClientDashboard(),
    );
  }
}

class ClientDashboard extends StatefulWidget {
  const ClientDashboard({super.key});
  @override
  State<ClientDashboard> createState() => _ClientDashboardState();
}

class _ClientDashboardState extends State<ClientDashboard> {
  String _status = "Inicjalizacja...";
  String? _myToken;

  @override
  void initState() {
    super.initState();
    _setupNotifications();
  }

  // FUNKCJA OTWIERAJĄCA MAPY GOOGLE
  Future<void> _openMap(String location) async {
    // Czyścimy stringa z ewentualnych spacji i tekstu "📍"
    String coordinates = location.replaceAll("📍", "").trim();

    // Tworzymy link do Google Maps (obsługuje format "lat,long")
    final String googleMapsUrl = "https://www.google.com/maps/search/?api=1&query=$coordinates";
    final Uri uri = Uri.parse(googleMapsUrl);

    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      } else {
        throw 'Nie można otworzyć mapy';
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Błąd mapy: $e")),
      );
    }
  }

  Future<void> _setupNotifications() async {
    FirebaseMessaging messaging = FirebaseMessaging.instance;
    NotificationSettings settings = await messaging.requestPermission(
      alert: true, badge: true, sound: true,
    );

    if (settings.authorizationStatus == AuthorizationStatus.authorized) {
      _myToken = await messaging.getToken();
      if (_myToken != null) {
        await FirebaseFirestore.instance
            .collection('user_devices')
            .doc('main_client')
            .set({
          'token': _myToken,
          'last_update': FieldValue.serverTimestamp(),
          'device_model': 'Odbiornik Klienta',
        });
        setState(() => _status = "System Gotowy - Czuwanie");
      }
    } else {
      setState(() => _status = "Błąd: Brak uprawnień");
    }

    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      if (message.notification != null) {
        _showAlarmDialog(
            message.notification!.title ?? "ALARM",
            message.notification!.body ?? "Wykryto zagrożenie!"
        );
      }
    });
  }

  void _showAlarmDialog(String title, String body) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.red[900],
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.white, size: 40),
            SizedBox(width: 10),
            Text("UWAGA!", style: TextStyle(color: Colors.white)),
          ],
        ),
        content: Text("$title\n\n$body", style: const TextStyle(color: Colors.white)),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("ROZUMIEM"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text("GuardianDrive Odbiornik"),
          centerTitle: true,
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.security), text: "STATUS"),
              Tab(icon: Icon(Icons.list_alt), text: "HISTORIA"),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildStatusTab(),
            _buildLogsTab(),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusTab() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(30),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _status.contains("Gotowy") ? Colors.blue.withOpacity(0.1) : Colors.orange.withOpacity(0.1),
            ),
            child: Icon(
              _status.contains("Gotowy") ? Icons.shield_rounded : Icons.shield_outlined,
              size: 100,
              color: _status.contains("Gotowy") ? Colors.blueAccent : Colors.orangeAccent,
            ),
          ),
          const SizedBox(height: 30),
          Text(_status, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 15),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              "Połączono z Czujnikiem. Otrzymasz powiadomienie, gdy tylko system wykryje ruch.",
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLogsTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('guardian_logs')
          .orderBy('timestamp', descending: true)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text("Błąd bazy"));
        if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());

        final logs = snapshot.data!.docs;
        if (logs.isEmpty) return const Center(child: Text("Brak zdarzeń"));

        return ListView.builder(
          itemCount: logs.length,
          itemBuilder: (context, index) {
            var log = logs[index].data() as Map<String, dynamic>;
            bool isAlarm = log['type']?.toString().contains("ALARM") ?? false;
            String locationText = log['location'] ?? "Brak GPS";

            return Card(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: isAlarm ? Colors.red.withOpacity(0.15) : Colors.grey[900],
              child: ListTile(
                onTap: () {
                  if (locationText != "Brak GPS" && !locationText.contains("Szukanie")) {
                    _openMap(locationText);
                  }
                },
                leading: Icon(
                  isAlarm ? Icons.warning_rounded : Icons.info_outline,
                  color: isAlarm ? Colors.redAccent : Colors.blueAccent,
                ),
                title: Text(
                  log['type'] ?? "Zdarzenie",
                  style: TextStyle(fontWeight: FontWeight.bold, color: isAlarm ? Colors.redAccent : Colors.white),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("${log['value'] ?? ''}"),
                    const SizedBox(height: 4),
                    Text(
                      "📍 $locationText",
                      style: TextStyle(
                          fontSize: 11,
                          color: (locationText != "Brak GPS") ? Colors.blueAccent : Colors.grey,
                          decoration: (locationText != "Brak GPS") ? TextDecoration.underline : null
                      ),
                    ),
                  ],
                ),
                trailing: Text(
                  log['exact_time'] ?? "--:--",
                  style: const TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ),
            );
          },
        );
      },
    );
  }
}