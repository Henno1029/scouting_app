import 'package:firebase_core/firebase_core.dart';

/// Connection settings for the troop's Firebase project, troop-manager-welle.
/// These are meant to be public: every visitor's browser needs them. The
/// troop's data is protected by the security rules in firestore.rules.
class DefaultFirebaseOptions {
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCLwActjpaqFJW5BR3W5mLZuSKVKWKV6Qg',
    appId: '1:435047719856:web:308e2c9abd1a95d3c4ac75',
    messagingSenderId: '435047719856',
    projectId: 'troop-manager-welle',
    authDomain: 'troop-manager-welle.firebaseapp.com',
    storageBucket: 'troop-manager-welle.firebasestorage.app',
  );
}
