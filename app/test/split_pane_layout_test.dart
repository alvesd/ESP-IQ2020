import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iq2020_mobile/api/esphome_client.dart';
import 'package:iq2020_mobile/api/messages.dart';
import 'package:iq2020_mobile/device_store.dart';
import 'package:iq2020_mobile/ui/spa_screen.dart';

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

_FakeEspHomeClient _buildFullSpaClient() {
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
    EntityInfo(kind: EntityKind.switch_, key: 5, objectId: 'clean_cycle', name: 'Clean Cycle', icon: 'mdi:vacuum'),
    const EntityState(key: 5, boolValue: false),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.sensor, key: 6, objectId: 'heater_power', name: 'Heater Power', unit: 'W', deviceClass: 'power'),
    const EntityState(key: 6, number: 1500),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.sensor, key: 7, objectId: 'lifetime_runtime', name: 'Lifetime Runtime', unit: 's'),
    const EntityState(key: 7, number: 86400),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.sensor, key: 8, objectId: 'salt_level', name: 'Salt Level'),
    const EntityState(key: 8, number: 64),
  );
  _addEntity(
    c,
    EntityInfo(kind: EntityKind.number, key: 9, objectId: 'salt_system_power', name: 'Salt System Power', minValue: 0, maxValue: 10, step: 1),
    const EntityState(key: 9, number: 5),
  );
  return c;
}

Widget _buildHarness(Size size, _FakeEspHomeClient client) {
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: MaterialApp(
      home: SpaScreen(
        device: const SavedDevice(id: 'hotspring', name: 'Hot Tub', host: '127.0.0.1'),
        store: DeviceStore(storage: _MemorySecureStorage()),
        clientFactory: (_) => client,
      ),
    ),
  );
}

