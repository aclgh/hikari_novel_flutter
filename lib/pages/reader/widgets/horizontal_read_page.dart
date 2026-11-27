import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../widgets/wenku8_network_image.dart';
import '../reader_window_helper.dart';
import 'paper_curl_pager.dart';

class _PaginatedChapter {
  final String cid;
  final String title;
  final List<Page> pages;
  final List<String> images;

  const _PaginatedChapter({
    required this.cid,
    required this.title,
    required this.pages,
    required this.images,
  });

  int spreadCount(bool isDualPage) {
    if (isDualPage) {
      return (pages.length / 2).ceil();
    }
    return pages.length;
  }
}

class HorizontalReadPage extends StatefulWidget {
  final String text;
  final List<String> images;
  final String chapterId;
  final String chapterTitle;
  final ChapterSnapshot? prevChapter;
  final ChapterSnapshot? nextChapter;
  final int initIndex;
  final ChapterStartAnchor initialAnchor;
  final VoidCallback? onAnchorConsumed;
  final void Function(int delta, String targetCid, int targetLocalIndex)? onSwitchChapter;
  final EdgeInsets padding;
  final TextStyle style;
  final PageController controller;
  final bool reverse;
  final bool isDualPage;
  final double dualPageSpacing;
  final bool pageTurningAnimation;
  final int paraSpacing;
  final int paraIndent;
  final PaperCurlPagerController? paperCurlController;
  final Widget? pageFooter;
  final Widget Function(String title, int localIndex, int localTotal)? pageFooterBuilder;
  final Color? backgroundColor;
  final Color? backsideColor;
  final Function(int index, int max) onPageChanged;
  final Function(int index) onViewImage;
  final VoidCallback? onCenterTap;
  final VoidCallback? onLeftTap;
  final VoidCallback? onRightTap;
  final VoidCallback? onReachStart;
  final VoidCallback? onReachEnd;

  const HorizontalReadPage(
    this.text,
    this.images, {
    this.chapterId = "",
    this.chapterTitle = "",
    this.prevChapter,
    this.nextChapter,
    required this.initIndex,
    this.initialAnchor = ChapterStartAnchor.start,
    this.onAnchorConsumed,
    this.onSwitchChapter,
    required this.padding,
    required this.style,
    required this.controller,
    this.reverse = false,
    required this.isDualPage,
    required this.dualPageSpacing,
    this.pageTurningAnimation = false,
    required this.paraSpacing,
    required this.paraIndent,
    this.paperCurlController,
    this.pageFooter,
    this.pageFooterBuilder,
    this.backgroundColor,
    this.backsideColor,
    this.onCenterTap,
    this.onLeftTap,
    this.onRightTap,
    this.onReachStart,
    this.onReachEnd,
    required this.onPageChanged,
    required this.onViewImage,
    super.key,
  });

  @override
  State<HorizontalReadPage> createState() => HorizontalReadPageState();
}

class HorizontalReadPageState extends State<HorizontalReadPage> with WidgetsBindingObserver {
  static const int _maxPaginatedCacheSize = 12;

  final Map<String, _PaginatedChapter> _paginatedCache = {};
  final Set<String> _inFlightPaginations = {};

  _PaginatedChapter? _prevData;
  _PaginatedChapter? _currentData;
  _PaginatedChapter? _nextData;

  _PaginatedChapter? _pendingPrevData;
  _PaginatedChapter? _pendingNextData;
  bool _clearPendingPrev = false;
  bool _clearPendingNext = false;

  String _activeChapterId = "";
  String _loadedText = "";
  List<String> _loadedImages = const [];

  int _slotIndex = 0;
  int _windowVersion = 0;
  int _layoutGeneration = 0;
  int _pendingTargetLocalIndex = 0;
  ChapterStartAnchor _pendingAnchor = ChapterStartAnchor.start;

  bool _suppressPageViewChanged = false;
  bool _isPageViewScrolling = false;

  TextStyle textStyle = const TextStyle();
  double fontHeight = 16.0;
  EdgeInsets padding = EdgeInsets.zero;
  late Size lastSize;

  double pageWidth = 0;
  double pageHeight = 0;

  late String _lastLayoutSig;

  String get _effectiveCurrentCid => widget.chapterId.isNotEmpty
      ? widget.chapterId
      : '__anon_${widget.text.hashCode}_${widget.images.length}';

  int get _currentCount => _currentData?.spreadCount(widget.isDualPage) ?? 0;

  int get _prevCount => _currentData == null ? 0 : (_prevData?.spreadCount(widget.isDualPage) ?? 0);

  int get _nextCount => _currentData == null ? 0 : (_nextData?.spreadCount(widget.isDualPage) ?? 0);

  int _pageCount() => ReaderWindowHelper.totalSlots(
    prevCount: _prevCount,
    currentCount: _currentCount,
    nextCount: _nextCount,
  );

  int get _safePageCount => _pageCount() <= 0 ? 0 : _pageCount() - 1;

  int _clampPageIndex(int value) => (value.clamp(0, _safePageCount) as num).toInt();

  int _clampPageIndexForCount(int value, int pageCount) {
    if (pageCount <= 0) return 0;
    return (value.clamp(0, pageCount - 1) as num).toInt();
  }

