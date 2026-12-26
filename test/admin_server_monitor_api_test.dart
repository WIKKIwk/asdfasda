import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:accord_mobile_v2/src/core/api/mobile_api.dart';
import 'package:accord_mobile_v2/src/core/network/server_endpoint_store.dart';
import 'package:accord_mobile_v2/src/core/session/state/app_session.dart';
import 'package:accord_mobile_v2/src/core/test_mode/test_mode_controller.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('admin server monitor returns readable test mode data', () async {
    await TestModeController.instance.setEnabled(true);
    addTearDown(() async {
      await TestModeController.instance.setEnabled(false);
    });

    final report = await MobileApi.instance.adminServerMonitor();

    expect(report.server.status, 'running');
    expect(report.server.bindAddr, '127.0.0.1:8081');
    expect(report.database.reachable, isTrue);
    expect(report.database.status, 'online');
    expect(report.backups.exists, isTrue);
    expect(report.backups.fileCount, 1);
    expect(report.backups.latest?.name, endsWith('.dump'));
    expect(report.backups.healthy, isTrue);
    expect(report.backups.snapshotCount, 1);
    expect(report.backups.snapshots, hasLength(1));
    expect(report.backups.latestSnapshot?.ready, isTrue);
    expect(report.runtime.cpuPercent, greaterThanOrEqualTo(0));
    expect(report.runtime.memoryPercent, greaterThanOrEqualTo(0));
    expect(report.runtime.memoryUsedMb, greaterThanOrEqualTo(0));
    expect(report.runtime.memoryTotalMb, greaterThanOrEqualTo(0));
    expect(report.runtime.loadAverage, greaterThanOrEqualTo(0));
    expect(report.runtime.diskPath, isNotEmpty);
    expect(report.runtime.diskPercent, greaterThanOrEqualTo(0));
    expect(report.runtime.diskUsedMb, greaterThanOrEqualTo(0));
    expect(report.runtime.diskTotalMb, greaterThanOrEqualTo(0));
    expect(report.runtime.diskAvailableMb, greaterThanOrEqualTo(0));
  });

  test('admin can start and stream a backup in test mode', () async {
    await TestModeController.instance.setEnabled(true);
    resetMobileApiTestModeData();
    addTearDown(() async {
      resetMobileApiTestModeData();
      await TestModeController.instance.setEnabled(false);
    });

    final job = await MobileApi.instance.adminStartBackup();
    final report = await MobileApi.instance.adminServerMonitor();
    final download = await MobileApi.instance.adminDownloadBackup(job.id);

    expect(job.status, 'queued');
    expect(report.backups.snapshotCount, 2);
    expect(
      report.backups.snapshots.any(
        (snapshot) => snapshot.id == job.id && snapshot.ready,
      ),
      isTrue,
    );
    expect(download.filename, endsWith('.dump'));
    expect(download.contentLength, 17);
    expect(utf8.decode(await download.stream.expand((chunk) => chunk).toList()),
        'test-backup-bytes');
  });

  test('admin can repeat today backup and import an exported dump', () async {
    await TestModeController.instance.setEnabled(true);
    resetMobileApiTestModeData();
    addTearDown(() async {
      resetMobileApiTestModeData();
      await TestModeController.instance.setEnabled(false);
    });

    final first = await MobileApi.instance.adminStartBackup();
    final second = await MobileApi.instance.adminStartBackup();
    expect(first.id, isNot(second.id));

    final imported = await MobileApi.instance.adminImportBackup(
      filename: 'mini_rs_erp.dump',
      contentLength: 13,
      openStream: () => Stream<List<int>>.value(
        utf8.encode('exported-dump'),
      ),
    );
    final report = await MobileApi.instance.adminServerMonitor();

    expect(imported.source, 'imported');
    expect(
      report.backups.snapshots.any(
        (snapshot) => snapshot.id == imported.id && snapshot.ready,
      ),
      isTrue,
    );
  });

  test('backup streams pin the selected size and hash even without a length header',
      () async {
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'token';
    addTearDown(() => AppSession.instance.token = null);
    final data = utf8.encode('full archive');
    final checksum = sha256.convert(data).toString();
    Future<AdminBackupDownload> download(List<int> body) {
      final client = MockClient.streaming((request, _) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/v1/mobile/admin/system/backups/job/download');
        expect(request.headers['x-backup-sha256'], checksum);
        return http.StreamedResponse(
            Stream.fromIterable([body.sublist(0, 1), body.sublist(1)]), 200);
      });
      return http.runWithClient(
        () => MobileApi.instance.adminDownloadBackup('job',
            checksumSha256: checksum, sizeBytes: data.length),
        () => client,
      );
    }

    final good = await download(data);
    expect(good.contentLength, data.length);
    expect(await good.stream.expand((chunk) => chunk).toList(), data);
    for (final invalid in [data.sublist(1), [0, ...data.skip(1)]]) {
      final bad = await download(invalid);
      await expectLater(bad.stream.drain<void>(), throwsStateError);
    }
  });

  test('the catalog preserves archive type if a proxy drops or changes the filename', () async {
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'token';
    addTearDown(() => AppSession.instance.token = null);
    final bytes = utf8.encode('archive');
    for (final header in ['', 'attachment; filename="backup.dump"']) {
      final client = MockClient((_) async => http.Response.bytes(bytes, 200,
          headers: {'content-disposition': header}));
      final download = await http.runWithClient(
        () => MobileApi.instance.adminDownloadBackup('job',
            artifactName: 'erp.accord-backup.tar.gz',
            checksumSha256: sha256.convert(bytes).toString(),
            sizeBytes: bytes.length),
        () => client,
      );
      expect(download.filename, 'erp.accord-backup.tar.gz');
      expect(AdminBackupImportKind.fromFilename(download.filename),
          AdminBackupImportKind.full);
      expect(await download.stream.expand((chunk) => chunk).toList(), bytes);
    }
  });

  test('switching servers prevents a pending backup from being saved or uploaded', () async {
    await TestModeController.instance.setEnabled(false);
    final store = ServerEndpointStore.instance;
    final previous = store.baseUrl;
    AppSession.instance.token = 'token';
    addTearDown(() async {
      AppSession.instance.token = null;
      await store.setBaseUrl(previous);
    });
    final data = utf8.encode('archive');
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      return http.Response.bytes(data, 200);
    });
    final download = await http.runWithClient(
      () => MobileApi.instance.adminDownloadBackup('job',
          checksumSha256: sha256.convert(data).toString(), sizeBytes: data.length),
      () => client,
    );
    final changed = throwsA(isA<MobileApiException>()
        .having((e) => e.code, 'code', 'session_scope_changed'));
    await store.setBaseUrl('https://test-backup.invalid');
    await expectLater(download.stream.drain<void>(), changed);

    Stream<List<int>> source() async* {
      yield data;
      await store.setBaseUrl(previous);
    }
    await expectLater(http.runWithClient(
        () => MobileApi.instance.adminImportBackup(filename: 'archive.tar.gz',
            contentLength: data.length, openStream: source),
        () => client), changed);
  });

  test('an invalid chunk acknowledgement never sends the next block', () async {
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'token';
    addTearDown(() => AppSession.instance.token = null);
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{"received":2,"upload_id":"pending"}', 200);
    });
    const size = 8 * 1024 * 1024 + 1;
    await expectLater(http.runWithClient(
      () => MobileApi.instance.adminImportBackup(
        filename: 'archive.tar.gz', contentLength: size,
        openStream: () => Stream.value(Uint8List(size)),
      ), () => client,
    ), throwsA(isA<MobileApiException>()
        .having((e) => e.code, 'code', 'backup_import_invalid')));
    expect(requests, 1);
  });

  test('full backup imports send bounded authenticated parts and wait for EOF',
      () async {
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'token';
    addTearDown(() => AppSession.instance.token = null);
    const limit = 8 * 1024 * 1024;
    const total = limit + 2;
    final progress = <int>[];
    var eof = false;
    var calls = 0;
    Stream<List<int>> source() async* {
      yield Uint8List(limit - 1);
      yield [3, 4, 5];
      eof = true;
    }

    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/v1/mobile/admin/system/backups/import');
      expect(request.headers['authorization'], 'Bearer token');
      expect(request.headers['x-backup-filename'], endsWith('.accord-backup.tar.gz'));
      expect(request.headers['x-backup-total'], '$total');
      if (++calls == 1) {
        expect(request.headers['x-backup-offset'], '0');
        expect(request.headers['x-backup-upload-id'], isNull);
        expect(request.bodyBytes.length, limit);
        expect(request.bodyBytes.last, 3);
        return http.Response(jsonEncode({'received': limit, 'upload_id': 'i1'}), 200);
      }
      expect(eof, isTrue);
      expect(request.headers['x-backup-offset'], '$limit');
      expect(request.headers['x-backup-upload-id'], 'i1');
      expect(request.bodyBytes, [4, 5]);
      return http.Response('{"id":"i1","status":"queued"}', 202);
    });
    final job = await http.runWithClient(
      () => MobileApi.instance.adminImportBackup(
          filename: 'mini.accord-backup (1).tar.gz', contentLength: total,
          openStream: source, onProgress: (done, _) => progress.add(done)),
      () => client,
    );
    expect(job.id, 'i1');
    expect(calls, 2);
    expect(progress, [limit, total]);
  });

  test('a truncated archive or unsupported file never sends a final chunk', () async {
    await TestModeController.instance.setEnabled(false);
    final client = MockClient((_) async => fail('must not start an import'));
    for (final filename in ['bad.zip', 'short.tar.gz', 'test.tar.gz.exe']) {
      await expectLater(http.runWithClient(
        () => MobileApi.instance.adminImportBackup(
          filename: filename, contentLength: 3,
          openStream: () => Stream.value([1, 2]),
        ), () => client,
      ), throwsA(isA<MobileApiException>().having((e) => e.code, 'code', 'backup_import_invalid')));
    }
  });

  test('both backup formats reject oversized files before opening the stream', () async {
    await TestModeController.instance.setEnabled(false);
    for (final name in ['archive.tar.gz', 'old.dump']) {
      await expectLater(
        MobileApi.instance.adminImportBackup(
          filename: name,
          contentLength: 8 * 1024 * 1024 * 1024 + 1,
          openStream: () => fail('must not open oversized backup'),
        ),
        throwsA(isA<MobileApiException>()
            .having((e) => e.code, 'code', 'backup_import_too_large')),
      );
    }
  });

  test('invalid final acknowledgement never reports a successful transfer', () async {
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'token';
    addTearDown(() => AppSession.instance.token = null);
    for (final name in ['archive.tar.gz', 'old.dump']) {
      final client = MockClient((_) async => http.Response('{}', 202));
      final progress = <int>[];
      await expectLater(
        http.runWithClient(
          () => MobileApi.instance.adminImportBackup(
            filename: name,
            contentLength: 2,
            openStream: () => Stream.value([1, 2]),
            onProgress: (sent, _) => progress.add(sent),
          ),
          () => client,
        ),
        throwsA(isA<MobileApiException>()
            .having((e) => e.code, 'code', 'backup_import_invalid')),
      );
      expect(progress, isNot(contains(2)));
    }
  });

  test('a database dump is not completely sent if the source changes server at EOF', () async {
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'token';
    final store = ServerEndpointStore.instance;
    final previous = store.baseUrl;
    addTearDown(() async {
      AppSession.instance.token = null;
      await store.setBaseUrl(previous);
    });
    final client = _RecordingBackupImportClient();
    Stream<List<int>> source() async* {
      yield [1, 2];
      yield [3, 4];
      await store.setBaseUrl('https://test-backup.invalid');
    }

    await expectLater(
      http.runWithClient(
        () => MobileApi.instance.adminImportBackup(
          filename: 'база нусхаси.dump',
          contentLength: 4,
          openStream: source,
        ),
        () => client,
      ),
      throwsA(isA<MobileApiException>()
          .having((e) => e.code, 'code', 'session_scope_changed')),
    );
    expect((client.receivedBody ?? []).length, lessThan(4));
  });

  test('a short or overlong dump cannot supply the declared number of bytes', () async {
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'token';
    addTearDown(() => AppSession.instance.token = null);
    for (final chunks in [
      [[1, 2]],
      [[1, 2, 3], [4]],
    ]) {
      final client = _RecordingBackupImportClient();
      await expectLater(
        http.runWithClient(
          () => MobileApi.instance.adminImportBackup(
            filename: 'old.dump',
            contentLength: 3,
            openStream: () => Stream.fromIterable(chunks),
          ),
          () => client,
        ),
        throwsA(isA<MobileApiException>()
            .having((e) => e.code, 'code', 'backup_import_invalid')),
      );
      expect((client.receivedBody ?? []).length, lessThan(3));
    }
  });

  test('admin import starts the streamed request before closing its body',
      () async {
    await TestModeController.instance.setEnabled(false);
    AppSession.instance.token = 'token';
    addTearDown(() async {
      AppSession.instance.token = null;
      await TestModeController.instance.setEnabled(false);
    });

    final client = _RecordingBackupImportClient();
    final imported = await http.runWithClient(
      () => MobileApi.instance
          .adminImportBackup(
            filename: 'mobile-export.dump',
            contentLength: 13,
            openStream: () => Stream<List<int>>.value(
              utf8.encode('exported-dump'),
            ),
          )
          .timeout(const Duration(seconds: 1)),
      () => client,
    );

    expect(imported.id, 'import-1');
    expect(client.receivedBody, utf8.encode('exported-dump'));
  });

  test('live stream watchdog fails silent streams so screen reconnects',
      () async {
    final controller = StreamController<int>();
    addTearDown(controller.close);

    await expectLater(
      withLiveStreamSilenceTimeout<int>(
        controller.stream,
        timeout: const Duration(milliseconds: 1),
      ).drain<void>(),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('server monitor pong event reports websocket round trip latency', () {
    final event = AdminServerMonitorLiveEvent.fromJson(
      const {'type': 'pong', 'id': 9, 'sent_at_ms': 1000},
      nowMs: () => 1042,
    );

    expect(event.report, isNull);
    expect(event.latencyMs, 42);
  });
}

class _RecordingBackupImportClient extends http.BaseClient {
  List<int>? receivedBody;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    receivedBody = await request.finalize().toBytes();
    final body = jsonEncode({
      'id': 'import-1',
      'status': 'queued',
      'source': 'imported',
      'requested_by': 'Admin',
      'created_at_unix': 1,
      'started_at_unix': 0,
      'completed_at_unix': 0,
      'size_bytes': 0,
      'artifact_name': 'mobile-export.dump',
      'checksum_sha256': '',
      'verified': false,
      'error': '',
    });
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(body)),
      202,
      contentLength: utf8.encode(body).length,
    );
  }
}
