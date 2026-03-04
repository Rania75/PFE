import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:http/http.dart' as http;


FirebaseMessaging messaging = FirebaseMessaging.instance;

FlutterLocalNotificationsPlugin fltNotification= FlutterLocalNotificationsPlugin();

Future<void> initializeNotifications() async {

  NotificationSettings settings = await messaging.requestPermission(
    alert: true,
    announcement: false,
    badge: true,
    carPlay: false,
    criticalAlert: false,
    provisional: false,
    sound: true,
  );

  print('User granted permission: ${settings.authorizationStatus}');
  print(await messaging.getToken());

  initMessaging();
  //await messaging.subscribeToTopic('notify');
}

void initMessaging() {
  // Android
  const AndroidInitializationSettings androiInit =
  AndroidInitializationSettings('@mipmap/ic_launcher');

  // iOS
  const DarwinInitializationSettings iosInit = DarwinInitializationSettings();

  const InitializationSettings initSetting = InitializationSettings(
    android: androiInit,
    iOS: iosInit,
  );
  fltNotification = FlutterLocalNotificationsPlugin();
  fltNotification.initialize(initSetting);

  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    print("message reçu : ${message.messageId}");
    showNotification(
      message.notification?.title ?? 'Alerte',
      message.notification?.body ?? '',
    );
  });
}

void showNotification(String title, String body) async {
  const AndroidNotificationDetails androidDetails = AndroidNotificationDetails(
    'alzhecare_channel',   // channel id
    'AlzheCare Alerts',    // channel name
    channelDescription: 'Notifications urgence AlzheCare',
    importance: Importance.max,
    priority: Priority.high,
  );

  const DarwinNotificationDetails iosDetails = DarwinNotificationDetails();

  const NotificationDetails generalNotificationDetails = NotificationDetails(
    android: androidDetails,
    iOS: iosDetails,
  );

  await fltNotification.show(0, title, body, generalNotificationDetails,
      payload: 'Notification');
}

void notificationPermission() async {
  await messaging.requestPermission(
    alert: true,
    announcement: false,
    badge: true,
    carPlay: false,
    criticalAlert: false,
    provisional: false,
    sound: true,
  );
}

Future<void> setFCMToken(String uid) async {
  String? token = await messaging.getToken();
  if (token != null) {
    await FirebaseFirestore.instance
        .collection('FCMToken')
        .doc(uid)
        .set({'token': token});
  }
}

class Notifications {
  // ⚠️ Remplacez par votre clé serveur FCM depuis Firebase Console
  static const String _serverKey = 'VOTRE_CLE_SERVEUR_FCM';

  Future<bool> callOnFcmApiSendPushNotifications(
      List<String> userTokens,
      String sendBy,
      String message,
      ) async {
    const postUrl = 'https://fcm.googleapis.com/fcm/send';

    final data = {
      "registration_ids": userTokens,
      "collapse_key": "type_a",
      "notification": {
        "title": sendBy,
        "body": message,
      }
    };

    final headers = {
      'content-type': 'application/json',
      'Authorization': 'key=$_serverKey',
    };

    final response = await http.post(
      Uri.parse(postUrl),
      body: json.encode(data),
      encoding: Encoding.getByName('utf-8'),
      headers: headers,
    );

    if (response.statusCode == 200) {
      print('FCM push envoyé avec succès');
      return true;
    } else {
      print('Erreur FCM: ${response.statusCode}');
      return false;
    }
  }
}

Future<void> sendAlert(String? name, String message) async {
  final String? uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return;

  try {
    // Récupérer l'uid du proche lié au patient
    final doc = await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .get();

    final String? caregiverId = doc.data()?['linkedCaregiverId'];

    if (caregiverId != null) {
      // Écrire l'alerte dans Firestore → le proche la reçoit en temps réel
      await FirebaseFirestore.instance
          .collection('users')
          .doc(caregiverId)
          .collection('alerts')
          .add({
        'type': 'ACCIDENT',
        'patientName': name ?? 'Patient',
        'message': message,
        'timestamp': FieldValue.serverTimestamp(),
        'status': 'urgent',
        'read': false,
      });
    }
  } catch (e) {
    print('Erreur sendAlert: $e');
  }
}