  int _currentLocalIndex() {
    final res = ReaderWindowHelper.resolveSlot(
      slotIndex: _slotIndex,
      prevCount: _prevCount,
      currentCount: _currentCount,
      nextCount: _nextCount,
    );
    if (res != null && res.kind == WindowSlotKind.current) {
      return res.localIndex;
    }
    return _clampPageIndexForCount(_pendingTargetLocalIndex, _currentCount);
  }

  ChapterSnapshot _currentSnapshot() => ChapterSnapshot(
    cid: _effectiveCurrentCid,
    title: widget.chapterTitle,
    text: widget.text,
    images: List<String>.from(widget.images),
  );

  bool _isPagerBusy() {
    if (widget.pageTurningAnimation) {
      return widget.paperCurlController?.isBusy ?? false;
    }
    final hasScrollingPosition = widget.controller.positions.length == 1 && widget.controller.position.isScrollingNotifier.value;
    return _isPageViewScrolling || hasScrollingPosition;
  }

  void _putPaginatedCache(String cid, _PaginatedChapter data) {
    _paginatedCache.remove(cid);
    _paginatedCache[cid] = data;
    while (_paginatedCache.length > _maxPaginatedCacheSize) {
      _paginatedCache.remove(_paginatedCache.keys.first);
    }
  }

