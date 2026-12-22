import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:freedesktop_desktop_entry/freedesktop_desktop_entry.dart';
import 'package:jdwm/jdwm.dart';
import 'package:jappeos_desktop/src/provider/application_icon_service.dart';
import 'package:jappeos_desktop/src/provider/application_resolver.dart';

ClientIconImage pixels(int size, {int scale = 1}) => ClientIconImage(
      width: size,
      height: size,
      scale: scale,
      rgba: Uint8List(size * size * 4)..[3] = 255,
    );
ResolvedApplication resolved({
  int revision = 1,
  String name = 'client',
  List<ClientIconImage>? images,
}) =>
    ResolvedApplication(
      groupId: 'test',
      title: 'Test',
      desktopId: 'test.desktop',
      entry: DesktopEntry.parse('[Desktop Entry]\nName=Test\nIcon=desktop\n'),
      window: ManagedWindowInfo(
        viewId: 1,
        protocol: ManagedWindowProtocol.xdg,
        title: '',
        appId: 'test',
        visible: true,
        maximized: false,
        focused: true,
        metadata: ClientWindowMetadata(
          revision: revision,
          iconName: name,
          images: images ?? [pixels(32)],
        ),
      ),
    );
void main() {
  for (final desktopFirst in [false, true]) {
    test('icon priority and fallbacks with desktopFirst=$desktopFirst',
        () async {
      final dir = Directory.systemTemp.createTempSync('icon-priority-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final desktop = File('${dir.path}/desktop.png')..writeAsBytesSync([1]);
      final window = File('${dir.path}/client.png')..writeAsBytesSync([2]);
      final service = ApplicationIconService(
        (query) async => query.name == 'desktop' ? desktop : window,
        preferDesktopEntryIcons: desktopFirst,
      );
      final image = pixels(32);
      final app = resolved(images: [image]);
      final sources = await service.sources(app, size: 32, dpr: 1);
      expect(
        sources.map((source) => source.bytes?.single ?? source.pixels),
        desktopFirst ? [1, 2, image] : [2, image, 1],
      );

      service.invalidate();
      final shared = await service.sources(
          resolved(name: 'desktop', images: [image]),
          size: 32,
          dpr: 1);
      expect(shared, hasLength(2));
      expect(shared.first.bytes, [1]);
      expect(shared.last.pixels, same(image));

      service.invalidate();
      desktop.deleteSync();
      final missing = await service.sources(app, size: 32, dpr: 1);
      expect(missing.first.bytes, [2]);
      expect(missing.last.pixels, same(image));
    });
  }

  test(
      'shared bytes survive targeted invalidation and theme changes preserve local requests',
      () async {
    final dir = Directory.systemTemp.createTempSync('shared-icons-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/app.png')..writeAsBytesSync([1, 2, 3]);
    final service = ApplicationIconService((_) async => file);
    final local = service.requestFile(file);
    final named = service.requestNamed('app', size: 24, dpr: 1);
    final app = service.request(resolved(), size: 48, dpr: 2);
    final bytes = (await local.future).single.bytes!;
    expect((await named.future).single.bytes, same(bytes));
    expect((await app.future).first.bytes, same(bytes));
    service.invalidateApplications({'test.desktop'});
    expect(service.request(resolved(), size: 48, dpr: 2), isNot(same(app)));
    expect(service.requestNamed('app', size: 24, dpr: 1), same(named));
    file.writeAsBytesSync([4]);
    service.invalidateTheme();
    expect(service.requestFile(file), same(local));
    expect(
        (await service.requestNamed('app', size: 24, dpr: 1).future)
            .single
            .bytes,
        [4]);
  });

  test('identical client and desktop names resolve once', () async {
    var calls = 0;
    final service = ApplicationIconService((_) async {
      calls++;
      return null;
    });
    await service.sources(resolved(name: 'desktop'), size: 32, dpr: 1);
    expect(calls, 1);
  });

  test('named requests cache size/DPI variants and survive window removal',
      () async {
    final dir = Directory.systemTemp.createTempSync('named-icons-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/icon.svg')..writeAsStringSync('<svg/>');
    final calls = <IconQuery>[];
    final service = ApplicationIconService((query) async {
      calls.add(query);
      return file;
    });
    final first = service.requestNamed('system-update', size: 24, dpr: 1.5);
    expect(first.value, isNull);
    final sources = await first.future;
    expect(first.value, same(sources));
    expect(sources.single.svg, isTrue);
    expect(sources.single.bytes, await file.readAsBytes());
    expect(() => sources.clear(), throwsUnsupportedError);
    service.retainWindows({});
    expect(
        service.requestNamed('system-update', size: 24, dpr: 1.5), same(first));
    await service.requestNamed('system-update', size: 32, dpr: 1.5).future;
    await service.requestNamed('system-update', size: 24, dpr: 2).future;
    expect(calls, hasLength(3));
    expect(calls.first.size, 24);
    expect(calls.first.scale, 2);
    service.invalidate();
    expect(service.requestNamed('system-update', size: 24, dpr: 1.5),
        isNot(same(first)));
  });

  test('invalid names skip lookup and broken themes produce empty sources',
      () async {
    var calls = 0;
    final service = ApplicationIconService((_) async {
      calls++;
      throw StateError('broken theme');
    });
    for (final name in [
      '',
      '.',
      '..',
      '/tmp/icon.png',
      'file:///tmp/icon.png',
      r'a\b'
    ]) {
      expect(
          await service.requestNamed(name, size: 24, dpr: 1).future, isEmpty);
    }
    expect(calls, 0);
    expect(await service.requestNamed('missing', size: 24, dpr: 1).future,
        isEmpty);
    expect(calls, 1);
  });

  test('file requests share loading limits, caching and invalidation',
      () async {
    final dir = Directory.systemTemp.createTempSync('file-icons-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/icon.SVG')..writeAsStringSync('<svg/>');
    final service =
        ApplicationIconService((_) async => throw StateError('unused'));
    final first = service.requestFile(file);
    expect((await first.future).single.svg, isTrue);
    expect(service.requestFile(File.fromUri(file.uri)), same(first));
    file.deleteSync();
    service.invalidate();
    expect(await service.requestFile(file).future, isEmpty);
    final oversized = File('${dir.path}/large.png');
    final handle = oversized.openSync(mode: FileMode.write);
    handle.truncateSync(8 * 1024 * 1024 + 1);
    handle.closeSync();
    expect(await service.requestFile(oversized).future, isEmpty);
  });

  test('named requests obey LRU eviction and pending invalidation', () async {
    final pending = Completer<File?>();
    final service = ApplicationIconService((_) => pending.future);
    final old = service.requestNamed('old', size: 24, dpr: 1);
    service.invalidate();
    final current = service.requestNamed('old', size: 24, dpr: 1);
    pending.complete(null);
    await Future.wait([old.future, current.future]);
    expect(service.requestNamed('old', size: 24, dpr: 1), same(current));
    for (var i = 0; i < 128; i++) {
      await service.requestNamed('icon-$i', size: 24, dpr: 1).future;
    }
    expect(service.requestNamed('old', size: 24, dpr: 1), isNot(same(current)));
  });

  test('transparent client icons fall back to the desktop entry', () async {
    final dir = Directory.systemTemp.createTempSync('transparent-icons-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/desktop.svg')
      ..writeAsStringSync('<svg xmlns="http://www.w3.org/2000/svg"/>');
    final service = ApplicationIconService(
      (query) async => query.name == 'desktop' ? file : null,
    );
    final transparent = ClientIconImage(
      width: 1,
      height: 1,
      scale: 1,
      rgba: Uint8List.fromList([255, 255, 255, 0]),
    );
    final sources = await service.sources(
      resolved(name: '', images: [transparent]),
      size: 32,
      dpr: 1,
    );
    expect(sources, hasLength(1));
    expect(sources.single.pixels, isNull);
    expect(sources.single.bytes, await file.readAsBytes());
    expect(sources.single.svg, isTrue);
  });

  test('transparent variants are skipped but faint and black pixels remain',
      () async {
    final service = ApplicationIconService((_) async => null);
    final transparent = ClientIconImage(
      width: 32,
      height: 32,
      scale: 1,
      rgba: Uint8List(32 * 32 * 4),
    );
    final faint = ClientIconImage(
      width: 16,
      height: 16,
      scale: 1,
      rgba: Uint8List(16 * 16 * 4)..[16 * 16 * 4 - 1] = 1,
    );
    final black = pixels(8);
    final sources = await service.sources(
      resolved(name: '', images: [transparent, faint, black]),
      size: 32,
      dpr: 1,
    );
    expect(sources.map((source) => source.pixels), [faint, black]);
  });

  test(
      'transparent updates permit generic fallback and later visible revisions',
      () async {
    final service = ApplicationIconService((_) async => null);
    final visible = pixels(32);
    final transparent = ClientIconImage(
      width: 1,
      height: 1,
      scale: 1,
      rgba: Uint8List(4),
    );
    final first = await service.sources(
      resolved(name: '', images: [visible]),
      size: 32,
      dpr: 1,
    );
    expect(first.single.pixels, same(visible));
    expect(
        await service.sources(
          resolved(revision: 2, name: '', images: [transparent]),
          size: 32,
          dpr: 1,
        ),
        isEmpty);
    final restored = await service.sources(
      resolved(revision: 3, name: '', images: [visible]),
      size: 32,
      dpr: 1,
    );
    expect(restored.single.pixels, same(visible));
  });

  test(
      'multiple DPI requests stay cached and window removal releases all variants',
      () async {
    final service = ApplicationIconService((_) async => null);
    final application = resolved();
    final normal = service.sources(application, size: 32, dpr: 1);
    final hidpi = service.sources(application, size: 32, dpr: 2);
    await Future.wait([normal, hidpi]);
    expect(identical(normal, service.sources(application, size: 32, dpr: 1)),
        isTrue);
    expect(identical(hidpi, service.sources(application, size: 32, dpr: 2)),
        isTrue);
    service.retainWindows({});
    expect(identical(normal, service.sources(application, size: 32, dpr: 1)),
        isFalse);
  });

  test(
    'client name, client pixels, desktop fallback; fractional scale and caching',
    () async {
      final dir = Directory.systemTemp.createTempSync('desktop-icons-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/icon.png')..writeAsBytesSync([1, 2, 3]);
      final calls = <IconQuery>[];
      final service = ApplicationIconService((query) async {
        calls.add(query);
        return file;
      });
      final application = resolved();
      final first = service.sources(application, size: 48, dpr: 1.5);
      expect(
        identical(first, service.sources(application, size: 48, dpr: 1.5)),
        isTrue,
      );
      final sources = await first;
      expect(sources.first.bytes, isNotNull);
      expect(sources[1].pixels, isNotNull);
      expect(calls.map((q) => q.name), ['client', 'desktop']);
      expect(calls.first.size, 48);
      expect(calls.first.scale, 2);
      service.invalidate();
      await service.sources(application, size: 48, dpr: 1.5);
      expect(calls.length, 4);
      await service.sources(resolved(revision: 2), size: 48, dpr: 1.5);
      expect(calls.length, 6);
    },
  );
  test(
    'client names cannot read host files and broken theme lookup falls back',
    () async {
      final calls = <String>[];
      final service = ApplicationIconService((q) async {
        calls.add(q.name);
        throw const FileSystemException();
      });
      final sources = await service.sources(
        resolved(name: '/etc/icon.png'),
        size: 32,
        dpr: 1,
      );
      expect(calls, ['desktop']);
      expect(sources.single.pixels, isNotNull);
      expect(
        await service.sources(
          resolved(revision: 2, name: '', images: []),
          size: 32,
          dpr: 1,
        ),
        isEmpty,
      );
    },
  );
  test(
    'raster selection avoids upscaling and respects requested physical size',
    () {
      final images = [pixels(32), pixels(128, scale: 2), pixels(64)];
      expect(
        ApplicationIconService.orderedImages(images, 40, 1.5).first.width,
        64,
      );
      expect(
        ApplicationIconService.orderedImages(images, 40, 2).first.width,
        128,
      );
      expect(
        ApplicationIconService.orderedImages(images, 200, 2).first.width,
        128,
      );
    },
  );
}
