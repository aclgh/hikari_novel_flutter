import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:cookie_jar/cookie_jar.dart' as ckjar;
import 'package:dio/dio.dart';
import 'package:dio_cookie_manager/dio_cookie_manager.dart';
import 'package:enough_convert/enough_convert.dart';
import 'package:get/get.dart' hide Response;
import 'package:hikari_novel_flutter/common/constants.dart';
import 'package:hikari_novel_flutter/common/extension.dart';
import 'package:hikari_novel_flutter/models/common/charset_type.dart';
import 'package:hikari_novel_flutter/models/common/language.dart';
import 'package:hikari_novel_flutter/models/common/wenku8_node.dart';
import 'package:hikari_novel_flutter/models/custom_exception.dart';
import 'package:hikari_novel_flutter/models/resource.dart';
import 'package:path_provider/path_provider.dart';

import '../common/log.dart';
import 'local_storage_service.dart';

class ApiService extends GetxService {
  static ApiService get instance => Get.find<ApiService>();

  Wenku8Node get wenku8Node => LocalStorageService.instance.getWenku8Node();

  final _ApiClient _client = _ApiClient();

  Dio get dio => _client.dio;

  String get currentUserAgent => _client.currentUserAgent;

  Map<String, String> get imageHeaders => {"User-Agent": currentUserAgent};

  Future<void> init() => _client.init();

  Future<void> initCookie() => _client.initCookie();

  Future<void> deleteCookie() => _client.deleteCookie();

  void updateUserAgent(String? rawUa) => _client.updateUserAgent(rawUa);

  Future<void> saveWebViewCookies({required Wenku8Node node, required Map<String, String> cookies, bool mergeWithExisting = true}) =>
      _client.saveWebViewCookies(node: node, cookies: cookies, mergeWithExisting: mergeWithExisting);

  Future<Response<dynamic>> followRedirects(
    Response<dynamic> response, {
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
    int maxRedirects = 5,
  }) => _client.followRedirects(response, cancelToken: cancelToken, onReceiveProgress: onReceiveProgress, maxRedirects: maxRedirects);

  Language get _language => LocalStorageService.instance.getLanguage();

  CharsetType get charsetType {
    if (_language == Language.followSystem) {
      if (Get.deviceLocale == Locale("zh", "CN")) {
        return CharsetType.gbk;
      } else if (Get.deviceLocale == Locale("zh", "TW")) {
        return CharsetType.big5Hkscs;
      } else {
        return CharsetType.gbk;
      }
    }
    return switch (_language) {
      Language.simplifiedChinese => CharsetType.gbk,
      Language.traditionalChinese => CharsetType.big5Hkscs,
      _ => CharsetType.gbk,
    };
  }

  /// `.cc` 节点服务端禁止附加任何 `charset=` 参数且默认返回 GBK。
  CharsetType get effectiveCharsetType => wenku8Node == Wenku8Node.wwwWenku8Cc ? CharsetType.gbk : charsetType;

  /// Only appends `charset=big5` on non-`.cc` nodes; GBK is the server default.
  static String appendCharsetQuery(String url, CharsetType charsetType, {Wenku8Node? node}) {
    if (node == Wenku8Node.wwwWenku8Cc || charsetType == CharsetType.gbk) {
      return url;
    }
    final separator = !url.contains("?")
        ? "?"
        : (url.endsWith("?") || url.endsWith("&"))
        ? ""
        : "&";
    return "$url${separator}charset=big5";
  }

