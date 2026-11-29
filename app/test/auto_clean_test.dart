import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iq2020_mobile/api/esphome_client.dart';
import 'package:iq2020_mobile/api/messages.dart';
import 'package:iq2020_mobile/api/protobuf.dart';
import 'package:iq2020_mobile/api/web_client_protocol.dart';
import 'package:iq2020_mobile/device_store.dart';
import 'package:iq2020_mobile/ui/spa_screen.dart';

class _FakeEspHomeClient extends EspHomeClient {
  final List<(int key, bool on)> switchCalls = [];
  final List<(int key, double value)> numberCalls = [];

  _FakeEspHomeClient() : super(host: '127.0.0.1') {
    status = ConnectionStatus.connected;
  }

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> setSwitch(int key, bool on) async {
    switchCalls.add((key, on));
    states[key] = EntityState(key: key, boolValue: on);
    notifyListeners();
  }

  @override
  Future<void> setNumber(int key, double value) async {
    numberCalls.add((key, value));
    states[key] = EntityState(key: key, number: value);
    notifyListeners();
  }
}

class _MemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> _mem = {};
  _MemorySecureStorage();

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async =>
      _mem[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      _mem.remove(key);
    } else {
      _mem[key] = value;
    }
  }
}

void _addEntity(EspHomeClient c, EntityInfo info, EntityState state) {
  c.entities[info.key] = info;
  c.states[info.key] = state;
}

_FakeEspHomeClient _buildSpaClient({
  bool autoCleanOn = false,
  double autoCleanMin = 840,
  bool cleanCycleOn = false,
  bool useFallbackId = false,
}) {
  final c = _FakeEspHomeClient();
  _addEntity(
    c,
    EntityInfo(
      kind: EntityKind.climate,
      key: 1,
      objectId: 'temperature',
      name: 'Temperature',
      minValue: 26.111,
      maxValue: 40.0,
      step: 0.5,
      climateModes: const [0, 3],
    ),
    const EntityState(key: 1, currentTemperature: 38.5, targetTemperature: 39.0, climateMode: 3),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.sensor, key: 2, objectId: 'current_temperature', name: 'Current Temperature', unit: '°F'),
    const EntityState(key: 2, number: 101.0),
  );
  _addEntity(
    c,
    EntityInfo(
      kind: EntityKind.number,
      key: 3,
      objectId: 'heat_up_temperature',
      name: 'Heat Up Temperature',
      unit: '°F',
      minValue: 79,
      maxValue: 104,
      step: 1,
      category: EntityCategory.config,
    ),
    const EntityState(key: 3, number: 102),
  );
  _addEntity(
    c,
    EntityInfo(
      kind: EntityKind.number,
      key: 4,
      objectId: 'vacation_temperature',
      name: 'Vacation Temperature',
      unit: '°F',
      minValue: 79,
      maxValue: 104,
      step: 1,
      category: EntityCategory.config,
    ),
    const EntityState(key: 4, number: 85),
  );
  _addEntity(
    c,
    EntityInfo(
      kind: EntityKind.switch_,
      key: 10,
      objectId: useFallbackId ? 'auto_clean_enabled' : 'auto_clean',
      name: 'Auto Clean',
      category: EntityCategory.config,
    ),
    EntityState(key: 10, boolValue: autoCleanOn),
  );
  _addEntity(
    c,
    EntityInfo(
      kind: EntityKind.number,
      key: 11,
      objectId: 'auto_clean_time',
      name: 'Auto Clean Time',
      minValue: 0,
      maxValue: 1439,
      step: 1,
      category: EntityCategory.config,
    ),
    EntityState(key: 11, number: autoCleanMin),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.switch_, key: 12, objectId: 'clean_cycle', name: 'Clean Cycle'),
    EntityState(key: 12, boolValue: cleanCycleOn),
  );
  _addEntity(
    c,
    EntityInfo(
      kind: EntityKind.select,
      key: 13,
      objectId: 'light_color',
      name: 'Light Color',
      options: const ['Blue', 'Cyan'],
    ),
    const EntityState(key: 13, text: 'Blue'),
  );
  _addEntity(
    c,
    EntityInfo(
      kind: EntityKind.sensor,
      key: 14,
      objectId: 'esp_wifi_signal_db',
      name: 'ESP WiFi Signal dB',
      unit: 'dBm',
      category: EntityCategory.diagnostic,
    ),
    const EntityState(key: 14, number: -58),
  );
  return c;
}