  @override
  void initState() {
    super.initState();
    lastSize = _currentViewSize();
    _lastLayoutSig = _layoutSignature();
    WidgetsBinding.instance.addObserver(this);
    _startFreshWindow(
      localTarget: widget.initIndex,
      anchor: widget.initialAnchor,
      clearNeighbors: true,
      fromBuildCycle: true,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final newSize = _currentViewSize();
      if (lastSize != newSize) {
        lastSize = newSize;
        final newSig = _layoutSignature();
        if (newSig != _lastLayoutSig) {
          _lastLayoutSig = newSig;
          _resetForLayoutChange(fromBuildCycle: false);
        }
      }
    });
  }

  void _prepareLayoutMetrics() {
    textStyle = widget.style;
    padding = widget.padding;
    final size = _currentViewSize();
    pageWidth = (size.width - padding.left - padding.right).floorToDouble();
    pageWidth = widget.isDualPage ? (pageWidth - widget.dualPageSpacing * 2) / 2 : pageWidth;
    pageHeight = size.height - padding.top - padding.bottom;
    final fontSize = textStyle.fontSize ?? 16.0;
    final lineHeight = textStyle.height ?? 1.5;
    fontHeight = calcFontSize("中", fontSize: fontSize, lineHeight: lineHeight).height;
  }

  void _startFreshWindow({
    required int localTarget,
    required ChapterStartAnchor anchor,
    required bool clearNeighbors,
    required bool fromBuildCycle,
  }) {
    final generation = ++_layoutGeneration;
    _inFlightPaginations.clear();
    _prepareLayoutMetrics();

    final current = _currentSnapshot();
    _activeChapterId = current.cid;
    _loadedText = current.text;
    _loadedImages = List<String>.from(current.images);
    _pendingTargetLocalIndex = localTarget;
    _pendingAnchor = anchor;

    _pendingPrevData = null;
    _pendingNextData = null;
    _clearPendingPrev = false;
    _clearPendingNext = false;

    if (clearNeighbors) {
      _prevData = null;
      _nextData = null;
    }

    final cachedCurrent = _paginatedCache[current.cid];
    if (cachedCurrent != null) {
      _applyCurrentData(cachedCurrent, generation, fromBuildCycle: fromBuildCycle);
    } else {
      _currentData = null;
      _slotIndex = 0;
      _windowVersion++;
      if (current.text.isEmpty && current.images.isEmpty) {
        final emptyData = _PaginatedChapter(cid: current.cid, title: current.title, pages: const [], images: const []);
        _putPaginatedCache(current.cid, emptyData);
        _applyCurrentData(emptyData, generation, fromBuildCycle: fromBuildCycle);
      } else {
        if (!fromBuildCycle && mounted) {
          setState(() {});
        }
        _paginateSnapshot(current, generation);
      }
    }

    _syncNeighborProps(generation, fromBuildCycle: fromBuildCycle);
  }

  void _resetForLayoutChange({bool? oldDualPage, required bool fromBuildCycle}) {
    final previousDual = oldDualPage ?? widget.isDualPage;
    final localIdx = _currentLocalIndex();
    final convertedLocal = previousDual == widget.isDualPage
        ? localIdx
        : _convertIndexBetweenPageModes(localIdx, previousDual, widget.isDualPage);
    _paginatedCache.clear();
    _prevData = null;
    _currentData = null;
    _nextData = null;
    _startFreshWindow(
      localTarget: convertedLocal,
      anchor: ChapterStartAnchor.start,
      clearNeighbors: true,
      fromBuildCycle: fromBuildCycle,
    );
  }

  void _syncNeighborProps(int generation, {required bool fromBuildCycle}) {
    final canApplySynchronously = _currentData == null || !_isPagerBusy();
    final shouldRebuild = !fromBuildCycle && _currentData != null;

    final prevProp = widget.prevChapter;
    if (prevProp == null) {
      if (_prevData != null) {
        if (canApplySynchronously) {
          _applyPrevData(null, rebuild: shouldRebuild);
        } else {
          _pendingPrevData = null;
          _clearPendingPrev = true;
        }
      }
    } else if (_prevData?.cid != prevProp.cid) {
      final cached = _paginatedCache[prevProp.cid];
      if (cached != null) {
        if (canApplySynchronously) {
          _applyPrevData(cached, rebuild: shouldRebuild);
        } else {
          _pendingPrevData = cached;
          _clearPendingPrev = false;
        }
      } else {
        if (_prevData != null && _prevData!.cid != prevProp.cid) {
          if (canApplySynchronously) {
            _applyPrevData(null, rebuild: shouldRebuild);
          } else {
            _pendingPrevData = null;
            _clearPendingPrev = true;
          }
        }
        _paginateSnapshot(prevProp, generation);
      }
    }

    final nextProp = widget.nextChapter;
    if (nextProp == null) {
      if (_nextData != null) {
        if (canApplySynchronously) {
          _applyNextData(null, rebuild: shouldRebuild);
        } else {
          _pendingNextData = null;
          _clearPendingNext = true;
        }
      }
    } else if (_nextData?.cid != nextProp.cid) {
      final cached = _paginatedCache[nextProp.cid];
      if (cached != null) {
        if (canApplySynchronously) {
          _applyNextData(cached, rebuild: shouldRebuild);
        } else {
          _pendingNextData = cached;
          _clearPendingNext = false;
        }
      } else {
        if (_nextData != null && _nextData!.cid != nextProp.cid) {
          if (canApplySynchronously) {
            _applyNextData(null, rebuild: shouldRebuild);
          } else {
            _pendingNextData = null;
            _clearPendingNext = true;
          }
        }
        _paginateSnapshot(nextProp, generation);
      }
    }
  }

  @override
  void didUpdateWidget(covariant HorizontalReadPage oldWidget) {
    super.didUpdateWidget(oldWidget);

    final newSig = _layoutSignature();
    if (newSig != _lastLayoutSig) {
      _lastLayoutSig = newSig;
      _paginatedCache.clear();
      _resetForLayoutChange(oldDualPage: oldWidget.isDualPage, fromBuildCycle: true);
      return;
    }

    final currentCid = _effectiveCurrentCid;
    final chapterChangedExternally =
        currentCid != _activeChapterId || widget.text != _loadedText || !listEquals(widget.images, _loadedImages);

    if (chapterChangedExternally) {
      _prevData = null;
      _currentData = null;
      _nextData = null;
      _startFreshWindow(
        localTarget: widget.initIndex,
        anchor: widget.initialAnchor,
        clearNeighbors: true,
        fromBuildCycle: true,
      );
      return;
    }

    _syncNeighborProps(_layoutGeneration, fromBuildCycle: true);

    if (oldWidget.pageTurningAnimation != widget.pageTurningAnimation) {
      final target = _clampPageIndex(_slotIndex);
      _slotIndex = target;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncPagerToSlot(target, notifyChanged: false);
      });
    }
  }

  void _correctPageViewPixels(int targetSlot) {
    if (widget.pageTurningAnimation) return;
    if (widget.controller.positions.length != 1) return;
    final position = widget.controller.position;
    if (!position.hasViewportDimension || position.viewportDimension <= 0) return;
    position.correctPixels(targetSlot * position.viewportDimension);
  }

  void _syncPagerToSlot(int targetSlot, {required bool notifyChanged}) {
    if (_pageCount() <= 0) return;
    final clamped = _clampPageIndex(targetSlot);
    if (widget.pageTurningAnimation) {
      if (notifyChanged) {
        widget.paperCurlController?.jumpToPage(clamped);
      } else {
        widget.paperCurlController?.syncIndexSilently(clamped);
      }
      return;
    }
    if (widget.controller.positions.length != 1) return;
    if (!notifyChanged) {
      _suppressPageViewChanged = true;
    }
    try {
      widget.controller.jumpToPage(clamped);
    } finally {
      _suppressPageViewChanged = false;
    }
  }

  void _applyCurrentData(_PaginatedChapter entry, int generation, {bool fromBuildCycle = false}) {
    if (widget.prevChapter != null && _prevData?.cid != widget.prevChapter!.cid) {
      final cachedPrev = _paginatedCache[widget.prevChapter!.cid];
      if (cachedPrev != null) {
        _prevData = cachedPrev;
      }
    }
    if (widget.nextChapter != null && _nextData?.cid != widget.nextChapter!.cid) {
      final cachedNext = _paginatedCache[widget.nextChapter!.cid];
      if (cachedNext != null) {
        _nextData = cachedNext;
      }
    }

    _currentData = entry;
    final currentCount = _currentCount;
    final localIdx = ReaderWindowHelper.resolveInitialLocalIndex(
      pageCount: currentCount,
      requestedIndex: _pendingTargetLocalIndex,
      anchor: _pendingAnchor,
    );
    final consumedEndAnchor = _pendingAnchor == ChapterStartAnchor.end;
    _pendingAnchor = ChapterStartAnchor.start;
    _pendingTargetLocalIndex = localIdx;

    _slotIndex = ReaderWindowHelper.localToSlot(prevCount: _prevCount, localIndex: localIdx);
    _windowVersion++;

    _correctPageViewPixels(_slotIndex);
    if (!fromBuildCycle) {
      if (consumedEndAnchor) {
        widget.onAnchorConsumed?.call();
      }
      if (mounted) {
        setState(() {});
      }
      widget.onPageChanged(localIdx, currentCount);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _layoutGeneration || _activeChapterId != entry.cid) return;
      if (fromBuildCycle) {
        if (consumedEndAnchor) {
          widget.onAnchorConsumed?.call();
        }
        widget.onPageChanged(localIdx, currentCount);
      }
      if (_pageCount() <= 0) return;
      _syncPagerToSlot(_slotIndex, notifyChanged: false);
    });
  }

  void _applyPrevData(_PaginatedChapter? entry, {bool rebuild = true}) {
    if (_currentData == null) {
      _prevData = entry;
      return;
    }
    if (_prevData?.cid == entry?.cid && (_prevData == null) == (entry == null)) {
      return;
    }
    final localIdx = _currentLocalIndex();
    _prevData = entry;
    final targetSlot = ReaderWindowHelper.localToSlot(prevCount: _prevCount, localIndex: localIdx);
    _slotIndex = targetSlot;
    _correctPageViewPixels(targetSlot);
    if (rebuild && mounted) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _currentData == null || _isPagerBusy()) return;
        if (!widget.pageTurningAnimation && widget.controller.positions.length == 1) {
          final currentPage = widget.controller.page?.round();
          if (currentPage != _slotIndex) {
            _syncPagerToSlot(_slotIndex, notifyChanged: false);
          }
        }
      });
    }
  }

  void _applyNextData(_PaginatedChapter? entry, {bool rebuild = true}) {
    if (_currentData == null) {
      _nextData = entry;
      return;
    }
    if (_nextData?.cid == entry?.cid && (_nextData == null) == (entry == null)) {
      return;
    }
    _nextData = entry;
    if (rebuild && mounted) {
      setState(() {});
    }
  }

  void _schedulePrevData(_PaginatedChapter? entry) {
    if (_currentData != null && _isPagerBusy()) {
      _pendingPrevData = entry;
      _clearPendingPrev = entry == null;
      return;
    }
    _applyPrevData(entry);
  }

  void _scheduleNextData(_PaginatedChapter? entry) {
    if (_currentData != null && _isPagerBusy()) {
      _pendingNextData = entry;
      _clearPendingNext = entry == null;
      return;
    }
    _applyNextData(entry);
  }

  void _handlePagerIdle() {
    if (!mounted || _isPagerBusy()) return;

    if (!widget.pageTurningAnimation && _currentData != null && widget.controller.positions.length == 1) {
      final settled = widget.controller.page?.round();
      if (settled != null) {
        final res = ReaderWindowHelper.resolveSlot(
          slotIndex: settled,
          prevCount: _prevCount,
          currentCount: _currentCount,
          nextCount: _nextCount,
        );
        if (res != null && res.kind != WindowSlotKind.current) {
          _commitCrossChapter(res);
          return;
        }
        if (res != null && res.kind == WindowSlotKind.current) {
          if (_slotIndex != settled) {
            _slotIndex = settled;
            widget.onPageChanged(res.localIndex, _currentCount);
          }
        }
      }
    }

    if (_clearPendingPrev || _pendingPrevData != null) {
      final nextPrev = _clearPendingPrev ? null : _pendingPrevData;
      _clearPendingPrev = false;
      _pendingPrevData = null;
      _applyPrevData(nextPrev);
    }
    if (_clearPendingNext || _pendingNextData != null) {
      final nextNext = _clearPendingNext ? null : _pendingNextData;
      _clearPendingNext = false;
      _pendingNextData = null;
      _applyNextData(nextNext);
    }
  }

  void _handleSlotChanged(int slotIndex) {
    if (_suppressPageViewChanged || _currentData == null) return;
    final res = ReaderWindowHelper.resolveSlot(
      slotIndex: slotIndex,
      prevCount: _prevCount,
      currentCount: _currentCount,
      nextCount: _nextCount,
    );
    if (res == null) return;

    if (res.kind == WindowSlotKind.current) {
      _slotIndex = slotIndex;
      _pendingTargetLocalIndex = res.localIndex;
      widget.onPageChanged(res.localIndex, _currentCount);
      return;
    }

    if (!widget.pageTurningAnimation && _isPageViewScrolling) {
      _slotIndex = slotIndex;
      return;
    }

    _commitCrossChapter(res);
  }

  void _commitCrossChapter(WindowSlotResolution res) {
    if (res.kind == WindowSlotKind.current) return;
    final delta = res.kind == WindowSlotKind.next ? 1 : -1;
    final targetData = delta > 0 ? _nextData : _prevData;
    if (targetData == null) return;

    final oldCurrent = _currentData;
    if (delta > 0) {
      _prevData = oldCurrent;
      _currentData = targetData;
      _nextData = null;
      final snap = widget.nextChapter;
      if (snap != null && snap.cid == targetData.cid) {
        _loadedText = snap.text;
        _loadedImages = List<String>.from(snap.images);
      } else {
        _loadedText = "";
        _loadedImages = const [];
      }
    } else {
      _nextData = oldCurrent;
      _currentData = targetData;
      _prevData = null;
      final snap = widget.prevChapter;
      if (snap != null && snap.cid == targetData.cid) {
        _loadedText = snap.text;
        _loadedImages = List<String>.from(snap.images);
      } else {
        _loadedText = "";
        _loadedImages = const [];
      }
    }

    _pendingPrevData = null;
    _pendingNextData = null;
    _clearPendingPrev = false;
    _clearPendingNext = false;

    _activeChapterId = targetData.cid;
    _pendingAnchor = ChapterStartAnchor.start;

    final currentCount = _currentCount;
    final localIndex = _clampPageIndexForCount(res.localIndex, currentCount);
    _pendingTargetLocalIndex = localIndex;
    _slotIndex = ReaderWindowHelper.localToSlot(prevCount: _prevCount, localIndex: localIndex);
    _windowVersion++;

    _correctPageViewPixels(_slotIndex);
    if (mounted) {
      setState(() {});
    }

    widget.onSwitchChapter?.call(delta, targetData.cid, localIndex);
    widget.onPageChanged(localIndex, currentCount);

    if (!widget.pageTurningAnimation) {
      final expectedGeneration = _layoutGeneration;
      final expectedCid = targetData.cid;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || expectedGeneration != _layoutGeneration || _activeChapterId != expectedCid) return;
        if (widget.controller.positions.length != 1) return;
        final currentPage = widget.controller.page?.round();
        if (currentPage != _slotIndex) {
          _syncPagerToSlot(_slotIndex, notifyChanged: false);
        }
      });
    }
  }

  void jumpToLocalPage(int localIndex) {
    if (_currentData == null || _currentCount <= 0) return;
    final clampedLocal = _clampPageIndexForCount(localIndex, _currentCount);
    final targetSlot = ReaderWindowHelper.localToSlot(prevCount: _prevCount, localIndex: clampedLocal);
    _slotIndex = targetSlot;
    _pendingTargetLocalIndex = clampedLocal;
    if (widget.pageTurningAnimation) {
      widget.paperCurlController?.jumpToPage(targetSlot);
      return;
    }
    if (widget.controller.positions.length != 1) return;
    widget.controller.jumpToPage(targetSlot);
  }

  void turnRelative(int delta) {
    if (_currentData == null || _currentCount <= 0 || delta == 0) return;
    if (widget.pageTurningAnimation) {
      widget.paperCurlController?.turnPage(delta > 0);
      return;
    }
    final targetSlot = _slotIndex + delta;
    if (targetSlot < 0) {
      widget.onReachStart?.call();
      return;
    }
    if (targetSlot >= _pageCount()) {
      widget.onReachEnd?.call();
      return;
    }
    if (widget.controller.positions.length != 1) return;
    widget.controller.jumpToPage(targetSlot);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pageTurningAnimation) {
      final currentIndex = _clampPageIndex(_slotIndex);
      return PaperCurlPager.builder(
        controller: widget.paperCurlController,
        pageCount: _pageCount(),
        pageBuilder: (_, i) => RepaintBoundary(child: _buildPage(i)),
        initialIndex: currentIndex,
        windowVersion: _windowVersion,
        isPageInteractive: _spreadContainsImage,
        reverse: widget.reverse,
        animationEnabled: true,
        backgroundColor: widget.backgroundColor ?? Theme.of(context).colorScheme.surface,
        backsideColor:
            widget.backsideColor ??
            Color.lerp(
              widget.backgroundColor ?? Theme.of(context).colorScheme.surface,
              Theme.of(context).colorScheme.surfaceTint,
              Theme.of(context).brightness == Brightness.dark ? 0.18 : 0.10,
            ),
        onCenterTap: widget.onCenterTap,
        onReachStart: widget.onReachStart,
        onReachEnd: widget.onReachEnd,
        onIdle: _handlePagerIdle,
        onIndexChanged: _handleSlotChanged,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapUp: (details) {
        final width = context.size?.width ?? MediaQuery.of(context).size.width;
        final logicalX = widget.reverse ? (width - details.localPosition.dx).clamp(0.0, width) : details.localPosition.dx;
        final left = width * 0.28;
        final right = width * 0.72;
        if (logicalX <= left) {
          widget.reverse ? widget.onRightTap?.call() : widget.onLeftTap?.call();
          return;
        }
        if (logicalX >= right) {
          widget.reverse ? widget.onLeftTap?.call() : widget.onRightTap?.call();
          return;
        }
        widget.onCenterTap?.call();
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth != 0) return false;
          if (notification is ScrollStartNotification) {
            _isPageViewScrolling = true;
          } else if (notification is ScrollEndNotification) {
            _isPageViewScrolling = false;
            _handlePagerIdle();
          }
          return false;
        },
        child: PageView.builder(
          controller: widget.controller,
          reverse: widget.reverse,
          itemCount: _pageCount(),
          onPageChanged: _handleSlotChanged,
          itemBuilder: (_, i) => _buildPage(i),
        ),
      ),
    );
  }

  int _convertIndexBetweenPageModes(int value, bool fromDualPage, bool toDualPage) {
    if (fromDualPage == toDualPage) return value;
    return toDualPage ? value ~/ 2 : value * 2;
  }

  _PaginatedChapter? _chapterForKind(WindowSlotKind kind) {
    return switch (kind) {
      WindowSlotKind.prev => _prevData,
      WindowSlotKind.current => _currentData,
      WindowSlotKind.next => _nextData,
    };
  }

  bool _spreadContainsImage(int slotIndex) {
    final res = ReaderWindowHelper.resolveSlot(
      slotIndex: slotIndex,
      prevCount: _prevCount,
      currentCount: _currentCount,
      nextCount: _nextCount,
    );
    if (res == null) return false;
    final chapter = _chapterForKind(res.kind);
    if (chapter == null) return false;

    final chapterPages = chapter.pages;
    if (!widget.isDualPage) {
      return res.localIndex >= 0 && res.localIndex < chapterPages.length && chapterPages[res.localIndex] is ImagePage;
    }

    final firstIndex = res.localIndex * 2;
    final secondIndex = firstIndex + 1;
    final firstHasImage = firstIndex >= 0 && firstIndex < chapterPages.length && chapterPages[firstIndex] is ImagePage;
    final secondHasImage = secondIndex >= 0 && secondIndex < chapterPages.length && chapterPages[secondIndex] is ImagePage;
    return firstHasImage || secondHasImage;
  }

  Widget _buildPage(int slotIndex) {
    final res = ReaderWindowHelper.resolveSlot(
      slotIndex: slotIndex,
      prevCount: _prevCount,
      currentCount: _currentCount,
      nextCount: _nextCount,
    );
    if (res == null) {
      return const SizedBox.shrink();
    }
    final chapter = _chapterForKind(res.kind);
    if (chapter == null) {
      return const SizedBox.shrink();
    }

    final chapterPages = chapter.pages;
    final Widget child;
    if (widget.isDualPage) {
      child = _buildDualPage(chapter, res.localIndex);
    } else if (res.localIndex >= 0 && res.localIndex < chapterPages.length) {
      final page = chapterPages[res.localIndex];
      child = page is TextPage ? _buildSingleText(page) : _buildImage(chapter, page as ImagePage);
    } else {
      child = const SizedBox.shrink();
    }

    final Widget? footer = widget.pageFooterBuilder != null
        ? widget.pageFooterBuilder!(chapter.title, res.localIndex, chapter.spreadCount(widget.isDualPage))
        : widget.pageFooter;

    if (footer == null) {
      return child;
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Align(
          alignment: Alignment.bottomCenter,
          child: IgnorePointer(child: footer),
        ),
      ],
    );
  }

  Widget _buildDualPage(_PaginatedChapter chapter, int i) {
    final chapterPages = chapter.pages;
    final firstIndex = i * 2;
    final secondIndex = firstIndex + 1;

    Widget buildSlot(int pageIndex) {
      if (pageIndex < 0 || pageIndex >= chapterPages.length) {
        return const SizedBox.shrink();
      }
      final page = chapterPages[pageIndex];
      if (page is TextPage) {
        return _buildDualSideText(page);
      }
      return _buildImage(chapter, page as ImagePage);
    }

    return Padding(
      padding: padding,
      child: SizedBox(
        height: pageHeight,
        child: widget.reverse
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: widget.dualPageSpacing),
                      child: buildSlot(secondIndex),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: widget.dualPageSpacing), //模拟书脊间隙
                      child: buildSlot(firstIndex),
                    ),
                  ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: widget.dualPageSpacing), //模拟书脊间隙
                      child: buildSlot(firstIndex),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(left: widget.dualPageSpacing),
                      child: buildSlot(secondIndex),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildSingleText(TextPage page) {
    return Padding(
      padding: padding,
      child: SizedBox(
        height: pageHeight,
        child: CustomPaint(
          painter: NovelTextPainter(
            page.rows,
            style: widget.style,
            fontHeight: fontHeight,
            paragraphSpacing: widget.paraSpacing.toDouble(),
          ),
        ),
      ),
    );
  }

  Widget _buildDualSideText(TextPage page) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SizedBox(
          height: pageHeight,
          width: constraints.maxWidth,
          child: CustomPaint(
            painter: NovelTextPainter(
              page.rows,
              style: widget.style,
              fontHeight: fontHeight,
              paragraphSpacing: widget.paraSpacing.toDouble(),
            ),
          ),
        );
      },
    );
  }

  Widget _buildImage(_PaginatedChapter chapter, ImagePage page) {
    final imgIdx = chapter.images.indexOf(page.url);
    return Center(
      child: GestureDetector(
        onDoubleTap: () => widget.onViewImage(imgIdx >= 0 ? imgIdx : page.index),
        onLongPress: () => widget.onViewImage(imgIdx >= 0 ? imgIdx : page.index),
        child: Wenku8NetworkImage(imageUrl: page.url, fit: BoxFit.contain),
      ),
    );
  }

  Future<void> _paginateSnapshot(ChapterSnapshot snapshot, int generation) async {
    final flightKey = '${generation}_${snapshot.cid}';
    if (_inFlightPaginations.contains(flightKey)) return;
    _inFlightPaginations.add(flightKey);

    try {
      final List<Page> computedPages;
      if (snapshot.text.isEmpty && snapshot.images.isEmpty) {
        computedPages = const [];
      } else {
        final fontSize = textStyle.fontSize ?? 16.0;
        final lineHeight = textStyle.height ?? 1.5;

        //计算出各类文字的字体大小
        //至于为什么不固定大小是因为主文字大小和行高会变动，需要重新计算
        final chineseCharSize = calcFontSize("中", fontSize: fontSize, lineHeight: lineHeight);
        final currentFontHeight = chineseCharSize.height; //以中文的高度为准，毕竟是中文阅读器
        fontHeight = currentFontHeight;
        final englishCharSize = calcFontSize("e", fontSize: fontSize, lineHeight: lineHeight);
        final symbolCharSize = calcFontSize(",", fontSize: fontSize, lineHeight: lineHeight);
        final spaceCharSize = calcFontSize(" ", fontSize: fontSize, lineHeight: lineHeight);

        //计算一页中的最大行数
        final maxLine = (pageHeight / chineseCharSize.height).floor(); //去小数

        computedPages = await compute(
          splitText,
          ComputeParameter(
            rawText: snapshot.text,
            rawImage: List<String>.from(snapshot.images),
            fontSize: fontSize,
            width: pageWidth,
            maxLine: maxLine,
            pageHeight: pageHeight,
            lineHeight: lineHeight,
            paraSpacing: widget.paraSpacing.toDouble(),
            paraIndent: widget.paraIndent,
            chineseWidth: chineseCharSize.width,
            englishWidth: englishCharSize.width,
            symbolWidth: symbolCharSize.width,
            spaceWidth: spaceCharSize.width,
            fontHeight: currentFontHeight,
          ),
        );
      }

      if (!mounted || generation != _layoutGeneration) return;

      final entry = _PaginatedChapter(
        cid: snapshot.cid,
        title: snapshot.title,
        pages: computedPages,
        images: List<String>.from(snapshot.images),
      );
      _putPaginatedCache(snapshot.cid, entry);

      if (snapshot.cid == _activeChapterId) {
        _applyCurrentData(entry, generation);
      } else {
        if (widget.prevChapter?.cid == snapshot.cid) {
          _schedulePrevData(entry);
        }
        if (widget.nextChapter?.cid == snapshot.cid) {
          _scheduleNextData(entry);
        }
      }
    } finally {
      _inFlightPaginations.remove(flightKey);
    }
  }

  static List<Page> splitText(ComputeParameter parameter) {
    final str = parameter.rawText;
    final img = parameter.rawImage;

    final List<Page> pages = [];

    if (str.isNotEmpty) {
      final reg = RegExp(r"([^\x00-\xff]|\b\w+\b|\p{P}|\x20|\S|\u3000|\n)");
      final chineseExp = RegExp(r"[^\x00-\xff]");
      final wordExp = RegExp(r"\w+");
      final symbolExp = RegExp(r"\p{P}");
      final newLineExp = RegExp(r"\n");

      final paragraphs = str.replaceAll('\r\n', '\n').split(RegExp(r'\n\s*\n+')).where((e) => e.trim().isNotEmpty).toList();
      final indentPrefix = parameter.paraIndent > 0 ? List.filled(parameter.paraIndent, '　').join() : '';
      final List<TextRow> allRows = [];

      void flushWrappedLine(String line, {required bool paragraphEnd, required bool isFirstLineOfParagraph}) {
        final source = isFirstLineOfParagraph ? '$indentPrefix${line.trimLeft()}' : line;
        if (source.isEmpty) {
          allRows.add(TextRow('', paragraphEnd: paragraphEnd));
          return;
        }

        final lineMatches = reg.allMatches(source).map((match) => match.group(0) ?? '').toList();
        String rowText = '';
        double currentRowWidth = 0;

        for (final item in lineMatches) {
          final charInfo = charsFromToken(item, parameter, chineseExp, wordExp, symbolExp, newLineExp);
          if ((currentRowWidth + charInfo.width) > parameter.width && rowText.isNotEmpty) {
            allRows.add(TextRow(rowText, paragraphEnd: false));
            rowText = '';
            currentRowWidth = 0;
          }
          rowText += charInfo.text;
          currentRowWidth += charInfo.width;
        }

        allRows.add(TextRow(rowText, paragraphEnd: paragraphEnd));
      }

      for (final paragraph in paragraphs) {
        final lines = paragraph.split('\n');
        for (int i = 0; i < lines.length; i++) {
          flushWrappedLine(lines[i], paragraphEnd: i == lines.length - 1, isFirstLineOfParagraph: i == 0);
        }
      }

      List<TextRow> currentTextPage = [];
      double currentPageHeight = 0;
      final pageLimit = parameter.pageHeight > 0 ? parameter.pageHeight : (parameter.maxLine * parameter.fontHeight);

      for (final row in allRows) {
        final rowHeight = parameter.fontHeight + (row.paragraphEnd ? parameter.paraSpacing : 0);
        if (currentTextPage.isNotEmpty && (currentPageHeight + rowHeight) > pageLimit) {
          pages.add(TextPage(pages.length, currentTextPage));
          currentTextPage = [];
          currentPageHeight = 0;
        }
        currentTextPage.add(row);
        currentPageHeight += rowHeight;
      }

      if (currentTextPage.isNotEmpty) {
        pages.add(TextPage(pages.length, currentTextPage));
      }

      if (pages.length == 1) {
        final first = pages.first as TextPage;
        if (first.rows.length == 1 && first.rows.first.text.isEmpty) {
          return [];
        }
      }
    }

    if (img.isNotEmpty) {
      for (final i in img) {
        pages.add(ImagePage(pages.length, i));
      }
    }

    return pages;
  }

  static CharInfo charsFromToken(String item, ComputeParameter parameter, RegExp chineseExp, RegExp wordExp, RegExp symbolExp, RegExp newLineExp) {
    if (chineseExp.hasMatch(item)) {
      return CharInfo(text: item, width: parameter.chineseWidth, type: CharType.chinese);
    }
    if (wordExp.hasMatch(item)) {
      return CharInfo(text: item, width: parameter.englishWidth * item.length, type: CharType.word);
    }
    if (newLineExp.hasMatch(item)) {
      return CharInfo(text: '', width: 0, type: CharType.newline);
    }
    if (item == ' ') {
      return CharInfo(text: item, width: parameter.spaceWidth, type: CharType.symbol);
    }
    if (symbolExp.hasMatch(item)) {
      return CharInfo(text: item, width: parameter.symbolWidth, type: CharType.symbol);
    }
    return CharInfo(text: item, width: parameter.symbolWidth, type: CharType.symbol);
  }

  Size calcFontSize(String text, {required double fontSize, required double lineHeight}) {
    TextPainter painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: fontSize, height: lineHeight),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
    painter.layout(maxWidth: 200);
    return painter.size;
  }

  String _layoutSignature() {
    final s = widget.style;
    final p = widget.padding;
    final size = _currentViewSize();

    return [
      widget.isDualPage,
      widget.dualPageSpacing,
      size.width,
      size.height,
      s.fontSize,
      s.height,
      s.letterSpacing,
      s.wordSpacing,
      s.color?.toARGB32(),
      p.left,
      p.right,
      p.top,
      p.bottom,
      widget.paraIndent,
      widget.paraSpacing,
    ].join("|");
  }

  Size _currentViewSize() {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isNotEmpty) {
      final view = views.first;
      return view.physicalSize / view.devicePixelRatio;
    }
    return const Size(0, 0);
  }
}