  static String encodeQueryComponent(String input, CharsetType charsetType) {
    final List<int> bytes = switch (charsetType) {
      CharsetType.gbk => GbkEncoder().convert(input),
      CharsetType.big5Hkscs => Big5Encoder().convert(input),
    };
    final buffer = StringBuffer();
    for (final b in bytes) {
      if ((b >= 0x41 && b <= 0x5A) || // A-Z
          (b >= 0x61 && b <= 0x7A) || // a-z
          (b >= 0x30 && b <= 0x39) || // 0-9
          b == 0x2D || // -
          b == 0x2E || // .
          b == 0x5F || // _
          b == 0x7E) {
        // ~
        buffer.writeCharCode(b);
      } else if (b == 0x20) {
        buffer.write('+');
      } else {
        buffer.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return buffer.toString();
  }

  static Uri resolveRedirectUri(Uri baseUri, String location) => baseUri.resolve(location);

  static bool isLoginRedirectUri(Uri requestUri, Uri redirectUri) {
    return redirectUri.path.toLowerCase().endsWith('/login.php') && !requestUri.path.toLowerCase().endsWith('/login.php');
  }

  static Map<String, String> parseCookieHeader(String? raw) {
    if (raw == null || raw.trim().isEmpty) return {};
    final Map<String, String> result = {};
    for (final part in raw.split(';')) {
      final trimmed = part.trim();
      final eqIndex = trimmed.indexOf('=');
      if (eqIndex <= 0) continue;
      final key = trimmed.substring(0, eqIndex).trim();
      final value = trimmed.substring(eqIndex + 1).trim();
      if (key.isNotEmpty) {
        result[key] = value;
      }
    }
    return result;
  }

  static String formatCookieHeader(Map<String, String> cookies) {
    return cookies.entries.where((e) => e.key.trim().isNotEmpty).map((e) => "${e.key.trim()}=${e.value}").join('; ');
  }

  static Map<String, String> mergeCookies(Map<String, String> base, Map<String, String> incoming) {
    return <String, String>{...base, ...incoming};
  }

  static Map<String, String> filterNonCloudflareCookies(Map<String, String> cookies) {
    final Map<String, String> filtered = {};
    for (final entry in cookies.entries) {
      final lower = entry.key.trim().toLowerCase();
      if (lower == 'cf_clearance' || lower == '__cf_bm' || lower == '_cfuvid' || lower.startsWith('cf_chl_')) {
        continue;
      }
      filtered[entry.key] = entry.value;
    }
    return filtered;
  }

  static Duration? parseRetryAfter(String? headerValue) {
    if (headerValue == null) return null;
    final seconds = int.tryParse(headerValue.trim());
    if (seconds != null && seconds >= 0) {
      return Duration(seconds: seconds);
    }
    return null;
  }

  /// 根据排名获取小说列表
  /// - [ranking] 排行榜种类
  /// - [index] 第几页
  Future<Resource> getNovelByRanking({required String ranking, required int index}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/toplist.php?sort=$ranking&page=$index";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 根据分类获取小说列表
  /// - [category] 小说的分类，即tag
  /// - [sort] 按什么排序
  /// - [index] 第几页
  Future<Resource> getNovelByCategory({required String category, required String sort, required int index}) {
    final node = wenku8Node;
    final charset = effectiveCharsetType;
    final encodedCategory = encodeQueryComponent(category, charset);
    final String url = "${node.node}/modules/article/tags.php?t=$encodedCategory&v=$sort&page=$index";
    return _client.get(url, charsetType: charset, node: node);
  }

  /// 获取小说信息
  /// - [aid] 小说的id
  Future<Resource> getNovelDetail({required String aid}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/articleinfo.php?id=$aid";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 获取小说的章节目录
  /// - [aid] 小说的id
  Future<Resource> getCatalogue({required String aid}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/reader.php?aid=$aid";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 加入书库
  /// - [aid] 小说的id
  Future<Resource> addNovel({required String aid}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/addbookcase.php?bid=$aid";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 移出书库
  /// - [delid] 该书在书架中的id，即bid
  Future<Resource> removeNovel({required String delid}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/bookcase.php?delid=$delid";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 从列表移出书库
  /// - [list] 要删除的书籍列表
  /// - [classId] 要将这些书从哪个书架中删除
  Future<Resource> removeNovelFromList({required List<String> list, required int classId}) {
    final String url = "${wenku8Node.node}/modules/article/bookcase.php";
    final Map<String, dynamic> params = {"checkid[]": list, "classlist": classId, "checkall": "checkall", "newclassid": -1, "classid": classId};
    return _client.postForm(url, data: params, charsetType: effectiveCharsetType);
  }

  /// 移动到其它书架
  /// - [list] 要移动的书籍列表
  /// - [classId] 要将这些书从哪个书架中移出
  /// - [newClassId] 要将这些书移动到那个书架中
  Future<Resource> moveNovelToOther({required List<String> list, required int classId, required int newClassId}) {
    final String url = "${wenku8Node.node}/modules/article/bookcase.php";
    final Map<String, dynamic> params = {"checkid[]": list, "classlist": classId, "checkall": "checkall", "newclassid": newClassId, "classid": classId};
    return _client.postForm(url, data: params, charsetType: effectiveCharsetType);
  }

  /// 获取书架
  /// - [classId] 要获取的书架编号
  Future<Resource> getBookshelf({required int classId}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/bookcase.php?classid=$classId";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 获取其它用户收藏的书籍
  /// - [uid] 该用户的id
  Future<Resource> getBookshelfFromUser({required String uid}) {
    final node = wenku8Node;
    final String url = "${node.node}/userpage.php?uid=$uid";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 获取评论区
  /// - [aid] 该评论区所属的书籍的id
  /// - [index] 第几页
  Future<Resource> getComment({required String aid, required int index}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/reviews.php?aid=$aid&page=$index";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 获取回复
  /// - [rid] 该回复的id
  /// - [index] 第几页
  Future<Resource> getReply({required String rid, required int index}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/reviewshow.php?rid=$rid&page=$index";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 获取推荐页
  Future<Resource> getRecommend() {
    final node = wenku8Node;
    final String url = "${node.node}/index.php";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 为小说投票
  /// - [aid] 被投票的小说的id
  Future<Resource> novelVote({required String aid}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/uservote.php?id=$aid";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 根据标题搜索小说
  /// - [title] 标题关键字
  /// - [index] 第几页
  Future<Resource> searchNovelByTitle({required String title, required int index}) {
    final node = wenku8Node;
    final charset = effectiveCharsetType;
    final encodedTitle = encodeQueryComponent(title, charset);
    final String url = "${node.node}/modules/article/search.php?searchtype=articlename&searchkey=$encodedTitle&page=$index";
    return _client.get(url, charsetType: charset, node: node);
  }

  /// 根据作者搜索小说
  /// - [author] 作者关键字
  /// - [index] 第几页
  Future<Resource> searchNovelByAuthor({required String author, required int index}) {
    final node = wenku8Node;
    final charset = effectiveCharsetType;
    final encodedAuthor = encodeQueryComponent(author, charset);
    final String url = "${node.node}/modules/article/search.php?searchtype=author&searchkey=$encodedAuthor&page=$index";
    return _client.get(url, charsetType: charset, node: node);
  }

  /// 获取用户信息
  Future<Resource> getUserInfo() {
    final node = wenku8Node;
    final String url = "${node.node}/userdetail.php";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 获取已完结小说的列表
  /// - [index] 第几页
  Future<Resource> getCompletionNovel({required int index}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/articlelist.php?fullflag=1&page=$index";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 发表书评
  /// - [aid] 书号
  /// - [title] 书评的标题
  /// - [content] 书评的内容
  Future<Resource> sendComment({required String aid, required String title, required String content}) {
    final String url = "${wenku8Node.node}/modules/article/reviews.php?aid=$aid";
    final charset = effectiveCharsetType;

    String submit;
    switch (charset) {
      case CharsetType.gbk:
        submit = GbkEncoder().convert("发表书评").map((b) => '%${b.toRadixString(16).padLeft(2, '0').toUpperCase()}').join();
        title = title.gbkUrlEncodingIfNotAscii();
        content = content.gbkUrlEncodingIfNotAscii();
      case CharsetType.big5Hkscs:
        submit = Big5Encoder().convert("發表書評").map((b) => '%${b.toRadixString(16).padLeft(2, '0').toUpperCase()}').join();
        title = title.big5UrlEncodingIfNotAscii();
        content = content.big5UrlEncodingIfNotAscii();
    }
    //加上url编码的空格，即"+"
    submit = "+$submit+";

    final String params = "ptitle=$title&pcontent=$content&Submit=$submit";
    return _client.postForm(url, data: params, charsetType: charset);
  }

  /// 发表回复
  /// - [aid] 书号
  /// - [rid] 要回复的书评id
  /// - [content] 回复的内容
  Future<Resource> sendReply({required String aid, required String rid, required String content}) {
    final String url = "${wenku8Node.node}/modules/article/reviewshow.php?rid=$rid&aid=$aid";
    final charset = effectiveCharsetType;

    String submit;
    switch (charset) {
      case CharsetType.gbk:
        submit = GbkEncoder().convert("发表书评").map((b) => '%${b.toRadixString(16).padLeft(2, '0').toUpperCase()}').join();
        content = content.gbkUrlEncodingIfNotAscii();
      case CharsetType.big5Hkscs:
        submit = Big5Encoder().convert("發表書評").map((b) => '%${b.toRadixString(16).padLeft(2, '0').toUpperCase()}').join();
        content = content.big5UrlEncodingIfNotAscii();
    }
    //加上url编码的空格，即"+"
    submit = "+$submit+";

    final String params = "pcontent=$content&Submit=$submit";

    return _client.postForm(url, data: params, charsetType: charset);
  }

  /// 获取小说章节内容
  /// - [aid] 小说id
  /// - [cid] 章节id
  Future<Resource> getNovelContent({required String aid, required String cid}) {
    final node = wenku8Node;
    final String url = "${node.node}/modules/article/reader.php?aid=$aid&cid=$cid";
    return _client.get(url, charsetType: effectiveCharsetType, node: node);
  }

  /// 获取Github上面的最新版本
  Future<Resource> fetchLatestRelease() {
    return _client.getCommonData(kLatestUrl);
  }
}

class _ApiClient {
  ckjar.CookieJar _cookieJar = ckjar.CookieJar();
  Dio? _dio;

  Dio get dio => _dio ??= _createDio();

  String get currentUserAgent {
    final saved = LocalStorageService.instance.getUserAgent();
    if (saved != null && saved.trim().isNotEmpty) {
      return saved.trim();
    }
    return kUserAgent["User-Agent"]!;
  }

  Dio _createDio() {
    return Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 20),
          headers: {
            "User-Agent": currentUserAgent,
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "zh-CN,zh;q=0.9,zh-TW;q=0.8,en;q=0.7",
          },
          responseType: ResponseType.bytes,
          followRedirects: false,
          validateStatus: (status) => status != null,
        ),
      )
      ..interceptors.add(CookieManager(_cookieJar))
      ..interceptors.add(CloudflareInterceptor());
  }

  Future<void> init() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _cookieJar = ckjar.PersistCookieJar(storage: ckjar.FileStorage("${dir.path}/cookies"));
    } catch (e) {
      Log.e("Init PersistCookieJar failed, fallback to memory CookieJar: $e");
      _cookieJar = ckjar.CookieJar();
    }
    _dio = _createDio();
    await initCookie();
  }

  void updateUserAgent(String? rawUa) {
    if (rawUa == null) return;
    var ua = rawUa.trim();
    if (ua.length >= 2 && ((ua.startsWith('"') && ua.endsWith('"')) || (ua.startsWith("'") && ua.endsWith("'")))) {
      ua = ua.substring(1, ua.length - 1).trim();
    }
    if (ua.isEmpty || ua == "null" || ua == "undefined") return;
    LocalStorageService.instance.setUserAgent(ua);
    dio.options.headers["User-Agent"] = ua;
  }

  Future<void> initCookie() async {
    final legacyRaw = LocalStorageService.instance.getCookie();
    final legacyNonCf = ApiService.filterNonCloudflareCookies(ApiService.parseCookieHeader(legacyRaw));

    for (final node in Wenku8Node.values) {
      final nodeRaw = LocalStorageService.instance.getCookieForNode(node);
      final Map<String, String> cookieMap = (nodeRaw != null && nodeRaw.isNotEmpty) ? ApiService.parseCookieHeader(nodeRaw) : legacyNonCf;
      if (cookieMap.isEmpty) continue;

      final cookies = <ckjar.Cookie>[];
      for (final e in cookieMap.entries) {
        try {
          cookies.add(ckjar.Cookie(e.key, e.value));
        } catch (_) {}
      }
      if (cookies.isNotEmpty) {
        await _cookieJar.saveFromResponse(Uri.parse(node.node), cookies);
      }
    }
  }

  Future<void> saveWebViewCookies({required Wenku8Node node, required Map<String, String> cookies, bool mergeWithExisting = true}) async {
    Map<String, String> finalMap = Map<String, String>.from(cookies);
    if (mergeWithExisting) {
      final existingRaw = LocalStorageService.instance.getCookieForNode(node);
      final Map<String, String> existingMap = (existingRaw != null && existingRaw.isNotEmpty)
          ? ApiService.parseCookieHeader(existingRaw)
          : ApiService.filterNonCloudflareCookies(ApiService.parseCookieHeader(LocalStorageService.instance.getCookie()));
      finalMap = ApiService.mergeCookies(existingMap, finalMap);
    }

    final formatted = ApiService.formatCookieHeader(finalMap);
    LocalStorageService.instance.setCookieForNode(node, formatted);

    final jarCookies = <ckjar.Cookie>[];
    for (final e in finalMap.entries) {
      try {
        jarCookies.add(ckjar.Cookie(e.key, e.value));
      } catch (_) {}
    }
    if (jarCookies.isNotEmpty) {
      await _cookieJar.saveFromResponse(Uri.parse(node.node), jarCookies);
    }
  }

  Future<void> deleteCookie() => _cookieJar.deleteAll();

  Future<Resource> getCommonData(String url) async {
    try {
      final response = await Dio(BaseOptions(headers: kUserAgent)).get(url);
      return Success(response.data);
    } catch (e) {
      return Error(e.toString());
    }
  }

  Future<Resource> get(String url, {required CharsetType charsetType, Wenku8Node? node}) async {
    try {
      final targetUrl = ApiService.appendCharsetQuery(url, charsetType, node: node);
      Log.d("$targetUrl ${charsetType.name}");
      final response = await dio.get(targetUrl);
      final finalResponse = await followRedirects(response);
      final raw = finalResponse.data as Uint8List;
      late String decodedHtml;
      switch (charsetType) {
        case CharsetType.gbk:
          decodedHtml = GbkDecoder().convert(raw);
        case CharsetType.big5Hkscs:
          decodedHtml = Big5Decoder().convert(raw);
      }
      return Success(decodedHtml);
    } catch (e) {
      Log.e(e.toString());
      return Error(e.toString());
    }
  }

  Future<Response<dynamic>> followRedirects(
    Response<dynamic> response, {
    CancelToken? cancelToken,
    ProgressCallback? onReceiveProgress,
    int maxRedirects = 5,
  }) async {
    Response<dynamic> current = response;
    int redirectCount = 0;
    while (current.statusCode != null && current.statusCode! >= 300 && current.statusCode! < 400 && redirectCount < maxRedirects) {
      final location = current.headers.value('location');
      if (location == null || location.trim().isEmpty) {
        break;
      }
      final nextUri = ApiService.resolveRedirectUri(current.requestOptions.uri, location.trim());
      if (ApiService.isLoginRedirectUri(current.requestOptions.uri, nextUri)) {
        throw LoginRequiredException(requestOptions: current.requestOptions, response: current);
      }
      Log.d("Redirect (${current.statusCode}) -> $nextUri");
      current = await dio.getUri(nextUri, cancelToken: cancelToken, onReceiveProgress: onReceiveProgress);
      redirectCount++;
    }
    return current;
  }

  Future<Resource> postForm(String url, {required Object? data, required CharsetType charsetType}) async {
    try {
      final response = await dio.post(
        url,
        data: data,
        options: Options(contentType: Headers.formUrlEncodedContentType),
      );
      final finalResponse = await followRedirects(response);
      final raw = finalResponse.data as Uint8List;
      String decodedHtml;
      switch (charsetType) {
        case CharsetType.gbk:
          decodedHtml = GbkCodec().decode(raw);
        case CharsetType.big5Hkscs:
          decodedHtml = Big5Codec().decode(raw);
      }
      return Success(decodedHtml);
    } catch (e) {
      Log.e(e.toString());
      return Error(e.toString());
    }
  }
}

class CloudflareInterceptor extends Interceptor {
  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    final statusCode = response.statusCode;

    final cfMitigated = response.headers.value('cf-mitigated')?.toLowerCase() ?? '';
    if (cfMitigated.contains('challenge')) {
      handler.reject(CloudflareChallengeException(requestOptions: response.requestOptions, response: response));
      return;
    }

    if (statusCode == 403 || statusCode == 503) {
      final server = response.headers.value('server')?.toLowerCase() ?? '';
      if (server.contains('cloudflare')) {
        final snippet = _extractBodySnippet(response.data).toLowerCase();
        if (snippet.contains('cf-chl-') || snippet.contains('/cdn-cgi/challenge-platform') || snippet.contains('just a moment...')) {
          handler.reject(CloudflareChallengeException(requestOptions: response.requestOptions, response: response));
          return;
        }
      }
    }

    if (statusCode == 429) {
      final retryAfter = ApiService.parseRetryAfter(response.headers.value('retry-after'));
      handler.reject(RateLimitException(requestOptions: response.requestOptions, response: response, retryAfter: retryAfter));
      return;
    }

    if (statusCode == 403) {
      final server = response.headers.value('server')?.toLowerCase() ?? '';
      final cfRay = response.headers.value('cf-ray') ?? '';
      final isCf = server.contains('cloudflare') || cfRay.isNotEmpty;
      if (isCf) {
        handler.reject(Cloudflare403Exception(requestOptions: response.requestOptions, response: response));
      } else {
        handler.reject(HttpStatusException(requestOptions: response.requestOptions, statusCode: 403, response: response));
      }
      return;
    }

    if (statusCode == 503 || (statusCode != null && statusCode >= 520 && statusCode <= 529)) {
      handler.reject(ServiceUnavailableException(requestOptions: response.requestOptions, response: response));
      return;
    }

    if (statusCode != null && statusCode >= 400) {
      handler.reject(HttpStatusException(requestOptions: response.requestOptions, statusCode: statusCode, response: response));
      return;
    }

    handler.next(response);
  }

  String _extractBodySnippet(dynamic data) {
    if (data == null) return '';
    if (data is List<int>) {
      final slice = data.length > 65536 ? data.sublist(0, 65536) : data;
      return utf8.decode(slice, allowMalformed: true);
    }
    return data.toString();
  }
}
