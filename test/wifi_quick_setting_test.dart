// ignore_for_file: depend_on_referenced_packages, implementation_imports

import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jappeos_desktop/src/desktop_menu_manager/menus/quick_settings_menu/quick_settings/wifi_quick_setting.dart';
import 'package:jappeos_services/jappeos_services.dart';
import 'package:provider/provider.dart';
import 'package:shadcn_flutter/shadcn_flutter.dart';

WifiAccessPoint ap(String path,
        {String security = 'wpa2', String ssid = 'Home'}) =>
    WifiAccessPoint(
      path: DBusObjectPath('/$path'),
      ssid: ssid,
      security: security,
      connected: false,
      frequency: 2400,
      strength: 70,
    );

class _Wifi extends ChangeNotifier implements NetworkManagerService {
  final attempts = <(String, String)>[];
  var result = Completer<void>();
  bool saved = false;

  @override
  List<NetworkWifiDevice> wifiDevices = [];

  void scan(List<WifiAccessPoint> aps) {
    wifiDevices = [
      NetworkWifiDevice(
        path: DBusObjectPath('/wifi'),
        id: 'wifi',
        type: NetworkDeviceType.wifi,
        state: NetworkDeviceState.disconnected,
        hwAddress: '',
        managed: true,
        accessPoints: aps,
      ),
    ];
    notifyListeners();
  }

  @override
  Future<void> scanWifi(NetworkDevice device) async {}

  @override
  Future<void> connectWifi(NetworkDevice device, WifiAccessPoint ap,
      [String secret = '']) async {
    attempts.add((ap.path.value, secret));
    if (!saved && secret.isEmpty && ap.security == 'wpa2') {
      throw WifiAuthException();
    }
    await result.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _showWifi(WidgetTester tester, _Wifi wifi) async {
  await tester.pumpWidget(ChangeNotifierProvider<NetworkManagerService>.value(
    value: wifi,
    child: ShadcnApp(
        home: Builder(builder: const WifiQuickSetting().buildDetails)),
  ));
  await tester.pump();
  await tester.tap(find.text('Home'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets(
      'password survives missing AP, path replacement and failed authentication',
      (tester) async {
    final wifi = _Wifi()..scan([ap('old')]);
    await _showWifi(tester, wifi);
    await tester.enterText(find.byType(EditableText), 'password1');
    wifi.scan([]);
    await tester.pump();
    expect(find.textContaining('out of range'), findsOneWidget);
    expect(tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNull);
    wifi.scan([ap('new'), ap('other', ssid: 'home').copyWith(strength: 99)]);
    await tester.pump();
    expect(find.text('home'), findsOneWidget);
    expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'password1');
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(wifi.attempts, [('/old', ''), ('/new', 'password1')]);
    wifi.result.completeError(WifiAuthException());
    await tester.pump();
    expect(find.textContaining('Authentication failed'), findsOneWidget);
    expect(find.byType(EditableText), findsOneWidget);
  });

  testWidgets(
      'an open network reports the real failure without a password prompt',
      (tester) async {
    final wifi = _Wifi()..scan([ap('open', security: 'open')]);
    await _showWifi(tester, wifi);
    wifi.result
        .completeError(WifiConnectException('Could not obtain an IP address.'));
    await tester.pump();
    expect(find.textContaining('IP address'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets(
      'a failed saved network accepts a corrected password and clears the editor on success',
      (tester) async {
    final wifi = _Wifi()
      ..saved = true
      ..scan([ap('saved')]);
    await _showWifi(tester, wifi);
    wifi.result.completeError(WifiConnectException('Connection timed out'));
    await tester.pump();
    expect(find.text('Connection timed out'), findsOneWidget);
    await tester.tap(find.text('Enter password'));
    await tester.pump();
    wifi.result = Completer<void>();
    await tester.enterText(find.byType(EditableText), 'corrected');
    await tester.pump();
    await tester.tap(find.text('Connect'));
    await tester.pump();
    expect(wifi.attempts.last, ('/saved', 'corrected'));
    wifi.result.complete();
    await tester.pump();
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('Connection timed out'), findsNothing);
  });
}