enum CharType {
  //中文及全角符号
  chinese,
  //单词
  word,
  //数字
  number,
  //符号
  symbol,
  //换行符
  newline,
}

class CharInfo {
  CharType type;
  String text;
  double width;

  CharInfo({required this.text, required this.width, required this.type});

  @override
  String toString() {
    return "($type,$width,$text)";
  }
}

class ComputeParameter {
  String rawText;
  List<String> rawImage;
  double width;
  double fontSize;
  double lineHeight;
  double pageHeight;
  double paraSpacing;
  int paraIndent;
  int maxLine;
  double chineseWidth;
  double englishWidth;
  double symbolWidth;
  double spaceWidth;
  double fontHeight;

  ComputeParameter({
    required this.rawText,
    required this.rawImage,
    required this.fontSize,
    required this.width,
    required this.maxLine,
    required this.pageHeight,
    required this.lineHeight,
    required this.paraSpacing,
    required this.paraIndent,
    required this.chineseWidth,
    required this.englishWidth,
    required this.symbolWidth,
    required this.spaceWidth,
    required this.fontHeight,
  });
}

class NovelTextPainter extends CustomPainter {
  final TextStyle style;
  final double fontHeight;
  final double paragraphSpacing;
  final List<TextRow> rows;

  NovelTextPainter(this.rows, {required this.style, required this.fontHeight, required this.paragraphSpacing});

  @override
  void paint(Canvas canvas, Size size) {
    double y = 0;
    for (final row in rows) {
      final textSpan = TextSpan(text: row.text, style: style);
      final textPainter = TextPainter(text: textSpan, maxLines: 1, textAlign: TextAlign.justify, textDirection: TextDirection.ltr);
      textPainter.layout(maxWidth: size.width);
      textPainter.paint(canvas, Offset(0, y));
      y += fontHeight;
      if (row.paragraphEnd) {
        y += paragraphSpacing;
      }
    }
  }

  @override
  bool shouldRepaint(covariant NovelTextPainter oldDelegate) {
    return oldDelegate.style != style || oldDelegate.rows != rows || oldDelegate.fontHeight != fontHeight || oldDelegate.paragraphSpacing != paragraphSpacing;
  }
}

abstract class Page {
  final int index;

  Page(this.index);
}

class TextPage extends Page {
  final List<TextRow> rows;

  TextPage(super.index, this.rows);
}

class TextRow {
  final String text;
  final bool paragraphEnd;

  const TextRow(this.text, {this.paragraphEnd = false});
}

class ImagePage extends Page {
  final String url;

  ImagePage(super.index, this.url);
}
