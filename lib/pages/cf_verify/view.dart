import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:hikari_novel_flutter/main.dart';

import 'controller.dart';

class CfVerifyPage extends StatelessWidget {
  CfVerifyPage({super.key});

  final controller = Get.put(CfVerifyController());

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        leading: CloseButton(onPressed: () => Get.back(result: false)),
        title: Text("cf_verify_title".tr),
        actions: [
          IconButton(onPressed: () => controller.inAppWebViewController?.reload(), icon: const Icon(Icons.refresh), tooltip: "refresh_web_page".tr),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonalIcon(
              onPressed: controller.completeVerification,
              icon: const Icon(Icons.check, size: 18),
              label: Text("cf_verify_done".tr),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: colorScheme.secondaryContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.verified_user_outlined, size: 18, color: colorScheme.onSecondaryContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text("cf_verify_banner_tip".tr, style: TextStyle(fontSize: 13, color: colorScheme.onSecondaryContainer)),
                ),
              ],
            ),
          ),
          Obx(
            () => AnimatedContainer(
              curve: Curves.easeInOut,
              duration: const Duration(milliseconds: 350),
              height: controller.showLoading.value ? 4 : 0,
              child: LinearProgressIndicator(key: ValueKey(controller.loadingProgress.value), value: controller.loadingProgress / 100),
            ),
          ),
          Expanded(
            child: SafeArea(
              child: InAppWebView(
                key: controller.webViewKey,
                webViewEnvironment: webViewEnvironment,
                initialUrlRequest: URLRequest(url: WebUri(controller.initialUrl)),
                initialSettings: controller.settings,
                onWebViewCreated: (webController) {
                  controller.inAppWebViewController = webController;
                },
                onLoadStart: (webController, webUri) {
                  controller.currentUrl.value = webUri.toString();
                },
                onProgressChanged: (webController, progress) {
                  controller.showLoading.value = progress != 100;
                  controller.loadingProgress.value = progress;
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
