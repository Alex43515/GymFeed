import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

Future initFirebase() async {
  if (kIsWeb) {
    // The website works without Firebase, whose scripts come from Google. It
    // must open even when they are slow or blocked.
    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(
            apiKey: "AIzaSyDda3SdKa-AQaqscTdDUdWpc0LifQRMamg",
            authDomain: "gym-feed-official-27tdk3.firebaseapp.com",
            projectId: "gym-feed-official-27tdk3",
            storageBucket: "gym-feed-official-27tdk3.appspot.com",
            messagingSenderId: "756667012146",
            appId: "1:756667012146:web:2c927c6e8f9273207ad82b"),
      ).timeout(const Duration(seconds: 4));
    } catch (error) {
      debugPrint('Firebase did not start: $error');
    }
  } else {
    await Firebase.initializeApp();
  }
}