Widget _wrapApp(Widget child, {bool alwaysUse24HourFormat = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(alwaysUse24HourFormat: alwaysUse24HourFormat),
        child: child,
      ),
    );

void main() {
  group('Auto Clean time formatting & TimeOfDay helpers', () {
    test('formats 0..1439 boundaries in 12-hour AM/PM and round-trips TimeOfDay', () {
      expect(formatAutoCleanTime(0), '12:00 AM');
      expect(formatAutoCleanTime(1), '12:01 AM');
      expect(formatAutoCleanTime(59), '12:59 AM');
      expect(formatAutoCleanTime(60), '1:00 AM');
      expect(formatAutoCleanTime(575), '9:35 AM');
      expect(formatAutoCleanTime(720), '12:00 PM');
      expect(formatAutoCleanTime(725), '12:05 PM');
      expect(formatAutoCleanTime(840), '2:00 PM');
      expect(formatAutoCleanTime(855), '2:15 PM');
      expect(formatAutoCleanTime(1439), '11:59 PM');

      expect(clampAutoCleanMinutes(double.nan), 840);
      expect(clampAutoCleanMinutes(double.infinity), 840);
      expect(clampAutoCleanMinutes(double.negativeInfinity), 840);
      expect(clampAutoCleanMinutes(-10), 0);
      expect(clampAutoCleanMinutes(2000), 1439);

      for (final m in [0, 1, 59, 60, 575, 720, 840, 877, 1439]) {
        final tod = autoCleanMinutesToTimeOfDay(m);
        expect(timeOfDayToAutoCleanMinutes(tod), m);
      }
    });
  });

  group('SpaEntityGroups Auto Clean matching and exclusions', () {
    test('extracts native protobuf Auto Clean entities and excludes from switches, numbers, and config', () {
      final client = EspHomeClient(host: 'test');

      final autoCleanSw = EntityInfo.fromList(
        MsgId.listSwitch,
        (ProtoWriter()
              ..fixed32(2, 100)
              ..string(3, 'Auto Clean')
              ..uint(8, 1))
            .toBytes(),
      )!;
      final autoCleanTime = EntityInfo.fromList(
        MsgId.listNumber,
        (ProtoWriter()
              ..fixed32(2, 101)
              ..string(3, 'Auto Clean Time')
              ..float32(6, 0)
              ..float32(7, 1439)
              ..float32(8, 1)
              ..uint(10, 1))
            .toBytes(),
      )!;
      final cleanCycleSw = EntityInfo.fromList(
        MsgId.listSwitch,
        (ProtoWriter()
              ..fixed32(2, 102)
              ..string(3, 'Clean Cycle')
              ..uint(8, 0))
            .toBytes(),
      )!;
      final wifiDiag = EntityInfo.fromList(
        MsgId.listSensor,
        (ProtoWriter()
              ..fixed32(2, 103)
              ..string(3, 'ESP WiFi Signal dB')
              ..uint(13, 2))
            .toBytes(),
      )!;
      final otherNum = EntityInfo.fromList(
        MsgId.listNumber,
        (ProtoWriter()
              ..fixed32(2, 104)
              ..string(3, 'Audio Volume')
              ..float32(6, 0)
              ..float32(7, 10)
              ..float32(8, 1)
              ..uint(10, 0))
            .toBytes(),
      )!;

      for (final e in [autoCleanSw, autoCleanTime, cleanCycleSw, wifiDiag, otherNum]) {
        client.entities[e.key] = e;
      }

      expect(autoCleanSw.objectId, 'auto_clean');
      expect(autoCleanSw.category, EntityCategory.config);
      expect(autoCleanTime.objectId, 'auto_clean_time');
      expect(autoCleanTime.category, EntityCategory.config);

      final g = SpaEntityGroups(client);
      expect(g.autoCleanSwitch, autoCleanSw);
      expect(g.autoCleanTimeNumber, autoCleanTime);
      expect(g.switches.map((e) => e.objectId), ['clean_cycle']);
      expect(g.numbers.map((e) => e.objectId), ['audio_volume']);
      expect(g.config.map((e) => e.objectId), ['esp_wifi_signal_db']);
      expect(g.config, isNot(contains(autoCleanSw)));
      expect(g.config, isNot(contains(autoCleanTime)));
    });

    test('extracts web protocol Auto Clean entities and excludes from switches, numbers, and config', () {
      final client = EspHomeClient(host: 'test');
      final rawEvents = <Map<String, dynamic>>[
        {
          'id': 'switch/Auto Clean',
          'domain': 'switch',
          'name': 'Auto Clean',
          'entity_category': 1,
          'value': true,
          'state': 'ON',
        },
        {
          'id': 'number/Auto Clean Time',
          'domain': 'number',
          'name': 'Auto Clean Time',
          'entity_category': 'config',
          'min_value': '0',
          'max_value': '1439',
          'step': '1',
          'value': '840',
        },
        {
          'id': 'switch/Clean Cycle',
          'domain': 'switch',
          'name': 'Clean Cycle',
          'entity_category': 0,
          'value': false,
          'state': 'OFF',
        },
        {
          'id': 'sensor/ESP Free Heap',
          'domain': 'sensor',
          'name': 'ESP Free Heap',
          'entity_category': 2,
          'value': 120,
        },
      ];

      for (final raw in rawEvents) {
        final parsed = parseWebStateEvent(raw)!;
        client.entities[parsed.$1.key] = parsed.$1;
        client.states[parsed.$1.key] = parsed.$2;
      }

      final g = SpaEntityGroups(client);
      expect(g.autoCleanSwitch?.objectId, 'auto_clean');
      expect(g.autoCleanTimeNumber?.objectId, 'auto_clean_time');
      expect(g.switches.map((e) => e.objectId), ['clean_cycle']);
      expect(g.numbers, isEmpty);
      expect(g.config.map((e) => e.objectId), ['esp_free_heap']);
    });

    test('excludes auto_clean_enabled fallback even if entity_category is none', () {
      final client = _buildSpaClient(useFallbackId: true);
      client.entities[10] = EntityInfo(
        kind: EntityKind.switch_,
        key: 10,
        objectId: 'auto_clean_enabled',
        name: 'Auto Clean',
        category: EntityCategory.none,
      );
      final g = SpaEntityGroups(client);
      expect(g.autoCleanSwitch?.key, 10);
      expect(g.switches.where((e) => e.key == 10), isEmpty);
      expect(g.config.where((e) => e.key == 10), isEmpty);
    });
  });

  group('SpaScreen Auto Clean widget behavior', () {
    testWidgets('Settings -> General places Auto Clean below Temperature presets and excludes from Device & diagnostics',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = _buildSpaClient(autoCleanOn: false, autoCleanMin: 840);
      final store = DeviceStore(storage: _MemorySecureStorage());
      const device = SavedDevice(id: 'hotspring', name: 'Hot Tub', host: '127.0.0.1');

      await tester.pumpWidget(_wrapApp(
        SpaScreen(device: device, store: store, clientFactory: (_) => client),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      final tempPresetsTop = tester.getTopLeft(find.text('TEMPERATURE PRESETS')).dy;
      final autoCleanSectionTop = tester.getTopLeft(find.text('AUTO CLEAN')).dy;
      final adjustmentsTop = tester.getTopLeft(find.text('ADJUSTMENTS')).dy;

      expect(autoCleanSectionTop, greaterThan(tempPresetsTop));
      expect(autoCleanSectionTop, lessThan(adjustmentsTop));
      expect(find.text('Auto Clean'), findsOneWidget);
      expect(find.text('Scheduled time'), findsOneWidget);
      expect(find.text('2:00 PM'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Device & diagnostics'));
      await tester.pumpAndSettle();

      expect(find.text('ESP WiFi Signal dB'), findsOneWidget);
      expect(find.text('Auto Clean Time'), findsNothing);
    });

    testWidgets('Auto Clean switch toggles and showTimePicker selects arbitrary minute in 12-hour AM/PM',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = _buildSpaClient(autoCleanOn: false, autoCleanMin: 840);
      final store = DeviceStore(storage: _MemorySecureStorage());
      const device = SavedDevice(id: 'hotspring', name: 'Hot Tub', host: '127.0.0.1');

      await tester.pumpWidget(_wrapApp(
        SpaScreen(device: device, store: store, clientFactory: (_) => client),
        alwaysUse24HourFormat: true,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      // Toggle Auto Clean switch on.
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(client.switchCalls, [(10, true)]);
      expect(find.text('Daily at 2:00 PM'), findsOneWidget);

      // Open showTimePicker; verify 12-hour AM/PM picker is enforced even under 24h MediaQuery.
      await tester.tap(find.text('Scheduled time'));
      await tester.pumpAndSettle();
      expect(find.text('AM'), findsOneWidget);
      expect(find.text('PM'), findsOneWidget);

      // Switch to keyboard input mode and enter an arbitrary non-5-minute time (9:37 AM = 577).
      await tester.tap(find.byIcon(Icons.keyboard_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AM'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.at(0), '9');
      await tester.enterText(fields.at(1), '37');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(client.numberCalls, [(11, 577.0)]);
      expect(find.text('9:37 AM'), findsOneWidget);
      expect(find.text('Daily at 9:37 AM'), findsOneWidget);
    });

    testWidgets('Comfort tab Clean Cycle tile displays scheduled time only when Auto Clean is enabled',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = _buildSpaClient(autoCleanOn: true, autoCleanMin: 840, cleanCycleOn: false);
      final store = DeviceStore(storage: _MemorySecureStorage());
      const device = SavedDevice(id: 'hotspring', name: 'Hot Tub', host: '127.0.0.1');

      await tester.pumpWidget(_wrapApp(
        SpaScreen(device: device, store: store, clientFactory: (_) => client),
      ));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Clean Cycle'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Clean Cycle'), findsOneWidget);
      expect(find.text('Off · Daily 2:00 PM'), findsOneWidget);

      // Clean Cycle turns on -> On · Daily 2:00 PM.
      client.states[12] = const EntityState(key: 12, boolValue: true);
      client.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('On · Daily 2:00 PM'), findsOneWidget);

      // Auto Clean turns off -> plain On / Off without Daily suffix.
      client.states[10] = const EntityState(key: 10, boolValue: false);
      client.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('On'), findsOneWidget);
      expect(find.text('On · Daily 2:00 PM'), findsNothing);

      final cleanCycleCard = find.ancestor(of: find.text('Clean Cycle'), matching: find.byType(Card));
      client.states[12] = const EntityState(key: 12, boolValue: false);
      client.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.descendant(of: cleanCycleCard, matching: find.text('Off')), findsOneWidget);
      expect(find.text('Off · Daily 2:00 PM'), findsNothing);
    });

    testWidgets('non-finite auto_clean_time values fall back cleanly without throwing',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final bad in [double.nan, double.infinity, double.negativeInfinity]) {
        final client = _buildSpaClient(autoCleanOn: true, autoCleanMin: bad, cleanCycleOn: false);
        final store = DeviceStore(storage: _MemorySecureStorage());
        const device = SavedDevice(id: 'hotspring', name: 'Hot Tub', host: '127.0.0.1');

        await tester.pumpWidget(_wrapApp(
          SpaScreen(key: ValueKey(bad), device: device, store: store, clientFactory: (_) => client),
        ));
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(find.text('Clean Cycle'), 300, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        final cleanCycleCard = find.ancestor(of: find.text('Clean Cycle'), matching: find.byType(Card));
        expect(find.descendant(of: cleanCycleCard, matching: find.text('Off')), findsOneWidget);

        await tester.tap(find.text('Settings'));
        await tester.pumpAndSettle();
        expect(find.text('Run Clean Cycle daily'), findsOneWidget);
        expect(find.text('—'), findsOneWidget);
      }
    });
  });
}
