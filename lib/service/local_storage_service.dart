import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hikari_novel_flutter/hive_registrar.g.dart';
import 'package:hive_ce/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../models/common/language.dart';
import '../models/common/wenku8_node.dart';
import '../models/dual_page_mode.dart';
import '../models/reader_direction.dart';
import '../models/user_info.dart';

class LocalStorageService extends GetxService {
  static LocalStorageService get instance => Get.find<LocalStorageService>();

  late final Box<dynamic> _setting;
  late final Box<dynamic> _loginInfo;
  late final Box<dynamic> _reader;

  static const String kCookie = "cookie",
      kNodeCookies = "node_cookies",
      kUserAgent = "userAgent",
      kNovelDetailCacheTimes = "novelDetailCacheTimes",
      kUserInfo = "user_info",
      kLanguage = "language",
      kIsAutoCheckUpdate = "isAutoCheckUpdate",
      kWenku8Node = "wenku8Node",
      kIsDynamicColor = "isDynamicColor",
      kCustomColor = "customColor",
      kThemeMode = "themeMode",
      kIsRelativeTime = "isRelativeTime",
      kReaderDirection = "readerDirection",
      kReaderFontSize = "readerFontSize",
      kReaderLineSpacing = "readerLineSpacing",
      kReaderWakeLock = "readerWakeLock",
      kReaderLeftMargin = "readerLeftMargin",
      kReaderTopMargin = "readerTopMargin",
      kReaderRightMargin = "readerRightMargin",
      kReaderBottomMargin = "readerBottomMargin",
      kReaderDualPageMode = "readerDualPageMode",
      kReaderDualPageSpacing = "readerDualPageSpacing",
      kReaderImmersionMode = "readerImmersionMode",
      kReaderStatusBar = "readerStatusBar",
      kReaderDayBgColor = "readerDayBgColor",
      kReaderDayTextColor = "readerDayTextColor",
      kReaderNightBgColor = "readerNightBgColor",
      kReaderNightTextColor = "readerNightTextColor",
      kReaderDayBgImage = "readerDayBgImage",
      kReaderNightBgImage = "readerNightBgImage",
      kReaderTextFamily = "readerTextFamily",
      kReaderTextStyleFilePath = "readerTextStyleFilePath",
      kReaderPageTurningAnimation = "readerPageTurningAnimation",
      kReaderVolumeKeyPageTurning = "readerVolumeKeyPageTurning",
      kReaderTtsEnabled = "readerTtsEnabled",
      kReaderTtsEngine = "readerTtsEngine",
      kReaderTtsVoice = "readerTtsVoice",
      kReaderTtsRate = "readerTtsRate",
      kDevModeEnabled = "devModeEnabled",
      kReaderTtsPitch = "readerTtsPitch",
      kReaderTtsVolume = "readerTtsVolume",
      kReaderParaIndent = "readerParaIndent",
      kReaderParaSpacing = "readerParaSpacing",
      kReaderBottomStatusBarHorizontalSpacing = "readerBottomStatusBarHorizontalSpacing";

  Future<void> init() async {
    final Directory dir = await getApplicationSupportDirectory();
    final String path = dir.path;
    Hive.init("$path/hive");
    Hive.registerAdapters();
    _setting = await Hive.openBox("setting");
    _loginInfo = await Hive.openBox("loginInfo");
    _reader = await Hive.openBox("reader");
  }

  void setCookie(String? value) => _loginInfo.put(kCookie, value);

  String? getCookie() => _loginInfo.get(kCookie);

