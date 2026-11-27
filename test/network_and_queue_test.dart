import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:hikari_novel_flutter/common/image_url_helper.dart';
import 'package:hikari_novel_flutter/models/cache_status.dart';
import 'package:hikari_novel_flutter/models/chapter_cache_task.dart';
import 'package:hikari_novel_flutter/models/common/charset_type.dart';
import 'package:hikari_novel_flutter/models/common/wenku8_node.dart';
import 'package:hikari_novel_flutter/models/custom_exception.dart';
import 'package:hikari_novel_flutter/pages/cache_queue/controller.dart';
import 'package:hikari_novel_flutter/parser/parser.dart';
import 'package:hikari_novel_flutter/service/api_service.dart';
import 'package:hikari_novel_flutter/service/chapter_downloader_service.dart';

class _FakeHttpClientAdapter implements HttpClientAdapter {
  final ResponseBody Function(RequestOptions options) responder;

  _FakeHttpClientAdapter(this.responder);

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeChapterDownloaderService extends ChapterDownloaderService {
  final Future<String> Function(String taskId, String aid, String cid) onDownload;
  final List<String> requestedCids = [];
  final List<DateTime> requestTimes = [];

  _FakeChapterDownloaderService(this.onDownload);

  @override
  Future<String> download({required String taskId, required String aid, required String cid, Function(int received, int total)? onProgress}) {
    requestedCids.add(cid);
    requestTimes.add(DateTime.now());
    return onDownload(taskId, aid, cid);
  }

  @override
  void cancel(String taskId) {}
}

Dio _buildTestDio(ResponseBody Function(RequestOptions options) responder) {
  return Dio(BaseOptions(responseType: ResponseType.bytes, followRedirects: false, validateStatus: (status) => status != null))
    ..httpClientAdapter = _FakeHttpClientAdapter(responder)
    ..interceptors.add(CloudflareInterceptor());
}

void main() {
  setUp(() {
    Get.testMode = true;
  });

  group('CloudflareInterceptor', () {
    test('rejects 403 with cf-mitigated: challenge as CloudflareChallengeException', () async {
      final dio = _buildTestDio(
        (_) => ResponseBody.fromString(
          'challenge',
          403,
          headers: {
            'cf-mitigated': ['challenge'],
          },
        ),
      );

      await expectLater(() => dio.get('https://www.wenku8.cc/index.php'), throwsA(isA<CloudflareChallengeException>()));
    });

    test('rejects 503 Cloudflare challenge HTML as CloudflareChallengeException', () async {
      final dio = _buildTestDio(
        (_) => ResponseBody.fromString(
          '<html><head><title>Just a moment...</title></head><body><script src="/cdn-cgi/challenge-platform/h/b"></script></body></html>',
          503,
          headers: {
            'server': ['cloudflare'],
          },
        ),
      );

      await expectLater(() => dio.get('https://www.wenku8.cc/index.php'), throwsA(isA<CloudflareChallengeException>()));
    });

    test('rejects plain 403 from Cloudflare as Cloudflare403Exception', () async {
      final dio = _buildTestDio(
        (_) => ResponseBody.fromString(
          'Access denied',
          403,
          headers: {
            'server': ['cloudflare'],
          },
        ),
      );

      await expectLater(() => dio.get('https://www.wenku8.cc/index.php'), throwsA(isA<Cloudflare403Exception>()));
    });

    test('rejects plain 403 from nginx as HttpStatusException', () async {
      final dio = _buildTestDio(
        (_) => ResponseBody.fromString(
          '<html><head><title>403 Forbidden</title></head><body>nginx</body></html>',
          403,
          headers: {
            'server': ['nginx'],
          },
        ),
      );

      try {
        await dio.get('https://www.wenku8.cc/index.php');
        fail('Expected HttpStatusException');
      } on HttpStatusException catch (e) {
        expect(e.statusCode, 403);
      }
    });

    test('rejects 429 with Retry-After as RateLimitException', () async {
      final dio = _buildTestDio(
        (_) => ResponseBody.fromString(
          'rate limited',
          429,
          headers: {
            'retry-after': ['30'],
          },
        ),
      );

      try {
        await dio.get('https://www.wenku8.cc/index.php');
        fail('Expected RateLimitException');
      } on RateLimitException catch (e) {
        expect(e.retryAfter, const Duration(seconds: 30));
      }
    });

    test('rejects 522 as ServiceUnavailableException', () async {
      final dio = _buildTestDio((_) => ResponseBody.fromString('connection timed out', 522));

      await expectLater(() => dio.get('https://www.wenku8.cc/index.php'), throwsA(isA<ServiceUnavailableException>()));
    });

    test('rejects 500 as HttpStatusException', () async {
      final dio = _buildTestDio((_) => ResponseBody.fromString('server error', 500));

      try {
        await dio.get('https://www.wenku8.cc/index.php');
        fail('Expected HttpStatusException');
      } on HttpStatusException catch (e) {
        expect(e.statusCode, 500);
      }
    });

    test('passes 200 through', () async {
      final dio = _buildTestDio((_) => ResponseBody.fromString('ok', 200));

      final response = await dio.get('https://www.wenku8.cc/index.php');
      expect(response.statusCode, 200);
    });
  });

  group('ApiService URL and Cookie helpers', () {
    test('appendCharsetQuery skips GBK and .cc node, appends big5 on .net without ?&', () {
      expect(
        ApiService.appendCharsetQuery('https://www.wenku8.net/index.php', CharsetType.gbk, node: Wenku8Node.wwwWenku8Net),
        'https://www.wenku8.net/index.php',
      );
      expect(
        ApiService.appendCharsetQuery('https://www.wenku8.cc/index.php', CharsetType.big5Hkscs, node: Wenku8Node.wwwWenku8Cc),
        'https://www.wenku8.cc/index.php',
      );
      expect(
        ApiService.appendCharsetQuery('https://www.wenku8.net/index.php', CharsetType.big5Hkscs, node: Wenku8Node.wwwWenku8Net),
        'https://www.wenku8.net/index.php?charset=big5',
      );
      expect(
        ApiService.appendCharsetQuery('https://www.wenku8.net/modules/article/toplist.php?sort=allvisit&page=1', CharsetType.big5Hkscs, node: Wenku8Node.wwwWenku8Net),
        'https://www.wenku8.net/modules/article/toplist.php?sort=allvisit&page=1&charset=big5',
      );
      expect(
        ApiService.appendCharsetQuery('https://www.wenku8.net/modules/article/search.php?searchtype=articlename&searchkey=Overlord&page=1', CharsetType.big5Hkscs, node: Wenku8Node.wwwWenku8Net),
        'https://www.wenku8.net/modules/article/search.php?searchtype=articlename&searchkey=Overlord&page=1&charset=big5',
      );
      expect(
        ApiService.appendCharsetQuery('https://www.wenku8.net/index.php?', CharsetType.big5Hkscs, node: Wenku8Node.wwwWenku8Net),
        'https://www.wenku8.net/index.php?charset=big5',
      );
    });

    test('encodeQueryComponent preserves unreserved ASCII and encodes space and CJK bytes', () {
      expect(ApiService.encodeQueryComponent('Overlord', CharsetType.gbk), 'Overlord');
      expect(ApiService.encodeQueryComponent('Re Zero', CharsetType.gbk), 'Re+Zero');
      expect(ApiService.encodeQueryComponent('文学', CharsetType.gbk), '%CE%C4%D1%A7');
    });

    test('isLoginRedirectUri detects redirects to login.php', () {
      expect(
        ApiService.isLoginRedirectUri(
          Uri.parse('https://www.wenku8.cc/index.php'),
          Uri.parse('https://www.wenku8.cc/login.php?jumpurl=http%3A%2F%2Fwww.wenku8.cc%2Findex.php'),
        ),
        isTrue,
      );
      expect(
        ApiService.isLoginRedirectUri(
          Uri.parse('https://www.wenku8.net/modules/article/search.php?searchtype=articlename'),
          Uri.parse('https://www.wenku8.net/book/1.htm'),
        ),
        isFalse,
      );
    });

    test('resolveRedirectUri handles relative, root-relative, and absolute locations', () {
      final base = Uri.parse('https://www.wenku8.cc/modules/article/search.php?searchtype=articlename');
      expect(ApiService.resolveRedirectUri(base, 'articleinfo.php?id=123').toString(), 'https://www.wenku8.cc/modules/article/articleinfo.php?id=123');
      expect(ApiService.resolveRedirectUri(base, '/book/123.htm').toString(), 'https://www.wenku8.cc/book/123.htm');
      expect(ApiService.resolveRedirectUri(base, 'https://www.wenku8.net/index.php').toString(), 'https://www.wenku8.net/index.php');
    });

    test('cookie parsing, merging, and filtering work properly', () {
      final parsed = ApiService.parseCookieHeader('jieqiUserInfo=abc%3D1; cf_clearance=xyz; __cf_bm=123; cf_chl_2=456; _cfuvid=789; jieqiVisitInfo=v=1');
      expect(parsed['jieqiUserInfo'], 'abc%3D1');
      expect(parsed['jieqiVisitInfo'], 'v=1');
      expect(parsed['cf_clearance'], 'xyz');

      final nonCf = ApiService.filterNonCloudflareCookies(parsed);
      expect(nonCf.keys, containsAll(['jieqiUserInfo', 'jieqiVisitInfo']));
      expect(nonCf.containsKey('cf_clearance'), isFalse);
      expect(nonCf.containsKey('__cf_bm'), isFalse);
      expect(nonCf.containsKey('cf_chl_2'), isFalse);
      expect(nonCf.containsKey('_cfuvid'), isFalse);

      final merged = ApiService.mergeCookies(nonCf, {'cf_clearance': 'fresh'});
      expect(merged['jieqiUserInfo'], 'abc%3D1');
      expect(merged['cf_clearance'], 'fresh');
    });
  });

  group('CacheQueueController', () {
    test('circuit breaker pauses queue on CloudflareChallengeException without hitting remaining tasks', () async {
      final downloader = _FakeChapterDownloaderService((taskId, aid, cid) async {
        await Future.delayed(const Duration(milliseconds: 20));
        throw CloudflareChallengeException(requestOptions: RequestOptions(path: '/reader.php'));
      });
      final queue = CacheQueueController(downloader: downloader, minDelay: const Duration(milliseconds: 50), maxJitter: Duration.zero);

      final t1 = ChapterCacheTask(uuid: '1_101', aid: '1', cid: '101', title: 'Ch 1');
      final t2 = ChapterCacheTask(uuid: '1_102', aid: '1', cid: '102', title: 'Ch 2');
      final t3 = ChapterCacheTask(uuid: '1_103', aid: '1', cid: '103', title: 'Ch 3');
      final t4 = ChapterCacheTask(uuid: '1_104', aid: '1', cid: '104', title: 'Ch 4');

      await queue.addTask(t1);
      await queue.addTask(t2);
      await queue.addTask(t3);

      await Future.delayed(const Duration(milliseconds: 120));

      // Adding another task while paused by circuit breaker must not restart downloads.
      await queue.addTask(t4);
      await Future.delayed(const Duration(milliseconds: 40));

      expect(downloader.requestedCids, ['101']);
      expect(t1.status, CacheStatus.paused);
      expect(t2.status, CacheStatus.pending);
      expect(t3.status, CacheStatus.pending);
      expect(t4.status, CacheStatus.pending);
      expect(queue.pauseReason.value, contains(cloudflareChallengeExceptionMessage));
      expect(queue.requiresVerification.value, isTrue);
    });

    test('spaces out consecutive tasks by minDelay', () async {
      final downloader = _FakeChapterDownloaderService((taskId, aid, cid) async => '/tmp/${aid}_$cid.txt');
      final queue = CacheQueueController(downloader: downloader, minDelay: const Duration(milliseconds: 150), maxJitter: Duration.zero);

      final t1 = ChapterCacheTask(uuid: '1_201', aid: '1', cid: '201', title: 'Ch 1');
      final t2 = ChapterCacheTask(uuid: '1_202', aid: '1', cid: '202', title: 'Ch 2');

      await queue.addTask(t1);
      await queue.addTask(t2);

      await Future.delayed(const Duration(milliseconds: 300));

      expect(downloader.requestedCids, ['201', '202']);
      expect(queue.tasks, isEmpty);
      expect(downloader.requestTimes.length, 2);
      final gap = downloader.requestTimes[1].difference(downloader.requestTimes[0]);
      expect(gap.inMilliseconds, greaterThanOrEqualTo(140));
    });
  });

  group('ImageUrlHelper', () {
    test('normalize upgrades http and resolves relative links', () {
      expect(ImageUrlHelper.normalize('http://img.wenku8.com/image/0/1/1s.jpg'), 'https://img.wenku8.com/image/0/1/1s.jpg');
      expect(ImageUrlHelper.normalize('//pic.777743.xyz/0/1/1/1.jpg'), 'https://pic.777743.xyz/0/1/1/1.jpg');
      expect(ImageUrlHelper.normalize('/pictures/0/1/1/1.jpg'), 'https://pic.wenku8.com/pictures/0/1/1/1.jpg');
    });

    test('fallbackCandidates builds ordered unique mirror URLs', () {
      expect(ImageUrlHelper.fallbackCandidates('https://pic.777743.xyz/0/1/24315/209296.jpg'), [
        'https://pic.777743.xyz/0/1/24315/209296.jpg',
        'https://pic.wenku8.com/0/1/24315/209296.jpg',
      ]);
      expect(ImageUrlHelper.fallbackCandidates('https://pic.wenku8.com/pictures/0/1/24315/209296.jpg'), [
        'https://pic.wenku8.com/pictures/0/1/24315/209296.jpg',
        'https://pic.777743.xyz/0/1/24315/209296.jpg',
      ]);
      expect(ImageUrlHelper.fallbackCandidates('http://img.wenku8.com/image/0/1/1s.jpg'), ['https://img.wenku8.com/image/0/1/1s.jpg']);
      expect(ImageUrlHelper.fallback('https://pic.777743.xyz/0/1/24315/209296.jpg'), 'https://pic.wenku8.com/0/1/24315/209296.jpg');
    });
  });

  group('Parser.getRecommend', () {
    test('returns empty list without throwing on login or empty HTML', () {
      expect(Parser.getRecommend(''), isEmpty);
      expect(Parser.getRecommend('<html><body><form action="/login.php"></form></body></html>'), isEmpty);
    });
  });
}
