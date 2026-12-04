import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iq2020_mobile/api/esphome_client.dart';
import 'package:iq2020_mobile/api/messages.dart';
import 'package:iq2020_mobile/device_store.dart';
import 'package:iq2020_mobile/ui/event_history.dart';
import 'package:iq2020_mobile/ui/spa_screen.dart';
import 'package:iq2020_mobile/watch/spa_snapshot.dart';

class _FakeEspHomeClient extends EspHomeClient {
  _FakeEspHomeClient() : super(host: '127.0.0.1') {
    status = ConnectionStatus.connected;
  }

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}
}

class _MemorySecureStorage extends FlutterSecureStorage {
  final Map<String, String> _mem = {};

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
  int saltError = 0,
  bool busConnected = true,
  String? eventsRaw,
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
    EntityInfo(kind: EntityKind.switch_, key: 3, objectId: 'clean_cycle', name: 'Clean Cycle'),
    const EntityState(key: 3, boolValue: false),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.sensor, key: 4, objectId: 'salt_level', name: 'Salt Level'),
    const EntityState(key: 4, number: 50),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.sensor, key: 5, objectId: 'salt_error_code', name: 'Salt Error Code'),
    EntityState(key: 5, number: saltError.toDouble()),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.binarySensor, key: 6, objectId: 'spa_bus_connected', name: 'Spa Bus Connected'),
    EntityState(key: 6, boolValue: busConnected),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.textSensor, key: 7, objectId: 'history_water_temp', name: 'History Water Temp'),
    const EntityState(key: 7, text: '6h:100.5,101.0,101.5'),
  );
  if (eventsRaw != null) {
    _addEntity(
      c,
      EntityInfo(kind: EntityKind.textSensor, key: 8, objectId: 'history_events', name: 'History Events'),
      EntityState(key: 8, text: eventsRaw),
    );
  }
  return c;
}

Widget _buildHarness(Size size, _FakeEspHomeClient client) {
  final store = DeviceStore(storage: _MemorySecureStorage());
  const device = SavedDevice(id: 'hotspring', name: 'Hotspring', host: '127.0.0.1');
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      theme: ThemeData.dark(useMaterial3: true),
      home: SpaScreen(
        device: device,
        store: store,
        clientFactory: (_) => client,
      ),
    ),
  );
}

