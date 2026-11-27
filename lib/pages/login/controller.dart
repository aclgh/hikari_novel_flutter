import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:hikari_novel_flutter/main.dart';
import 'package:hikari_novel_flutter/models/common/wenku8_node.dart';
import 'package:hikari_novel_flutter/models/page_state.dart';
import 'package:hikari_novel_flutter/router/route_path.dart';
import 'package:hikari_novel_flutter/service/api_service.dart';

import '../../common/database/database.dart';
import '../../models/resource.dart';
import '../../parser/parser.dart';
import '../../service/db_service.dart';
import '../../service/local_storage_service.dart';

class LoginController extends GetxController {
  RxBool showLoading = true.obs;
  RxInt loadingProgress = 0.obs;
  final CookieManager cookieManager = CookieManager.instance(webViewEnvironment: webViewEnvironment);
  InAppWebViewController? inAppWebViewController;
  final GlobalKey webViewKey = GlobalKey();
  final InAppWebViewSettings settings = InAppWebViewSettings(
    isInspectable: kDebugMode,
    javaScriptEnabled: true,
    mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
  );
  RxString currentUrl = "".obs;

  Rx<PageState> pageState = PageState.success.obs;
  String errorMsg = "";

  bool _isSavingCookie = false;

  String get url => "${ApiService.instance.wenku8Node.node}/login.php";

  @override
  void onInit() {
    super.onInit();
    cookieManager.deleteAllCookies();
  }

  Future<void> saveCookie(WebUri uri) async {
    if (_isSavingCookie) return;
    showLoading.value = false;

    //存储cookie
    if (uri.toString().contains("wenku8") == true) {
      final node = ApiService.instance.wenku8Node;
      final Map<String, String> cookieMap = {};

      final uriCookies = await cookieManager.getCookies(url: uri);
      for (final c in uriCookies) {
        if (c.name.isNotEmpty) {
          cookieMap[c.name] = c.value?.toString() ?? "";
        }
      }

      final baseCookies = await cookieManager.getCookies(url: WebUri(node.node));
      for (final c in baseCookies) {
        if (c.name.isNotEmpty) {
          cookieMap.putIfAbsent(c.name, () => c.value?.toString() ?? "");
        }
      }

      final bool hasCookie = cookieMap.containsKey("jieqiUserInfo") && cookieMap.containsKey("jieqiVisitInfo");
      if (hasCookie) {
        _isSavingCookie = true;
        try {
          final rawUa = await inAppWebViewController?.evaluateJavascript(source: "navigator.userAgent");
          ApiService.instance.updateUserAgent(rawUa?.toString());
          await ApiService.instance.saveWebViewCookies(node: node, cookies: cookieMap, mergeWithExisting: false);

          await _getUserInfo();
          await _refreshBookshelf();
        } catch (e) {
          LocalStorageService.instance.clearAllCookies();
          await ApiService.instance.deleteCookie();

          final controller = inAppWebViewController;
          if (controller != null) {
            inAppWebViewController = null;
            controller.dispose(); //销毁webview，停止加载网页
          }

          errorMsg = e.toString();
          pageState.value = PageState.error;

          return;
        } finally {
          _isSavingCookie = false;
        }

        Get.offAllNamed(RoutePath.main);
      }
    }
  }

  Future<void> _getUserInfo() async {
    final data = await ApiService.instance.getUserInfo();
    switch (data) {
      case Success():
        LocalStorageService.instance.setUserInfo(Parser.getUserInfo(data.data));
      case Error():
        {
          throw data.error;
        }
    }
  }

  Future<void> _refreshBookshelf() async {
    await DBService.instance.deleteAllBookshelf();

    for (int index = 0; index < 6; index++) {
      await _insertAll(index);
      if (index < 5) {
        await Future.delayed(const Duration(milliseconds: 600));
      }
    }
  }

  Future<void> _insertAll(int index) async {
    final result = await ApiService.instance.getBookshelf(classId: index);
    switch (result) {
      case Success():
        {
          final bookshelf = Parser.getBookshelf(result.data, index);
          if (bookshelf.list.isNotEmpty) {
            final insertData = bookshelf.list.map((e) {
              return BookshelfEntityData(aid: e.aid, bid: e.bid, url: e.url, title: e.title, img: e.img, classId: bookshelf.classId.toString());
            });
            await DBService.instance.insertAllBookshelf(insertData);
          }
        }
      case Error():
        {
          throw result.error;
        }
    }
  }
}
