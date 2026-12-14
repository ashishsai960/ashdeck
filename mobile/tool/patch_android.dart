// Adds the Android permissions AshDeck needs. Run once after `flutter create .`:
//   dart run tool/patch_android.dart
import 'dart:io';

void main() {
  final f = File('android/app/src/main/AndroidManifest.xml');
  if (!f.existsSync()) {
    stderr.writeln('AndroidManifest.xml not found. Run "flutter create ." in this folder first.');
    exit(1);
  }
  var xml = f.readAsStringSync();

  const perms = '''
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.CAMERA" />''';
  if (!xml.contains('android.permission.INTERNET')) {
    final i = xml.indexOf('>', xml.indexOf('<manifest')) + 1;
    xml = xml.substring(0, i) + '\n' + perms + xml.substring(i);
  }

  // Phone talks to the computer with ws:// on the local network, so allow cleartext.
  if (!xml.contains('usesCleartextTraffic')) {
    xml = xml.replaceFirst('<application', '<application\n        android:usesCleartextTraffic="true"');
  }
  xml = xml.replaceFirst(RegExp(r'android:label="[^"]*"'), 'android:label="AshDeck"');

  f.writeAsStringSync(xml);
  stdout.writeln('AndroidManifest.xml updated (INTERNET, CAMERA, cleartext, label).');
}
