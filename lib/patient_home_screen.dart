import 'dart:async';
import 'dart:math' as math;
import 'dart:collection';

import 'package:alzhecare/lost_patient_screen.dart';
import 'package:alzhecare/reminders_screen.dart';
import 'package:alzhecare/profile_screen.dart';
import 'package:alzhecare/find_home_screen.dart';
import 'package:alzhecare/sign_in_screen.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:audioplayers/audioplayers.dart';

import 'smart_recognition_screen.dart';
import 'geofencing_service.dart';
import 'user_session_manager.dart';
import 'notification.dart'; // sendAlert()

class PatientHomeScreen extends StatefulWidget {
  const PatientHomeScreen({super.key});

  @override
  State<PatientHomeScreen> createState() => _PatientHomeScreenState();
}

class _PatientHomeScreenState extends State<PatientHomeScreen> {

  String patientName = "Patient";
  bool isLoading = true;

  // --- Détection d'accident (invisible pour le patient) ---
  final AudioPlayer _audioPlayer = AudioPlayer();
  StreamSubscription<Position>? _positionStream;
  StreamSubscription<GyroscopeEvent>? _gyroSubscription;
  final Queue _speedQ = Queue();
  final Queue _timeQ = Queue();
  double _acc = 0;
  static const double _speedThreshold = 80.0; // km/h

  @override
  void initState() {
    super.initState();
    _loadUserData();
    _startGeofencing();
    _startAccidentDetection(); // ✅ Démarre automatiquement
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _gyroSubscription?.cancel();
    _audioPlayer.dispose();
    super.dispose();
  }

  // ========== DÉTECTION D'ACCIDENT ==========

  void _startAccidentDetection() {
    // 1. Gyroscope — mesure les chocs
    _gyroSubscription = gyroscopeEventStream().listen((GyroscopeEvent event) {
      _acc = math.sqrt(
        math.pow(event.x, 2) +
            math.pow(event.y, 2) +
            math.pow(event.z, 2),
      );
    });

    // 2. GPS — mesure la vitesse
    _startGPS();
  }

