import 'dart:math';

import 'package:get/get.dart';

import '../../models/cache_status.dart';
import '../../models/chapter_cache_task.dart';
import '../../models/custom_exception.dart';
import '../../service/chapter_downloader_service.dart';
import '../../widgets/state_page.dart';

class CacheQueueController extends GetxService {
  final ChapterDownloaderService downloader;

  //可观察队列
  final RxList<ChapterCacheTask> tasks = <ChapterCacheTask>[].obs;

  //控制并发数量
  final int concurrency;
  final Duration minDelay;
  final Duration maxJitter;
  final Random _random = Random();

  //内部状态
  bool _isProcessing = false;
  DateTime? _lastTaskAt;
  final Map<String, Future> _running = {}; // taskId -> future

  final RxnString pauseReason = RxnString();
  final RxBool requiresVerification = false.obs;

  CacheQueueController({
    ChapterDownloaderService? downloader,
    this.concurrency = 1,
    this.minDelay = const Duration(milliseconds: 1500),
    this.maxJitter = const Duration(milliseconds: 1000),
  }) : downloader = downloader ?? Get.find<ChapterDownloaderService>();

  //添加任务，会自动去重（基于uuid）
  Future<void> addTask(ChapterCacheTask t) async {
    final idx = tasks.indexWhere((x) => x.uuid == t.uuid);
    if (idx != -1) {
      //已存在, 更新一些字段
      final old = tasks[idx];
      old.title = t.title;
      tasks[idx] = old;
    } else {
      tasks.add(t);
    }
    if (pauseReason.value == null) {
      startProcessing();
    }
  }

  Future<void> removeTask(String uuid) async {
    // 如果正在下载，先取消
    downloader.cancel(uuid);
    tasks.removeWhere((t) => t.uuid == uuid);
  }

  Future<void> startProcessing() async {
    if (_isProcessing) return;
    _isProcessing = true;
    _processLoop();
  }

  Future<void> _processLoop() async {
    try {
      while (_isProcessing) {
        // 启动新的任务直到并发限制
        if (_running.length >= concurrency) {
          if (_running.isNotEmpty) {
            await Future.any(_running.values);
          }
          continue;
        }

        // 找到下一个 pending 任务
        final hasPending = tasks.any((t) => t.status == CacheStatus.pending);
        if (!hasPending) {
          // 没有更多任务，停止循环
          break;
        }

        if (_lastTaskAt != null) {
          final jitterMs = maxJitter.inMilliseconds > 0 ? _random.nextInt(maxJitter.inMilliseconds + 1) : 0;
          final targetDelay = minDelay + Duration(milliseconds: jitterMs);
          final elapsed = DateTime.now().difference(_lastTaskAt!);
          if (elapsed < targetDelay) {
            await Future.delayed(targetDelay - elapsed);
            if (!_isProcessing) break;
          }
        }

        final next = tasks.where((t) => t.status == CacheStatus.pending).toList();
        if (next.isEmpty) {
          break;
        }

        final task = next.first;
        // 启动下载
        task.status = CacheStatus.downloading;
        task.progress = 0.0;
        // 确保 UI 更新
        tasks.refresh();

        final future = _runTask(task).whenComplete(() {
          _running.remove(task.uuid);
        });
        _running[task.uuid] = future;

        if (concurrency == 1) {
          await future;
          if (!_isProcessing) break;
        } else {
          // 小睡一下让 loop 再次评估并发
          await Future.delayed(const Duration(milliseconds: 100));
        }
      }
    } finally {
      _isProcessing = false;
    }
  }

  Future<void> _runTask(ChapterCacheTask task) async {
    try {
      await downloader.download(taskId: task.uuid, aid: task.aid, cid: task.cid);
      _lastTaskAt = DateTime.now();

      tasks.remove(task);
      tasks.refresh();
      task.onCompleted?.call(task.cid);
    } catch (e) {
      _lastTaskAt = DateTime.now();
      if (e.toString().contains('canceled')) {
        task.status = CacheStatus.canceled;
      } else if (isRateLimitOrBlockError(e)) {
        task.status = CacheStatus.paused;
        pauseReason.value = e.toString();
        requiresVerification.value = isCloudflareError(e);
        await pauseAll(keepReason: true);
        _showPausedSnackBar();
      } else {
        task.status = CacheStatus.failed;
      }
      tasks.refresh();
    }
  }

  void _showPausedSnackBar() {
    try {
      final ctx = Get.context;
      if (ctx != null) {
        showSnackBar(message: "cache_queue_paused_by_cf".tr, context: ctx);
      }
    } catch (_) {}
  }

  Future<void> pauseTask(String uuid) async {
    //无法精确暂停，只能取消并把状态标记为paused
    downloader.cancel(uuid);
    final idx = tasks.indexWhere((t) => t.uuid == uuid);
    if (idx != -1) {
      final t = tasks[idx];
      t.status = CacheStatus.paused;
      tasks[idx] = t;
    }
  }

  Future<void> resumeTask(String uuid) async {
    final idx = tasks.indexWhere((t) => t.uuid == uuid);
    if (idx != -1) {
      final t = tasks[idx];
      if (t.status == CacheStatus.paused || t.status == CacheStatus.failed || t.status == CacheStatus.canceled) {
        pauseReason.value = null;
        requiresVerification.value = false;
        _lastTaskAt = null;
        t.status = CacheStatus.pending;
        tasks[idx] = t;
        startProcessing(); // 确保会重新从头开始下载
      }
    }
  }

  Future<void> cancelTask(String uuid) async {
    downloader.cancel(uuid);
    final idx = tasks.indexWhere((t) => t.uuid == uuid);
    if (idx != -1) {
      final t = tasks[idx];
      t.status = CacheStatus.canceled;
      tasks[idx] = t;
    }
  }

  Future<void> startAll() async {
    pauseReason.value = null;
    requiresVerification.value = false;
    _lastTaskAt = null;
    for (var t in tasks) {
      if (t.status != CacheStatus.completed) t.status = CacheStatus.pending;
    }
    tasks.refresh();
    startProcessing();
  }

  Future<void> pauseAll({bool keepReason = false}) async {
    _isProcessing = false;
    if (!keepReason) {
      pauseReason.value = null;
      requiresVerification.value = false;
    }
    //取消 running
    for (var k in _running.keys.toList()) {
      downloader.cancel(k);
    }
    for (var t in tasks) {
      if (t.status == CacheStatus.downloading) t.status = CacheStatus.paused;
    }
    tasks.refresh();
  }

  Future<void> clearAll() async {
    await pauseAll();
    tasks.clear();
  }

  Future<void> reorder(int oldIndex, int newIndex) async {
    final list = tasks.toList();
    final item = list.removeAt(oldIndex);
    list.insert(newIndex, item);
    tasks.assignAll(list);
  }
}
