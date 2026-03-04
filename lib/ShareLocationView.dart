import 'dart:async';
import 'dart:collection';
import 'dart:developer';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'dart:math' as math;

import 'package:syncfusion_flutter_gauges/gauges.dart';
import 'notification.dart';

Color backColor = Colors.white;
double speedThreshold = 80;
Queue speedQ = Queue();
Queue timeQ = Queue();

class ShareLocationView extends StatefulWidget {
  final String passKey;

  const ShareLocationView({Key? key, required this.passKey}) : super(key: key);

  @override
  _ShareLocationViewState createState() => _ShareLocationViewState();
}

class _ShareLocationViewState extends State<ShareLocationView> {
  // ✅ Un seul AudioPlayer réutilisable
  final AudioPlayer _audioPlayer = AudioPlayer();
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  List<double> _gyroValues = [0, 0, 0];
  double acc = 0;
  double speed = 0;
  StreamSubscription<Position>? _positionStream;
  StreamSubscription<GyroscopeEvent>? _gyroSubscription;

  @override
  void initState() {
    super.initState();

    // ✅ Sauvegarder la subscription du gyroscope
    _gyroSubscription = gyroscopeEventStream().listen((GyroscopeEvent event) {
      if (mounted) {
        setState(() {
          _gyroValues = [event.x, event.y, event.z];
          acc = math.sqrt(
            math.pow(_gyroValues[0], 2) +
                math.pow(_gyroValues[1], 2) +
                math.pow(_gyroValues[2], 2),
          );
        });
      }
    });

    locationSettings();
  }

  @override
  void dispose() {
    _positionStream?.cancel();
    _gyroSubscription?.cancel();  // ✅ Annuler gyroscope
    _audioPlayer.dispose();       // ✅ Libérer le player
    super.dispose();
  }

  // ✅ Méthode centralisée pour jouer le son
  Future<void> _playAlertSound() async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource('sounds/beep.mp3'));
    } catch (e) {
      print('Erreur son: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Partage de localisation'),
      ),
      body: SafeArea(
        child: Container(
          color: backColor,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  height: 300,
                  child: SfRadialGauge(
                    title: const GaugeTitle(
                      text: 'Vitesse (km/h)',
                      textStyle: TextStyle(
                        fontSize: 10.0,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    axes: <RadialAxis>[
                      RadialAxis(
                        minimum: 0,
                        maximum: 150,
                        ranges: <GaugeRange>[
                          GaugeRange(
                            startValue: 0,
                            endValue: 50,
                            color: Colors.green,
                            startWidth: 10,
                            endWidth: 10,
                          ),
                          GaugeRange(
                            startValue: 50,
                            endValue: 100,
                            color: Colors.orange,
                            startWidth: 10,
                            endWidth: 10,
                          ),
                          GaugeRange(
                            startValue: 100,
                            endValue: 150,
                            color: Colors.red,
                            startWidth: 10,
                            endWidth: 10,
                          ),
                        ],
                        pointers: <GaugePointer>[
                          NeedlePointer(
                            value: speed,
                            enableAnimation: true,
                          ),
                        ],
                        annotations: <GaugeAnnotation>[
                          GaugeAnnotation(
                            widget: Text(
                              speed.toInt().toString(),
                              style: const TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            angle: 90,
                            positionFactor: 0.5,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(bottom: 50.0),
                  child: Text('Restez sur cette page pour continuer le partage'),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 50.0),
                  child: Text('Partagez votre clé pour que vos proches vous suivent'),
                ),
                _buildShareButton(widget.passKey, () {
                  Share.share(
                    'Suivez ma localisation ! Ma clé : ${widget.passKey}',
                  );
                  log("pressed");
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void locationSettings() async {
    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) return;

    LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) return;
    }

    const LocationSettings settings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 5,
    );

    _positionStream = Geolocator.getPositionStream(
      locationSettings: settings,
    ).listen((Position event) async {
      if (mounted) {
        double speedKmh = (event.speed * 3.6).clamp(0, double.infinity);

        queueManage(
          speedKmh,
          event.timestamp.millisecondsSinceEpoch.toDouble(),
          acc,
          event,
        );

        if (speedKmh > speedThreshold) {
          _updateValue(
            event.latitude.toString(),
            event.longitude.toString(),
            false,
            speedKmh.toString(),
          );
          sendAlert(
            FirebaseAuth.instance.currentUser?.displayName,
            'Vitesse : ${speedKmh.toInt()} km/h',
          );
          await _playAlertSound(); // ✅ Son d'alerte vitesse
          setState(() {
            speed = speedKmh;
            backColor = Colors.red;
          });
        } else {
          _updateValue(
            event.latitude.toString(),
            event.longitude.toString(),
            true,
            speedKmh.toString(),
          );
          setState(() {
            speed = speedKmh;
            backColor = Colors.white;
          });
        }
      }
    });
  }

  Future<void> _updateValue(String lat, String long, bool isSafe, String speed) async {
    await _firestore
        .collection('userLocation')
        .doc(widget.passKey)
        .set({
      "lat": lat,
      "long": long,
      "isSafe": isSafe,
      "speed": speed,
      "timestamp": FieldValue.serverTimestamp(),
    });
  }

  void queueManage(double speed, double time, double acc, Position event) {
    if (!timeQ.contains(time)) {
      timeQ.addLast(time);
      speedQ.addLast(speed);
    }
    if (speedQ.length > 2) {
      speedQ.removeFirst();
      timeQ.removeFirst();

      double timeDiff =
          ((timeQ.last as double) - (timeQ.first as double)) / 1000;
      if (timeDiff == 0) return;

      double impact =
          ((speedQ.last as double) - (speedQ.first as double)) / timeDiff;
      int multiplier = resultantToMultiplier(acc);

      if (!checkIsSafe(impact, multiplier)) {
        Color color;
        String severity;

        if (multiplier == 2) {
          severity = 'Léger';
          color = Colors.yellow;
        } else if (multiplier == 3) {
          severity = 'Sévère';
          color = Colors.blue;
        } else {
          severity = 'Extrême';
          color = Colors.red;
        }

        setState(() => backColor = color);
        _playAlertSound(); // ✅ Son aussi lors d'un accident détecté

        sendAlert(
          'Alerte Accident ! $severity',
          'Vitesse : ${event.speed.toInt()} | Impact : ${(impact * multiplier).toStringAsFixed(2)}',
        );

        _updateValue(
          event.latitude.toString(),
          event.longitude.toString(),
          false,
          event.speed.toString(),
        );
      }
    }
  }

  Widget _buildShareButton(String text, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 30),
        margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 30),
        color: Colors.blue,
        child: Text(
          text,
          style: const TextStyle(fontSize: 20, color: Colors.white),
        ),
      ),
    );
  }
}

// --- Fonctions utilitaires ---
int resultantToMultiplier(double resultant) {
  double abs = resultant.abs();
  if (abs < 9) return 1;
  if (abs < 10) return 2;
  if (abs < 20) return 3;
  return 4;
}

bool checkIsSafe(double speedChange, int multiplier) {
  double temp = (speedChange * multiplier).abs();
  return temp < 10;
}

class AccidentEvent {
  double speed;
  double time;
  double latitude;
  double longitude;

  AccidentEvent({
    required this.speed,
    required this.time,
    required this.latitude,
    required this.longitude,
  });
}
