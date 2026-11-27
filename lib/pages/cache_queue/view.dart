import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../models/cache_status.dart';
import '../../models/chapter_cache_task.dart';
import '../../router/route_path.dart';
import 'controller.dart';

class CacheQueuePage extends StatelessWidget {
  CacheQueuePage({super.key});

  final controller = Get.put(CacheQueueController());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("view_cache_queue".tr),
        titleSpacing: 0,
        actions: [
          IconButton(icon: Icon(Icons.play_circle_outline), onPressed: () => controller.startAll()),
          IconButton(icon: Icon(Icons.pause_circle_outline), onPressed: () => controller.pauseAll()),
          IconButton(icon: Icon(Icons.delete_outline), onPressed: () => controller.clearAll()),
        ],
      ),
      body: Obx(() {
        final list = controller.tasks;
        final reason = controller.pauseReason.value;
        final needsVerify = controller.requiresVerification.value;
        return Column(
          children: [
            if (reason != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Card.filled(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.pause_circle_outline, color: Theme.of(context).colorScheme.onErrorContainer),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                "cache_queue_paused_by_cf".tr,
                                style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer, fontWeight: FontWeight.w500),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (needsVerify)
                              FilledButton.tonalIcon(
                                onPressed: () async {
                                  final ok = await Get.toNamed(RoutePath.cfVerify);
                                  if (ok == true) {
                                    controller.startAll();
                                  }
                                },
                                icon: const Icon(Icons.verified_user_outlined, size: 18),
                                label: Text("go_to_verify".tr),
                              ),
                            TextButton.icon(onPressed: controller.startAll, icon: const Icon(Icons.play_arrow, size: 18), label: Text("continue".tr)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Expanded(
              child: list.isEmpty
                  ? Center(child: Text("no_cache_task".tr))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (ctx, idx) {
                        final t = list[idx];
                        return Card.filled(
                          child: Column(
                            children: [
                              _buildTile(t),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 0),
                                child: t.progress >= 0 && t.progress <= 1 ? LinearProgressIndicator(value: t.progress) : LinearProgressIndicator(),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      }),
    );
  }

  Widget _buildTile(ChapterCacheTask t) {
    String subtitle = statusToString(t.status).tr;
    if (t.progress >= 0 && t.progress <= 1) {
      subtitle += " · ${(t.progress * 100).toStringAsFixed(0)}%";
    } else if (t.progress == -1) {
      subtitle += " · ${"unknownProgress".tr}";
    }

    return ListTile(
      isThreeLine: true,
      title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text("${"chapter".tr}id:${t.cid}\n$subtitle"),
      trailing: Wrap(
        spacing: 4,
        children: [
          if (t.status == CacheStatus.pending) IconButton(icon: Icon(Icons.play_arrow), onPressed: () => controller.resumeTask(t.uuid)),
          if (t.status == CacheStatus.downloading) IconButton(icon: Icon(Icons.pause), onPressed: () => controller.pauseTask(t.uuid)),
          if (t.status == CacheStatus.failed || t.status == CacheStatus.paused || t.status == CacheStatus.canceled)
            IconButton(icon: Icon(Icons.refresh), onPressed: () => controller.resumeTask(t.uuid)),
          IconButton(icon: Icon(Icons.delete), onPressed: () => controller.removeTask(t.uuid)),
        ],
      ),
    );
  }
}
