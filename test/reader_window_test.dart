import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hikari_novel_flutter/pages/reader/reader_window_helper.dart';
import 'package:hikari_novel_flutter/pages/reader/widgets/horizontal_read_page.dart';
import 'package:hikari_novel_flutter/pages/reader/widgets/paper_curl_pager.dart';

String _sampleChapterText(String tag, {int paragraphs = 28}) {
  return List.generate(
    paragraphs,
    (i) => '$tag 第${i + 1}段：这是一段用于测试阅读器三章滑动窗口分页与跨章节翻页锚点恢复的示例文本内容。',
  ).join('\n\n');
}

Future<void> _pumpUntil(WidgetTester tester, bool Function() predicate, {int maxTries = 30}) async {
  for (var i = 0; i < maxTries; i++) {
    if (predicate()) return;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

class _HorizontalWindowHarness extends StatefulWidget {
  final List<ChapterSnapshot> chapters;
  final int initialChapterIndex;
  final ChapterStartAnchor initialAnchor;
  final bool isDualPage;
  final bool pageTurningAnimation;
  final void Function(int delta, String targetCid, int targetLocalIndex)? onSwitch;
  final void Function(int index, int max)? onPageChanged;
  final VoidCallback? onReachStart;
  final VoidCallback? onReachEnd;
  final VoidCallback? onAnchorConsumed;
  final GlobalKey<HorizontalReadPageState>? readerKey;
  final bool provideNeighbors;

  const _HorizontalWindowHarness({
    required this.chapters,
    this.initialChapterIndex = 1,
    this.initialAnchor = ChapterStartAnchor.start,
    this.isDualPage = false,
    this.pageTurningAnimation = true,
    this.onSwitch,
    this.onPageChanged,
    this.onReachStart,
    this.onReachEnd,
    this.onAnchorConsumed,
    this.readerKey,
    this.provideNeighbors = true,
  });

  @override
  State<_HorizontalWindowHarness> createState() => _HorizontalWindowHarnessState();
}

class _HorizontalWindowHarnessState extends State<_HorizontalWindowHarness> {
  late int _chapterIdx;
  late ChapterStartAnchor _anchor;
  late final PageController _pageController = PageController();
  late final PaperCurlPagerController _curlController = PaperCurlPagerController();

  @override
  void initState() {
    super.initState();
    _chapterIdx = widget.initialChapterIndex;
    _anchor = widget.initialAnchor;
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.chapters[_chapterIdx];
    final prev = widget.provideNeighbors && _chapterIdx > 0 ? widget.chapters[_chapterIdx - 1] : null;
    final next = widget.provideNeighbors && _chapterIdx + 1 < widget.chapters.length ? widget.chapters[_chapterIdx + 1] : null;

    return MaterialApp(
      home: Scaffold(
        body: HorizontalReadPage(
          current.text,
          current.images,
          key: widget.readerKey,
          chapterId: current.cid,
          chapterTitle: current.title,
          prevChapter: prev,
          nextChapter: next,
          initIndex: 0,
          initialAnchor: _anchor,
          onAnchorConsumed: () {
            if (_anchor != ChapterStartAnchor.start) {
              setState(() {
                _anchor = ChapterStartAnchor.start;
              });
            }
            widget.onAnchorConsumed?.call();
          },
          onSwitchChapter: (delta, targetCid, targetLocalIndex) {
            final idx = widget.chapters.indexWhere((c) => c.cid == targetCid);
            if (idx >= 0) {
              setState(() {
                _chapterIdx = idx;
                _anchor = ChapterStartAnchor.start;
              });
            }
            widget.onSwitch?.call(delta, targetCid, targetLocalIndex);
          },
          padding: const EdgeInsets.all(16),
          style: const TextStyle(fontSize: 18, height: 1.5),
          controller: _pageController,
          paperCurlController: _curlController,
          isDualPage: widget.isDualPage,
          dualPageSpacing: 12,
          pageTurningAnimation: widget.pageTurningAnimation,
          paraSpacing: 8,
          paraIndent: 2,
          pageFooterBuilder: (title, localIndex, localTotal) => Text(
            '$title:${localIndex + 1}/$localTotal',
            key: ValueKey('footer_${title}_${localIndex}_$localTotal'),
          ),
          onReachStart: widget.onReachStart,
          onReachEnd: widget.onReachEnd,
          onPageChanged: (index, max) => widget.onPageChanged?.call(index, max),
          onViewImage: (_) {},
        ),
      ),
    );
  }
}

void main() {
  group('ReaderWindowHelper', () {
    test('previousPosition and nextPosition navigate within and across volumes skipping empty volumes', () {
      const counts = [3, 0, 2];

      expect(ReaderWindowHelper.previousPosition(counts, 0, 0), isNull);
      expect(ReaderWindowHelper.previousPosition(counts, 0, 2), const ChapterPosition(0, 1));
      expect(ReaderWindowHelper.previousPosition(counts, 2, 0), const ChapterPosition(0, 2));
      expect(ReaderWindowHelper.previousPosition(counts, 2, 1), const ChapterPosition(2, 0));

      expect(ReaderWindowHelper.nextPosition(counts, 0, 1), const ChapterPosition(0, 2));
      expect(ReaderWindowHelper.nextPosition(counts, 0, 2), const ChapterPosition(2, 0));
      expect(ReaderWindowHelper.nextPosition(counts, 2, 0), const ChapterPosition(2, 1));
      expect(ReaderWindowHelper.nextPosition(counts, 2, 1), isNull);
    });

    test('resolveSlot and localToSlot map between local chapter pages and 3-chapter slots', () {
      expect(ReaderWindowHelper.totalSlots(prevCount: 4, currentCount: 5, nextCount: 3), 12);
      expect(ReaderWindowHelper.localToSlot(prevCount: 4, localIndex: 0), 4);
      expect(ReaderWindowHelper.localToSlot(prevCount: 4, localIndex: 4), 8);

      expect(
        ReaderWindowHelper.resolveSlot(slotIndex: 3, prevCount: 4, currentCount: 5, nextCount: 3),
        const WindowSlotResolution(WindowSlotKind.prev, 3),
      );
      expect(
        ReaderWindowHelper.resolveSlot(slotIndex: 4, prevCount: 4, currentCount: 5, nextCount: 3),
        const WindowSlotResolution(WindowSlotKind.current, 0),
      );
      expect(
        ReaderWindowHelper.resolveSlot(slotIndex: 9, prevCount: 4, currentCount: 5, nextCount: 3),
        const WindowSlotResolution(WindowSlotKind.next, 0),
      );
      expect(
        ReaderWindowHelper.resolveSlot(slotIndex: -1, prevCount: 4, currentCount: 5, nextCount: 3),
        isNull,
      );
      expect(
        ReaderWindowHelper.resolveSlot(slotIndex: 12, prevCount: 4, currentCount: 5, nextCount: 3),
        isNull,
      );
    });

    test('resolveInitialLocalIndex respects ChapterStartAnchor.end and clamps requested start index', () {
      expect(
        ReaderWindowHelper.resolveInitialLocalIndex(pageCount: 6, requestedIndex: 0, anchor: ChapterStartAnchor.end),
        5,
      );
      expect(
        ReaderWindowHelper.resolveInitialLocalIndex(pageCount: 0, requestedIndex: 3, anchor: ChapterStartAnchor.end),
        0,
      );
      expect(
        ReaderWindowHelper.resolveInitialLocalIndex(pageCount: 6, requestedIndex: 9, anchor: ChapterStartAnchor.start),
        5,
      );
      expect(
        ReaderWindowHelper.resolveInitialLocalIndex(pageCount: 6, requestedIndex: 2, anchor: ChapterStartAnchor.start),
        2,
      );
    });
  });

  group('HorizontalReadPage sliding window', () {
    final chapters = [
      ChapterSnapshot(cid: 'c1', title: '第一章', text: _sampleChapterText('CH1', paragraphs: 26), images: const []),
      ChapterSnapshot(cid: 'c2', title: '第二章', text: _sampleChapterText('CH2', paragraphs: 22), images: const []),
      ChapterSnapshot(cid: 'c3', title: '第三章', text: _sampleChapterText('CH3', paragraphs: 20), images: const []),
    ];

    testWidgets('opens at last page in single-page mode when initialAnchor is end', (tester) async {
      tester.view.physicalSize = const Size(420, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int? reportedIndex;
      int? reportedMax;
      var anchorConsumed = 0;

      await tester.pumpWidget(
        _HorizontalWindowHarness(
          chapters: chapters,
          initialChapterIndex: 0,
          initialAnchor: ChapterStartAnchor.end,
          provideNeighbors: false,
          onAnchorConsumed: () => anchorConsumed++,
          onPageChanged: (index, max) {
            reportedIndex = index;
            reportedMax = max;
          },
        ),
      );

      await _pumpUntil(tester, () => (reportedMax ?? 0) > 1);
      await tester.pumpAndSettle();

      expect(reportedMax, greaterThan(1));
      expect(reportedIndex, reportedMax! - 1);
      expect(anchorConsumed, 1);
      expect(find.text('第一章:${reportedMax!}/$reportedMax'), findsWidgets);
    });

    testWidgets('opens at last spread in dual-page mode when initialAnchor is end', (tester) async {
      tester.view.physicalSize = const Size(900, 620);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int? reportedIndex;
      int? reportedMax;
      var anchorConsumed = 0;

      await tester.pumpWidget(
        _HorizontalWindowHarness(
          chapters: chapters,
          initialChapterIndex: 0,
          isDualPage: true,
          initialAnchor: ChapterStartAnchor.end,
          provideNeighbors: false,
          onAnchorConsumed: () => anchorConsumed++,
          onPageChanged: (index, max) {
            reportedIndex = index;
            reportedMax = max;
          },
        ),
      );

      await _pumpUntil(tester, () => (reportedMax ?? 0) > 1);
      await tester.pumpAndSettle();

      expect(reportedMax, greaterThan(1));
      expect(reportedIndex, reportedMax! - 1);
      expect(anchorConsumed, 1);
    });

    testWidgets('PaperCurlPager flips back to prev chapter last page and forward back to next chapter first page', (tester) async {
      tester.view.physicalSize = const Size(420, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final readerKey = GlobalKey<HorizontalReadPageState>();
      final switches = <(int delta, String cid, int localIndex)>[];
      int? reportedIndex;
      int? reportedMax;
      var reachStartCount = 0;

      await tester.pumpWidget(
        _HorizontalWindowHarness(
          chapters: chapters,
          readerKey: readerKey,
          initialChapterIndex: 1,
          pageTurningAnimation: true,
          onSwitch: (delta, cid, localIndex) => switches.add((delta, cid, localIndex)),
          onReachStart: () => reachStartCount++,
          onPageChanged: (index, max) {
            reportedIndex = index;
            reportedMax = max;
          },
        ),
      );

      await _pumpUntil(tester, () => (reportedMax ?? 0) > 1 && find.textContaining('第二章:1/').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(reportedIndex, 0);

      // Flip back from page 0 of chapter 2 -> lands on LAST page of chapter 1
      readerKey.currentState!.turnRelative(-1);
      await tester.pump();
      await tester.pumpAndSettle();

      await _pumpUntil(tester, () => switches.isNotEmpty);
      await tester.pumpAndSettle();

      expect(reachStartCount, 0);
      expect(switches.first.$1, -1);
      expect(switches.first.$2, 'c1');
      final prevChapterMax = reportedMax!;
      expect(prevChapterMax, greaterThan(1));
      expect(switches.first.$3, prevChapterMax - 1);
      expect(reportedIndex, prevChapterMax - 1);
      expect(find.text('第一章:$prevChapterMax/$prevChapterMax'), findsWidgets);

      // Flip forward from last page of chapter 1 -> lands seamlessly on first page of chapter 2
      readerKey.currentState!.turnRelative(1);
      await tester.pump();
      await tester.pumpAndSettle();

      await _pumpUntil(tester, () => switches.length >= 2);
      await tester.pumpAndSettle();

      expect(switches[1], (1, 'c2', 0));
      expect(reportedIndex, 0);
      expect(find.textContaining('第二章:1/'), findsWidgets);
    });

    testWidgets('PageView switches back to prev chapter last page and triggers onReachStart when uncached', (tester) async {
      tester.view.physicalSize = const Size(420, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final readerKey = GlobalKey<HorizontalReadPageState>();
      final switches = <(int delta, String cid, int localIndex)>[];
      int? reportedIndex;
      int? reportedMax;
      var reachStartCount = 0;

      await tester.pumpWidget(
        _HorizontalWindowHarness(
          chapters: chapters,
          readerKey: readerKey,
          initialChapterIndex: 1,
          pageTurningAnimation: false,
          onSwitch: (delta, cid, localIndex) => switches.add((delta, cid, localIndex)),
          onReachStart: () => reachStartCount++,
          onPageChanged: (index, max) {
            reportedIndex = index;
            reportedMax = max;
          },
        ),
      );

      await _pumpUntil(tester, () => (reportedMax ?? 0) > 1);
      await tester.pumpAndSettle();

      // Preloaded prevChapter exists -> switches directly to last page of c1
      readerKey.currentState!.turnRelative(-1);
      await tester.pumpAndSettle();

      expect(switches.length, 1);
      expect(switches.first.$1, -1);
      expect(switches.first.$2, 'c1');
      expect(reportedIndex, reportedMax! - 1);
      expect(reachStartCount, 0);

      // Test boundary fallback when provideNeighbors is false (c1 has no prev/next loaded)
      final fallbackKey = GlobalKey<HorizontalReadPageState>();
      var fallbackReachStart = 0;
      var fallbackReachEnd = 0;
      int? fallbackMax;

      await tester.pumpWidget(
        _HorizontalWindowHarness(
          chapters: chapters,
          readerKey: fallbackKey,
          initialChapterIndex: 1,
          pageTurningAnimation: false,
          provideNeighbors: false,
          onReachStart: () => fallbackReachStart++,
          onReachEnd: () => fallbackReachEnd++,
          onPageChanged: (_, max) => fallbackMax = max,
        ),
      );

      await _pumpUntil(tester, () => (fallbackMax ?? 0) > 1);
      await tester.pumpAndSettle();

      fallbackKey.currentState!.turnRelative(-1);
      await tester.pumpAndSettle();
      expect(fallbackReachStart, 1);

      fallbackKey.currentState!.jumpToLocalPage(fallbackMax! - 1);
      await tester.pumpAndSettle();
      fallbackKey.currentState!.turnRelative(1);
      await tester.pumpAndSettle();
      expect(fallbackReachEnd, 1);
    });
  });
}