  Future<void> _startGPS() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }

    _positionStream = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen((Position pos) async {
      double speedKmh = (pos.speed * 3.6).clamp(0, double.infinity);
      double time = pos.timestamp.millisecondsSinceEpoch.toDouble();

      // Sauvegarder position dans Firestore
      _saveLocationToFirestore(pos, speedKmh);

      // Vérifier vitesse excessive
      if (speedKmh > _speedThreshold) {
        await _triggerAlert(
          'Vitesse excessive',
          'Vitesse : ${speedKmh.toInt()} km/h',
          pos,
        );
      }

      // Vérifier accident par changement brusque de vitesse
      _checkAccident(speedKmh, time, pos);
    });
  }

  void _checkAccident(double speed, double time, Position pos) {
    if (!_timeQ.contains(time)) {
      _timeQ.addLast(time);
      _speedQ.addLast(speed);
    }

    if (_speedQ.length > 2) {
      _speedQ.removeFirst();
      _timeQ.removeFirst();

      double timeDiff = ((_timeQ.last as double) - (_timeQ.first as double)) / 1000;
      if (timeDiff == 0) return;

      double impact = ((_speedQ.last as double) - (_speedQ.first as double)) / timeDiff;
      int multiplier = _getMultiplier(_acc);

      if (!_isSafe(impact, multiplier)) {
        String severity;
        if (multiplier == 2) severity = 'Léger';
        else if (multiplier == 3) severity = 'Sévère';
        else severity = 'Extrême';

        _triggerAlert(
          'Alerte Accident ! $severity',
          'Vitesse : ${pos.speed.toInt()} | Impact : ${(impact * multiplier).toStringAsFixed(2)}',
          pos,
        );
      }
    }
  }

  Future<void> _triggerAlert(String title, String message, Position pos) async {
    // 1. Son d'alerte
    try {
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource('sounds/beep.mp3'));
    } catch (e) {
      print('Erreur son: $e');
    }

    // 2. Notification FCM aux proches
    await sendAlert(patientName, '$title\n$message');

    // 3. Sauvegarder l'incident dans Firestore
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .collection('alerts')
          .add({
        'type': 'ACCIDENT',
        'title': title,
        'message': message,
        'latitude': pos.latitude,
        'longitude': pos.longitude,
        'timestamp': FieldValue.serverTimestamp(),
        'status': 'urgent',
      });
    }
  }

  Future<void> _saveLocationToFirestore(Position pos, double speedKmh) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await FirebaseFirestore.instance
        .collection('userLocation')
        .doc(user.uid)
        .set({
      'lat': pos.latitude.toString(),
      'long': pos.longitude.toString(),
      'speed': speedKmh.toString(),
      'isSafe': speedKmh <= _speedThreshold,
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  int _getMultiplier(double resultant) {
    double abs = resultant.abs();
    if (abs < 9) return 1;
    if (abs < 10) return 2;
    if (abs < 20) return 3;
    return 4;
  }

  bool _isSafe(double speedChange, int multiplier) {
    return (speedChange * multiplier).abs() < 10;
  }

  // ========== RESTE DU CODE ORIGINAL ==========

  Future<void> _loadUserData() async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      setState(() => isLoading = false);
      return;
    }

    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();

    if (doc.exists && doc.data() != null) {
      setState(() {
        patientName = doc.data()!['name'] ?? "Patient";
        isLoading = false;
      });
    } else {
      setState(() => isLoading = false);
    }
  }

  Future<void> _startGeofencing() async {
    try {
      await GeofencingService.startTracking(intervalMinutes: 10);
      print("[PatientHome] Tracking GPS démarré");
    } catch (e) {
      print("[PatientHome] Erreur démarrage tracking: $e");
    }
  }

  Future<void> _sendSOS() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .collection('alerts')
        .add({
      'type': 'SOS',
      'message': 'Alerte SOS déclenchée',
      'timestamp': FieldValue.serverTimestamp(),
      'status': 'urgent',
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Alerte SOS envoyée"),
          backgroundColor: Color(0xFFFF5F6D),
        ),
      );
    }
  }

  Future<void> _logout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text("Déconnexion"),
        content: const Text("Voulez-vous vraiment vous déconnecter ?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Annuler"),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.push(context, MaterialPageRoute(builder: (_) => SignInScreen()));
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2E5AAC),
            ),
            child: const Text("Déconnexion", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    try {
      await GeofencingService.stopTracking();
      await UserSessionManager.clearSession();
      await FirebaseAuth.instance.signOut();

      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (e) {
      print("[PatientHome] Erreur logout: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFFEAF2FF),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Column(
            children: [
              /// HEADER
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.menu, color: Color(0xFF2E5AAC)),
                    onPressed: () => _showMenu(context),
                  ),
                  const Text(
                    "Accueil",
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF2E5AAC),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.person, color: Color(0xFF2E5AAC)),
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const ProfileScreen()),
                      );
                    },
                  ),
                ],
              ),

              const SizedBox(height: 20),

              Container(
                width: 110,
                height: 110,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF6EC6FF), Color(0xFF4A90E2)],
                  ),
                ),
                child: const Icon(Icons.psychology, size: 50, color: Colors.white),
              ),

              const SizedBox(height: 20),

              const Text(
                "Bonjour,",
                style: TextStyle(fontSize: 18, color: Colors.black54),
              ),

              const SizedBox(height: 5),

              Text(
                patientName,
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF2E5AAC),
                ),
              ),

              const SizedBox(height: 35),

              /// GRID 2x2
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 15,
                mainAxisSpacing: 15,
                childAspectRatio: 1,
                children: [
                  _buildCard(
                    icon: Icons.home,
                    label: "Mon domicile",
                    colors: const [Color(0xFF7FB3FF), Color(0xFF2EC7F0)],
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const FindHomeScreen())),
                  ),
                  _buildCard(
                    icon: Icons.location_on,
                    label: "Je suis perdu",
                    colors: const [Color(0xFFFFB74D), Color(0xFFFF7043)],
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const LostPatientScreen())),
                  ),
                  _buildCard(
                    icon: Icons.notifications,
                    label: "Mes rappels",
                    colors: const [Color(0xFF6EC6FF), Color(0xFF4A90E2)],
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const RemindersScreen())),
                  ),
                  _buildCard(
                    icon: Icons.face,
                    label: "Mes proches",
                    colors: const [Color(0xFF1DBF73), Color(0xFF11998E)],
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => const SmartRecognitionScreen())),
                  ),
                ],
              ),

              const SizedBox(height: 40),

              /// SOS
              GestureDetector(
                onTap: _sendSOS,
                child: Container(
                  width: 130,
                  height: 130,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [Color(0xFFFF5F6D), Color(0xFFFF2E63)],
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0xFFFF5F6D),
                        blurRadius: 20,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Text(
                      "SOS",
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
    );
  }

  void _showMenu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[300],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF6EC6FF), Color(0xFF4A90E2)],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.location_searching, color: Colors.white),
              ),
              title: const Text("Tester la zone de sécurité"),
              subtitle: const Text("Vérifier si je suis dans ma zone"),
              onTap: () async {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Row(
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        ),
                        SizedBox(width: 12),
                        Text("Vérification en cours..."),
                      ],
                    ),
                    duration: Duration(seconds: 2),
                    backgroundColor: Color(0xFF4A90E2),
                  ),
                );

                await Future.delayed(const Duration(seconds: 2));
                await GeofencingService.checkNow();

                if (mounted) {
                  final user = FirebaseAuth.instance.currentUser;
                  if (user != null) {
                    final doc = await FirebaseFirestore.instance
                        .collection('users')
                        .doc(user.uid)
                        .get();

                    final lastPos = doc.data()?['lastPosition'];
                    final homeLocation = doc.data()?['homeLocation'];

                    if (lastPos != null && homeLocation != null) {
                      final distance = Geolocator.distanceBetween(
                        lastPos['latitude'],
                        lastPos['longitude'],
                        homeLocation['latitude'],
                        homeLocation['longitude'],
                      );

                      final radius = doc.data()?['safeZoneRadius'] ?? 300;
                      final isInside = distance <= radius;

                      showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                          title: Row(
                            children: [
                              Icon(
                                isInside ? Icons.check_circle : Icons.warning,
                                color: isInside ? Colors.green : Colors.orange,
                                size: 32,
                              ),
                              const SizedBox(width: 12),
                              Text(
                                isInside ? "Dans la zone" : "Hors zone",
                                style: TextStyle(
                                  color: isInside ? Colors.green : Colors.orange,
                                ),
                              ),
                            ],
                          ),
                          content: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text("Distance: ${distance.toInt()}m",
                                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              Text("Limite: ${radius}m",
                                  style: const TextStyle(fontSize: 16)),
                              const SizedBox(height: 16),
                              Text(
                                isInside
                                    ? "Vous êtes dans votre zone de sécurité."
                                    : "Vous êtes en dehors de votre zone de sécurité.",
                                style: const TextStyle(fontSize: 14, color: Colors.black54),
                              ),
                            ],
                          ),
                          actions: [
                            ElevatedButton(
                              onPressed: () => Navigator.pop(ctx),
                              style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF4A90E2)),
                              child: const Text("OK",
                                  style: TextStyle(color: Colors.white)),
                            ),
                          ],
                        ),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Domicile non configuré"),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                }
              },
            ),
            const Divider(),
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.logout, color: Colors.red),
              ),
              title: const Text("Se déconnecter"),
              onTap: () {
                Navigator.pop(ctx);
                _logout();
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildCard({
    required IconData icon,
    required String label,
    required List<Color> colors,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: colors),
          borderRadius: BorderRadius.circular(25),
          boxShadow: [
            BoxShadow(
              color: colors.last.withOpacity(0.3),
              blurRadius: 10,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 40, color: Colors.white),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
