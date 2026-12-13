import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cosmic_trader/data/models/faction.dart';
import 'package:cosmic_trader/data/models/port.dart';
import 'package:cosmic_trader/data/models/sector.dart';
import 'package:cosmic_trader/data/models/sector_knowledge.dart';
import 'package:cosmic_trader/data/storage/player_exploration_storage.dart';
import 'package:cosmic_trader/services/game_clock.dart';
import 'package:cosmic_trader/services/sector_knowledge_service.dart';

const _pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

Sector _sector({
  int id = 7,
  bool navHaz = false,
  int pirates = 0,
  Port? port,
}) =>
    Sector(
      id: id,
      name: 'Sector $id',
      x: 0,
      y: 0,
      warpRoutes: const [1, 2],
      navHaz: navHaz,
      pirateCount: pirates,
      hasPort: port != null,
      port: port,
    );

Port _port({String? owner}) => Port(
      name: 'Stardock',
      portClass: PortClass.federal,
      buyPrices: const {'minerals': 40.0},
      sellPrices: const {'industrial': 220.0},
      defenseLevel: 3,
      owner: owner,
      ownerFaction: owner == null ? null : FactionClass.duran,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docs;
  final service = SectorKnowledgeService.instance;

  setUpAll(() async {
    docs = await Directory.systemTemp.createTemp('ct_knowledge_service');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            _pathProviderChannel, (call) async => docs.path);
  });

  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pathProviderChannel, null);
    if (docs.existsSync()) docs.deleteSync(recursive: true);
  });

  setUp(() async {
    final file = File('${docs.path}/player_exploration.json');
    if (await file.exists()) await file.delete();
    service.resetForTest();
    PlayerExplorationStorage.resetForTest();
    GameClock.resetForTest(0);
  });

  tearDown(() async {
    // A pending debounce timer would fail the next test, and a write left in
    // flight would leak into it.
    await service.persistNow();
    service.resetForTest();
    PlayerExplorationStorage.resetForTest();
  });

  test('knowledge is scoped per player and survives a reload', () async {
    await service.attach('alpha');
    service.toggleBookmark(5);
    service.toggleTag(5, SectorTag.mission);
    service.setNotes(5, 'good pair');
    await service.persistNow();

    service.resetForTest();
    PlayerExplorationStorage.resetForTest();

    await service.attach('beta');
    expect(service.isBookmarked(5), isFalse,
        reason: 'beta must not inherit alpha\'s marks');

    service.resetForTest();
    PlayerExplorationStorage.resetForTest();

    await service.attach('alpha');
    expect(service.isBookmarked(5), isTrue);
    expect(service.hasTag(5, SectorTag.mission), isTrue);
    expect(service[5]!.notes, 'good pair');
  });

  test('one arrival per tick, with intel captured once', () async {
    GameClock.resetForTest(100);
    await service.attach('pilot');
    final sector = _sector(id: 7, port: _port(owner: 'Guild'));

    service.recordVisit(7, sector: sector, fedSpaceEnd: 9);
    service.recordVisit(7, sector: sector, fedSpaceEnd: 9);
    var k = service[7]!;
    expect(k.visitCount, 1,
        reason: 'two screens noticing one warp is one visit');
    expect(k.lastSeenTick, 100);
    expect(k.intel!.portName, 'Stardock');

    GameClock.resetForTest(101);
    service.recordVisit(7, sector: sector, fedSpaceEnd: 9);
    k = service[7]!;
    expect(k.visitCount, 2);
    expect(k.lastSeenTick, 101);
  });

  test('a second call in the same tick can add the intel it lacked', () async {
    GameClock.resetForTest(50);
    await service.attach('pilot');
    service.recordVisit(3); // e.g. the shell knows the id but not the Sector
    expect(service[3]!.visitCount, 1);
    expect(service[3]!.intel, isNull);

    service.recordVisit(3, sector: _sector(id: 3), fedSpaceEnd: 9);
    expect(service[3]!.visitCount, 1,
        reason: 'refreshing intel is not a second arrival');
    expect(service[3]!.intel, isNotNull);
  });

  test('scan stamps the scan tick and refreshes intel', () async {
    GameClock.resetForTest(200);
    await service.attach('pilot');
    final sector = _sector(id: 4, navHaz: true);
    service.recordVisit(4, sector: sector, fedSpaceEnd: 9);
    GameClock.resetForTest(260);
    service.recordScan(sector, fedSpaceEnd: 9);
    final k = service[4]!;
    expect(k.scannedTick, 260);
    expect(k.lastSeenTick, 260);
    expect(k.freshnessAt(260), IntelFreshness.fresh);
    expect(k.freshnessAt(260 + 300), IntelFreshness.recent);
  });

  test('intel freshness ages in game ticks, not wall time', () async {
    GameClock.resetForTest(1000);
    await service.attach('pilot');
    service.recordVisit(2, sector: _sector(id: 2), fedSpaceEnd: 9);
    final k = service[2]!;
    expect(k.freshnessAt(1000), IntelFreshness.fresh);
    expect(k.freshnessAt(1000 + SectorKnowledge.recentWithinTicks + 1),
        IntelFreshness.stale);
  });

  test('the store notifies its listeners on a mark', () async {
    await service.attach('pilot');
    var notified = 0;
    void listener() => notified++;
    service.addListener(listener);
    service.toggleBookmark(1);
    service.setNotes(1, 'x');
    service.removeListener(listener);
    expect(notified, 2);
  });

  test('concurrent attaches for one pilot share one load', () async {
    final first = service.attach('pilot');
    final second = service.attach('pilot');
    expect(identical(first, second), isTrue,
        reason:
            'four screens noticing the same pilot must not parse four times');
    await Future.wait([first, second]);
    expect(service.isAttached, isTrue);
  });

  test('arriving discovers the adjacent sectors without visiting them',
      () async {
    GameClock.resetForTest(10);
    await service.attach('pilot');
    service.recordVisit(7, sector: _sector(id: 7), fedSpaceEnd: 9);

    for (final id in [1, 2]) {
      final k = service[id]!;
      expect(k.discovered, isTrue);
      expect(k.visited, isFalse);
      expect(k.intel, isNull,
          reason: 'adjacency reveals existence, never contents');
    }
  });

  test('a new universe makes the same sector a new arrival', () async {
    GameClock.resetForTest(10);
    await service.attach('pilot');
    service.recordVisit(1, sector: _sector(id: 1), fedSpaceEnd: 9);
    expect(service[1]!.visitCount, 1);

    // Regeneration clears the log; the per-tick guard must not suppress the
    // first visit in the new galaxy just because it is the same id and tick.
    service.forgetArrival();
    service.recordVisit(1, sector: _sector(id: 1), fedSpaceEnd: 9);
    expect(service[1]!.visitCount, 2);
  });
}