void main() {
  group('parseSpaEvents', () {
    test('handles null, empty, prefix-only, and malformed tokens cleanly', () {
      expect(parseSpaEvents(null), isEmpty);
      expect(parseSpaEvents(''), isEmpty);
      expect(parseSpaEvents('6h:101.0,102.0'), isEmpty);
      expect(parseSpaEvents('ev1:'), isEmpty);
      expect(parseSpaEvents('ev1:bad,no_kind,0Z99,1Anotnum,1A1.bad'), isEmpty);
    });

    test('decodes all 11 event kinds, timestamps, and scheduled minutes', () {
      // Base36 timestamps:
      // 0 -> unsynced (null timestamp)
      // 1764374400 -> 2025-11-29T00:00:00Z -> base36 "t6hb80"
      // 2500000000 (post-2038) -> base36 "15gg4ow"
      final tsNov = 1764374400.toRadixString(36);
      final ts2049 = 2500000000.toRadixString(36);
      final raw = 'ev1:'
          '0A.0,'
          '${tsNov}S1.1380,'
          '${tsNov}S2.720,'
          '${tsNov}C,'
          '${tsNov}E,'
          '${tsNov}F7,'
          '${tsNov}K7,'
          '${tsNov}L6,'
          '${tsNov}N6,'
          '${tsNov}D,'
          '${tsNov}R,'
          '${ts2049}B4,'
          '${tsNov}B3,'
          '${tsNov}L8';

      final events = parseSpaEvents(raw);
      expect(events, hasLength(14));

      expect(events[0].rawKind, 'A');
      expect(events[0].timestamp, isNull);
      expect(events[0].title, 'Auto-Clean started');
      expect(events[0].detail, 'Scheduled 12:00 AM');
      expect(events[0].category, SpaEventCategory.clean);
      expect(events[0].severity, SpaEventSeverity.info);
      expect(events[0].isFaultLike, isFalse);

      expect(events[1].rawKind, 'S');
      expect(events[1].title, 'Auto-Clean skipped');
      expect(events[1].detail, 'Jets 1 active at 11:00 PM');
      expect(events[1].severity, SpaEventSeverity.warning);

      expect(events[2].detail, 'Clean Cycle already running at 12:00 PM');

      expect(events[3].title, 'Clean Cycle started');
      expect(events[4].title, 'Clean Cycle ended');

      expect(events[5].title, 'Salt fault · Code 7');
      expect(events[5].category, SpaEventCategory.fault);
      expect(events[5].severity, SpaEventSeverity.fault);
      expect(events[5].isFaultLike, isTrue);

      expect(events[6].title, 'Salt fault cleared');
      expect(events[6].severity, SpaEventSeverity.resolved);
      expect(events[6].isFaultLike, isFalse);

      expect(events[7].title, 'Spa status fault');
      expect(events[7].detail, 'Power & Ready alternating');
      expect(events[7].isFaultLike, isTrue);

      expect(events[8].title, 'Spa status cleared');
      expect(events[8].detail, 'Power & Ready alternating resolved');
      expect(events[8].severity, SpaEventSeverity.resolved);

      expect(events[9].title, 'Spa bus disconnected');
      expect(events[9].isFaultLike, isTrue);

      expect(events[10].title, 'Spa bus reconnected');
      expect(events[10].severity, SpaEventSeverity.resolved);

      // Post-2038 timestamp + abnormal reset (Panic = 4 -> isFaultLike = true)
      expect(events[11].rawKind, 'B');
      expect(events[11].epochSeconds, 2500000000);
      expect(events[11].timestamp!.toUtc().year, 2049);
      expect(events[11].title, 'Controller rebooted');
      expect(events[11].detail, 'Panic / Crash reset');
      expect(events[11].category, SpaEventCategory.system);
      expect(events[11].severity, SpaEventSeverity.fault);
      expect(events[11].isFaultLike, isTrue);

      // Normal OTA/software reboot (3 -> warning, not fault-like)
      expect(events[12].detail, 'Software / OTA reboot');
      expect(events[12].category, SpaEventCategory.system);
      expect(events[12].severity, SpaEventSeverity.warning);
      expect(events[12].isFaultLike, isFalse);

      // Filter helper coverage
      expect(events.where((e) => e.matchesFilter(EventFilter.faults)).length, 5);
      expect(events.where((e) => e.matchesFilter(EventFilter.clean)).length, 5);
      final reminder = events.firstWhere((e) => e.title == 'Salt system reminder');
      expect(reminder.detail, '10-day water test or cartridge check');
      expect(reminder.severity, SpaEventSeverity.warning);
      expect(events.where((e) => e.matchesFilter(EventFilter.system)).length, 2);
    });
  });

  group('SpaSnapshot recentEvents', () {
    test('extracts up to 5 newest events and survives toMap/fromMap roundtrip', () {
      final ts = 1764374400.toRadixString(36);
      final raw = 'ev1:${ts}F4,${ts}S1.420,${ts}A.420,${ts}D,${ts}R,${ts}C,${ts}E';
      final c = _buildSpaClient(eventsRaw: raw);
      final snap = SpaSnapshot.fromClient(c, name: 'hotspring');

      expect(snap.recentEvents, hasLength(5));
      expect(snap.recentEvents[0].title, 'Salt fault · Code 4');
      expect(snap.recentEvents[0].severity, 'fault');
      expect(snap.recentEvents[1].title, 'Auto-Clean skipped');
      expect(snap.recentEvents[1].detail, 'Jets 1 active at 7:00 AM');
      expect(snap.recentEvents[4].title, 'Spa bus reconnected');

      final roundTrip = SpaSnapshot.fromMap(snap.toMap());
      expect(roundTrip.recentEvents.length, 5);
      expect(roundTrip.toMap(), snap.toMap());
    });
  });

  group('Comfort & Settings Events UI', () {
    testWidgets('phone shows ActiveFaultBanner + RecentEvents below Clean Cycle, and Inspect opens Settings -> Events Faults',
        (tester) async {
      final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toRadixString(36);
      final client = _buildSpaClient(
        saltError: 4,
        eventsRaw: 'ev1:${ts}F4,${ts}A.420,${ts}B3,${ts}E',
      );

      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_buildHarness(const Size(430, 932), client));
      await tester.pumpAndSettle();

      // Active fault banner visible near top of Comfort.
      expect(find.text('Salt Fault · Error Code 4'), findsOneWidget);
      expect(find.text('Inspect'), findsOneWidget);

      // Scroll down to verify Clean Cycle -> ComfortRecentEventsCard -> Water ordering.
      await tester.scrollUntilVisible(find.text('WATER'), 250, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();

      expect(find.text('Clean Cycle'), findsOneWidget);
      expect(find.byType(ComfortRecentEventsCard), findsOneWidget);
      expect(find.text('WATER'), findsOneWidget);

      final cleanY = tester.getTopLeft(find.text('Clean Cycle')).dy;
      final eventsY = tester.getTopLeft(find.byType(ComfortRecentEventsCard)).dy;
      final waterY = tester.getTopLeft(find.text('WATER')).dy;
      expect(eventsY, greaterThan(cleanY));
      expect(waterY, greaterThan(eventsY));

      // Scroll back up to tap Inspect on the banner.
      await tester.scrollUntilVisible(find.text('Inspect'), -250, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inspect'));
      await tester.pumpAndSettle();

      // Settings tab -> Events subtab -> Faults filter active (only Salt fault · Code 4).
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      final selectedDest = navBar.destinations[navBar.selectedIndex] as NavigationDestination;
      expect(selectedDest.label, 'Settings');
      expect(find.byType(SettingsEventsView), findsOneWidget);
      expect(find.text('1 shown'), findsOneWidget);
      expect(find.text('Salt fault · Code 4'), findsOneWidget);
      expect(find.text('Auto-Clean started'), findsNothing);

      // Test remaining filter chips.
      await tester.tap(find.text('Clean'));
      await tester.pumpAndSettle();
      expect(find.text('2 shown'), findsOneWidget);
      expect(find.text('Auto-Clean started'), findsOneWidget);
      expect(find.text('Clean Cycle ended'), findsOneWidget);

      await tester.tap(find.text('System'));
      await tester.pumpAndSettle();
      expect(find.text('1 shown'), findsOneWidget);
      expect(find.text('Controller rebooted'), findsOneWidget);

      await tester.tap(find.text('All'));
      await tester.pumpAndSettle();
      expect(find.text('4 shown'), findsOneWidget);

      // Verify history_events raw string does NOT leak into Settings -> General.
      await tester.tap(find.text('General'));
      await tester.pumpAndSettle();
      expect(find.text('History Events'), findsNothing);
      expect(find.textContaining('ev1:'), findsNothing);

      expect(tester.takeException(), isNull);
    });

    testWidgets('empty events state renders cleanly and View all opens Settings -> Events on unfolded Duo',
        (tester) async {
      final client = _buildSpaClient(eventsRaw: 'ev1:');

      await tester.binding.setSurfaceSize(const Size(951, 669));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_buildHarness(const Size(951, 669), client));
      await tester.pumpAndSettle();

      expect(find.byType(ActiveFaultBanner), findsNothing);
      final rightScrollable = find.descendant(
        of: find.byKey(const PageStorageKey('right-Comfort')),
        matching: find.byType(Scrollable),
      );
      expect(rightScrollable, findsOneWidget);
      await tester.scrollUntilVisible(
        find.byType(ComfortRecentEventsCard),
        250,
        scrollable: rightScrollable,
      );
      await tester.pumpAndSettle();
      expect(find.text('All clear · No faults or Auto-Clean events'), findsOneWidget);

      await tester.tap(find.descendant(
        of: find.byType(ComfortRecentEventsCard),
        matching: find.text('History'),
      ));
      await tester.pumpAndSettle();

      // Left pane shows Settings -> Events empty state while Comfort stays on right pane.
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(SettingsEventsView), findsOneWidget);
      expect(find.text('No fault or Auto-Clean events recorded yet.'), findsOneWidget);
      expect(find.byType(ComfortRecentEventsCard), findsOneWidget);

      expect(tester.takeException(), isNull);
    });
  });
}
