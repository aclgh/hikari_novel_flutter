import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:hikari_novel_flutter/main.dart';
import 'package:hikari_novel_flutter/models/common/wenku8_node.dart';
import 'package:hikari_novel_flutter/service/api_service.dart';
import 'package:hikari_novel_flutter/widgets/state_page.dart';

class CfVerifyController extends GetxController {
  RxBool showLoading = true.obs;
  RxInt loadingProgress = 0.obs;
  RxString currentUrl = "".obs;

  final CookieManager cookieManager = CookieManager.instance(webViewEnvironment: webViewEnvironment);
  InAppWebViewController? inAppWebViewController;
  final GlobalKey webViewKey = GlobalKey();
  final InAppWebViewSettings settings = InAppWebViewSettings(
    isInspectable: kDebugMode,
    javaScriptEnabled: true,
    mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
  );

  late final String initialUrl;
  late final Wenku8Node node;

  @override
  void onInit() {
    super.onInit();
    node = ApiService.instance.wenku8Node;
    final args = Get.arguments;
    final argUrl = args is Map ? args["url"] as String? : null;
    initialUrl = (argUrl != null && argUrl.isNotEmpty) ? argUrl : "${node.node}/index.php";
    currentUrl.value = initialUrl;
  }

  Future<void> completeVerification() async {
    final rawUa = await inAppWebViewController?.evaluateJavascript(source: "navigator.userAgent");
    ApiService.instance.updateUserAgent(rawUa?.toString());

    final Map<String, String> cookieMap = {};
    final baseCookies = await cookieManager.getCookies(url: WebUri(node.node));
    for (final c in baseCookies) {
      if (c.name.isNotEmpty) {
        cookieMap[c.name] = c.value?.toString() ?? "";
      }
    }

    final curr = currentUrl.value;
    final currUri = Uri.tryParse(curr);
    final baseUri = Uri.parse(node.node);
    if (currUri != null && currUri.host.toLowerCase() == baseUri.host.toLowerCase()) {
      final currCookies = await cookieManager.getCookies(url: WebUri(curr));
      for (final c in currCookies) {
        if (c.name.isNotEmpty) {
          cookieMap[c.name] = c.value?.toString() ?? "";
        }
      }
    }

    await ApiService.instance.saveWebViewCookies(node: node, cookies: cookieMap, mergeWithExisting: true);
    if (Get.context != null) {
      showSnackBar(message: "cf_verify_synced".tr, context: Get.context!);
    }
    Get.back(result: true);
  }
}