  String? getCookieForNode(Wenku8Node node) {
    final raw = _loginInfo.get(kNodeCookies);
    if (raw is Map) {
      final value = raw[node.name]?.toString();
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  void setCookieForNode(Wenku8Node node, String? value) {
    final raw = _loginInfo.get(kNodeCookies);
    final Map<String, String> map = raw is Map ? raw.map((k, v) => MapEntry(k.toString(), v.toString())) : <String, String>{};
    if (value == null || value.isEmpty) {
      map.remove(node.name);
    } else {
      map[node.name] = value;
    }
    _loginInfo.put(kNodeCookies, map);

    if (node == getWenku8Node()) {
      setCookie(value == null || value.isEmpty ? null : value);
    } else if (getCookie() == null && value != null && value.isNotEmpty) {
      setCookie(value);
    }
  }

  void clearAllCookies() {
    _loginInfo.put(kCookie, null);
    _loginInfo.put(kNodeCookies, <String, String>{});
  }

  String? getUserAgent() => _setting.get(kUserAgent);

  void setUserAgent(String? value) => _setting.put(kUserAgent, value);

  DateTime? getNovelDetailCacheTime(String aid) {
    final raw = _setting.get(kNovelDetailCacheTimes);
    if (raw is Map) {
      final ms = raw[aid];
      if (ms is int) {
        return DateTime.fromMillisecondsSinceEpoch(ms);
      }
    }
    return null;
  }

  void setNovelDetailCacheTime(String aid, DateTime time) {
    final raw = _setting.get(kNovelDetailCacheTimes);
    final Map<String, int> map = raw is Map
        ? raw.map((k, v) => MapEntry(k.toString(), v is int ? v : int.tryParse(v.toString()) ?? 0))
        : <String, int>{};
    map[aid] = time.millisecondsSinceEpoch;
    _setting.put(kNovelDetailCacheTimes, map);
  }

  void clearNovelDetailCacheTimes() => _setting.put(kNovelDetailCacheTimes, <String, int>{});

  void setUserInfo(UserInfo value) => _setting.put(kUserInfo, value);

  UserInfo? getUserInfo() => _setting.get(kUserInfo);

  void setIsAutoCheckUpdate(bool enabled) => _setting.put(kIsAutoCheckUpdate, enabled);

  bool getIsAutoCheckUpdate() => _setting.get(kIsAutoCheckUpdate, defaultValue: true);

  void setThemeMode(ThemeMode tm) => _setting.put(kThemeMode, tm.index);

  ThemeMode getThemeMode() => ThemeMode.values[_setting.get(kThemeMode, defaultValue: ThemeMode.system.index)];

  void setCustomColor(Color color) => _setting.put(kCustomColor, color.toARGB32());

  Color getCustomColor() => Color(_setting.get(kCustomColor, defaultValue: Colors.blue.toARGB32()));

  void setIsDynamicColor(bool enabled) => _setting.put(kIsDynamicColor, enabled);

  bool getIsDynamicColor() => _setting.get(kIsDynamicColor, defaultValue: true);

  void setIsRelativeTime(bool enabled) => _setting.put(kIsRelativeTime, enabled);

  bool getIsRelativeTime() => _setting.get(kIsRelativeTime, defaultValue: false);

  void setLanguage(Language value) => _setting.put(kLanguage, value.index);

  Language getLanguage() => Language.values[_setting.get(kLanguage, defaultValue: Language.followSystem.index)];

  void setWenku8Node(Wenku8Node value) => _setting.put(kWenku8Node, value.index);

  Wenku8Node getWenku8Node() => Wenku8Node.values[_setting.get(kWenku8Node, defaultValue: Wenku8Node.wwwWenku8Cc.index)];

  ReaderDirection getReaderDirection() => ReaderDirection.values[_reader.get(kReaderDirection, defaultValue: ReaderDirection.upToDown.index)];

  void setReaderDirection(ReaderDirection value) => _reader.put(kReaderDirection, value.index);

  double getReaderFontSize() => _reader.get(kReaderFontSize, defaultValue: 16.0);

  void setReaderFontSize(double value) => _reader.put(kReaderFontSize, value);

  double getReaderLineSpacing() => _reader.get(kReaderLineSpacing, defaultValue: 1.5);

  void setReaderLineSpacing(double value) => _reader.put(kReaderLineSpacing, value);

  bool getReaderWakeLock() => _reader.get(kReaderWakeLock, defaultValue: false);

  void setReaderWakeLock(bool enabled) => _reader.put(kReaderWakeLock, enabled);

  double getReaderLeftMargin() => _reader.get(kReaderLeftMargin, defaultValue: 20.0);

  void setReaderLeftMargin(double value) => _reader.put(kReaderLeftMargin, value);

  double getReaderTopMargin() => _reader.get(kReaderTopMargin, defaultValue: 20.0);

  void setReaderTopMargin(double value) => _reader.put(kReaderTopMargin, value);

  double getReaderRightMargin() => _reader.get(kReaderRightMargin, defaultValue: 20.0);

  void setReaderRightMargin(double value) => _reader.put(kReaderRightMargin, value);

  double getReaderBottomMargin() => _reader.get(kReaderBottomMargin, defaultValue: 20.0);

  void setReaderBottomMargin(double value) => _reader.put(kReaderBottomMargin, value);

  DualPageMode getReaderDualPageMode() => DualPageMode.values[_reader.get(kReaderDualPageMode, defaultValue: DualPageMode.auto.index)];

  void setReaderDualPageMode(DualPageMode value) => _reader.put(kReaderDualPageMode, value.index);

  double getReaderDualPageSpacing() => _reader.get(kReaderDualPageSpacing, defaultValue: 20.0);

  void setReaderDualPageSpacing(double value) => _reader.put(kReaderDualPageSpacing, value);

  bool getReaderImmersionMode() => _reader.get(kReaderImmersionMode, defaultValue: false);

  void setReaderImmersionMode(bool enabled) => _reader.put(kReaderImmersionMode, enabled);

  bool getReaderStatusBar() => _reader.get(kReaderStatusBar, defaultValue: true);

  void setReaderStatusBar(bool enabled) => _reader.put(kReaderStatusBar, enabled);

  String? getReaderTextFamily() => _reader.get(kReaderTextFamily, defaultValue: null);

  void setReaderTextFamily(String? value) => _reader.put(kReaderTextFamily, value);

  String? getReaderTextStyleFilePath() => _reader.get(kReaderTextStyleFilePath, defaultValue: null);

  void setReaderTextStyleFilePath(String? value) => _reader.put(kReaderTextStyleFilePath, value);

  bool getReaderPageTurningAnimation() => _reader.get(kReaderPageTurningAnimation, defaultValue: true);

  void setReaderPageTurningAnimation(bool enabled) => _reader.put(kReaderPageTurningAnimation, enabled);

  bool getReaderVolumeKeyPageTurning() => _reader.get(kReaderVolumeKeyPageTurning, defaultValue: false);

  void setReaderVolumeKeyPageTurning(bool enabled) => _reader.put(kReaderVolumeKeyPageTurning, enabled);

  Color? getReaderDayBgColor() {
    final result = _reader.get(kReaderDayBgColor, defaultValue: null);
    return result == null ? null : Color(result);
  }

  void setReaderDayBgColor(Color? value) => _reader.put(kReaderDayBgColor, value?.toARGB32());

  Color? getReaderDayTextColor() {
    final result = _reader.get(kReaderDayTextColor, defaultValue: null);
    return result == null ? null : Color(result);
  }

  void setReaderDayTextColor(Color? value) => _reader.put(kReaderDayTextColor, value?.toARGB32());

  Color? getReaderNightBgColor() {
    final result = _reader.get(kReaderNightBgColor, defaultValue: null);
    return result == null ? null : Color(result);
  }

  void setReaderNightBgColor(Color? value) => _reader.put(kReaderNightBgColor, value?.toARGB32());

  Color? getReaderNightTextColor() {
    final result = _reader.get(kReaderNightTextColor, defaultValue: null);
    return result == null ? null : Color(result);
  }

  void setReaderNightTextColor(Color? value) => _reader.put(kReaderNightTextColor, value?.toARGB32());

  String? getReaderDayBgImage() => _reader.get(kReaderDayBgImage, defaultValue: null);

  void setReaderDayBgImage(String? value) => _reader.put(kReaderDayBgImage, value);

  String? getReaderNightBgImage() => _reader.get(kReaderNightBgImage, defaultValue: null);

  void setReaderNightBgImage(String? value) => _reader.put(kReaderNightBgImage, value);

  bool getReaderTtsEnabled() => _reader.get(kReaderTtsEnabled, defaultValue: false);

  void setReaderTtsEnabled(bool enabled) => _reader.put(kReaderTtsEnabled, enabled);

  String? getReaderTtsEngine() => _reader.get(kReaderTtsEngine);

  void setReaderTtsEngine(String? value) => _reader.put(kReaderTtsEngine, value);

  Map<String, String>? getReaderTtsVoice() {
    final v = _reader.get(kReaderTtsVoice);
    if (v is Map) {
      return v.map((k, val) => MapEntry(k.toString(), val.toString()));
    }
    return null;
  }

  void setReaderTtsVoice(Map<String, String>? value) => _reader.put(kReaderTtsVoice, value);

  double getReaderTtsRate() => _reader.get(kReaderTtsRate, defaultValue: 0.5);

  void setReaderTtsRate(double value) => _reader.put(kReaderTtsRate, value);

  double getReaderTtsPitch() => _reader.get(kReaderTtsPitch, defaultValue: 1.0);

  void setReaderTtsPitch(double value) => _reader.put(kReaderTtsPitch, value);

  double getReaderTtsVolume() => _reader.get(kReaderTtsVolume, defaultValue: 1.0);

  void setReaderTtsVolume(double value) => _reader.put(kReaderTtsVolume, value);

  bool getDevModeEnabled() => _setting.get(kDevModeEnabled, defaultValue: false);

  void setDevModeEnabled(bool value) => _setting.put(kDevModeEnabled, value);

  int getReaderParaIndent() => _reader.get(kReaderParaIndent, defaultValue: 1);

  void setReaderParaIndent(int value) => _reader.put(kReaderParaIndent, value);

  int getReaderParaSpacing() => _reader.get(kReaderParaSpacing, defaultValue: 25);

  void setReaderParaSpacing(int value) => _reader.put(kReaderParaSpacing, value);

  int getReaderBottomStatusBarHorizontalSpacing() => _reader.get(kReaderBottomStatusBarHorizontalSpacing, defaultValue: 25);

  void setReaderBottomStatusBarHorizontalSpacing(int value) => _reader.put(kReaderBottomStatusBarHorizontalSpacing, value);
}