void main() {
  group('computeSplitPane geometry', () {
    test('returns null on phone portrait, phone landscape, and folded Duo', () {
      expect(computeSplitPane(BoxConstraints.tight(const Size(402, 874)), const []), isNull);
      expect(computeSplitPane(BoxConstraints.tight(const Size(874, 402)), const []), isNull);
      expect(computeSplitPane(BoxConstraints.tight(const Size(466, 678)), const []), isNull);
    });

    test('returns 50/50 split on unfolded Duo, iPad portrait/landscape, and Android tablet', () {
      expect(
        computeSplitPane(BoxConstraints.tight(const Size(951, 669)), const []),
        const SplitPaneSpec(leftWidth: 475, hingeWidth: 1),
      );
      expect(
        computeSplitPane(BoxConstraints.tight(const Size(768, 1024)), const []),
        isNotNull,
      );
      expect(
        computeSplitPane(BoxConstraints.tight(const Size(1376, 1032)), const []),
        isNotNull,
      );
      expect(
        computeSplitPane(BoxConstraints.tight(const Size(800, 1280)), const []),
        isNotNull,
      );
    });

    test('respects vertical DisplayFeature hinge on unfolded Android foldable', () {
      const hinge = DisplayFeature(
        bounds: Rect.fromLTWH(390, 0, 20, 840),
        type: DisplayFeatureType.hinge,
        state: DisplayFeatureState.postureFlat,
      );
      expect(
        computeSplitPane(BoxConstraints.tight(const Size(800, 840)), const [hinge]),
        const SplitPaneSpec(leftWidth: 390, hingeWidth: 20),
      );
    });
  });

  group('SpaScreen split-pane behavior', () {
    testWidgets('unfolded Duo shows Settings on left pane and locks Comfort on right pane', (tester) async {
      await tester.binding.setSurfaceSize(const Size(951, 669));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFullSpaClient();
      await tester.pumpWidget(_buildHarness(const Size(951, 669), client));
      await tester.pumpAndSettle();

      final rightScrollable = find.descendant(
        of: find.byKey(const PageStorageKey('right-Comfort')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(find.text('Clean Cycle'), 300, scrollable: rightScrollable);
      await tester.pumpAndSettle();

      final settingsTitle = find.text('TEMPERATURE PRESETS');
      final comfortTile = find.text('Clean Cycle');
      expect(settingsTitle, findsOneWidget);
      expect(comfortTile, findsOneWidget);
      expect(tester.getCenter(settingsTitle).dx, lessThan(tester.getCenter(comfortTile).dx));

      // Comfort is locked to the right pane and omitted from the NavigationRail.
      final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
      final railLabels = rail.destinations.map((d) => (d.label as Text).data).toList();
      expect(railLabels, ['Power', 'Usage', 'Salt', 'Settings']);
      expect(rail.selectedIndex, 3);
      expect(tester.takeException(), isNull);
    });

    testWidgets('iPad landscape defaults to Settings left + Comfort right and switches left pane on rail taps', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1376, 1032));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFullSpaClient();
      await tester.pumpWidget(_buildHarness(const Size(1376, 1032), client));
      await tester.pumpAndSettle();

      expect(find.text('TEMPERATURE PRESETS'), findsOneWidget);
      expect(find.text('Clean Cycle'), findsOneWidget);

      // Select Power on NavigationRail -> left pane updates, right pane keeps Comfort.
      await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Power')));
      await tester.pumpAndSettle();
      expect(find.text('Heater Power'), findsOneWidget);
      expect(find.text('Clean Cycle'), findsOneWidget);
      expect(tester.getCenter(find.text('Heater Power')).dx, lessThan(tester.getCenter(find.text('Clean Cycle')).dx));

      // Select Usage -> left pane updates, right pane keeps Comfort.
      await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Usage')));
      await tester.pumpAndSettle();
      expect(find.text('Lifetime Runtime'), findsOneWidget);
      expect(find.text('Clean Cycle'), findsOneWidget);

      // Select Salt -> left pane updates, right pane keeps Comfort.
      await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Salt')));
      await tester.pumpAndSettle();
      expect(find.text('Salt Level'), findsOneWidget);
      expect(find.text('Clean Cycle'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping Salt pill on right-pane Comfort card switches left pane to Salt', (tester) async {
      await tester.binding.setSurfaceSize(const Size(951, 669));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final client = _buildFullSpaClient();
      await tester.pumpWidget(_buildHarness(const Size(951, 669), client));
      await tester.pumpAndSettle();

      // Initially Settings is on left pane.
      expect(find.text('TEMPERATURE PRESETS'), findsOneWidget);
      expect(find.text('Salt Level'), findsNothing);

      // Tap the Salt overlay pill inside the Comfort climate card on the right pane.
      await tester.tap(find.textContaining('64'));
      await tester.pumpAndSettle();

      final rightScrollable = find.descendant(
        of: find.byKey(const PageStorageKey('right-Comfort')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(find.text('Clean Cycle'), 300, scrollable: rightScrollable);
      await tester.pumpAndSettle();

      expect(find.text('Salt Level'), findsOneWidget);
      expect(find.text('Clean Cycle'), findsOneWidget);
      expect(tester.getCenter(find.text('Salt Level')).dx, lessThan(tester.getCenter(find.text('Clean Cycle')).dx));
    });

    testWidgets('folded Duo and landscape phone use single-pane layout with Comfort in navigation', (tester) async {
      final client = _buildFullSpaClient();

      // Folded Duo (466x678): bottom NavigationBar with Comfort selected.
      await tester.binding.setSurfaceSize(const Size(466, 678));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_buildHarness(const Size(466, 678), client));
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Comfort')), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Clean Cycle'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Clean Cycle'), findsOneWidget);
      expect(find.text('TEMPERATURE PRESETS'), findsNothing);

      // Landscape phone (874x402): NavigationRail with Comfort included (no split because height < 500).
      await tester.binding.setSurfaceSize(const Size(874, 402));
      await tester.pumpWidget(_buildHarness(const Size(874, 402), client));
      await tester.pumpAndSettle();

      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.descendant(of: find.byType(NavigationRail), matching: find.text('Comfort')), findsOneWidget);
      expect(find.text('TEMPERATURE PRESETS'), findsNothing);
    });

    testWidgets('closing a foldable returns to the Comfort screen in single-pane mode', (tester) async {
      final client = _buildFullSpaClient();

      // 1. Start unfolded (951x669), switch left pane to Power (right pane stays Comfort).
      await tester.binding.setSurfaceSize(const Size(951, 669));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_buildHarness(const Size(951, 669), client));
      await tester.pumpAndSettle();

      await tester.tap(find.descendant(of: find.byType(NavigationRail), matching: find.text('Power')));
      await tester.pumpAndSettle();
      expect(find.text('Heater Power'), findsOneWidget);

      // Fold closed (466x678) -> returns to Comfort in single-pane NavigationBar.
      await tester.binding.setSurfaceSize(const Size(466, 678));
      await tester.pumpWidget(_buildHarness(const Size(466, 678), client));
      await tester.pumpAndSettle();

      var navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 0);
      expect(find.text('Heater Power'), findsNothing);
      expect(find.text('TEMPERATURE PRESETS'), findsNothing);
      await tester.scrollUntilVisible(find.text('Clean Cycle'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Clean Cycle'), findsOneWidget);

      // 2. While folded, navigate to Power, then unfold and fold back closed -> still returns to Comfort.
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Power')));
      await tester.pumpAndSettle();
      expect(find.text('Heater Power'), findsOneWidget);

      await tester.binding.setSurfaceSize(const Size(951, 669));
      await tester.pumpWidget(_buildHarness(const Size(951, 669), client));
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.text('Heater Power'), findsOneWidget);

      await tester.binding.setSurfaceSize(const Size(466, 678));
      await tester.pumpWidget(_buildHarness(const Size(466, 678), client));
      await tester.pumpAndSettle();

      navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 0);
      expect(find.text('Heater Power'), findsNothing);
      await tester.scrollUntilVisible(find.text('Clean Cycle'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text('Clean Cycle'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
