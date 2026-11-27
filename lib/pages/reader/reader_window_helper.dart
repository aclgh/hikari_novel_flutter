enum ChapterStartAnchor { start, end }

class ChapterPosition {
  final int volumeIndex;
  final int chapterIndex;

  const ChapterPosition(this.volumeIndex, this.chapterIndex);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ChapterPosition && other.volumeIndex == volumeIndex && other.chapterIndex == chapterIndex;
  }

  @override
  int get hashCode => Object.hash(volumeIndex, chapterIndex);

  @override
  String toString() => 'ChapterPosition($volumeIndex, $chapterIndex)';
}

class ChapterSnapshot {
  final String cid;
  final String title;
  final String text;
  final List<String> images;

  const ChapterSnapshot({
    required this.cid,
    required this.title,
    required this.text,
    required this.images,
  });
}

enum WindowSlotKind { prev, current, next }

class WindowSlotResolution {
  final WindowSlotKind kind;
  final int localIndex;

  const WindowSlotResolution(this.kind, this.localIndex);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is WindowSlotResolution && other.kind == kind && other.localIndex == localIndex;
  }

  @override
  int get hashCode => Object.hash(kind, localIndex);

  @override
  String toString() => 'WindowSlotResolution($kind, $localIndex)';
}

class ReaderWindowHelper {
  const ReaderWindowHelper._();

  static ChapterPosition? previousPosition(
    List<int> volumeChapterCounts,
    int volumeIndex,
    int chapterIndex,
  ) {
    if (volumeChapterCounts.isEmpty) return null;
    if (volumeIndex < 0 || volumeIndex >= volumeChapterCounts.length) return null;

    final currentCount = volumeChapterCounts[volumeIndex];
    if (chapterIndex > 0 && currentCount > 0) {
      final prevIndex = chapterIndex - 1 < currentCount ? chapterIndex - 1 : currentCount - 1;
      return ChapterPosition(volumeIndex, prevIndex);
    }

    for (var v = volumeIndex - 1; v >= 0; v--) {
      final count = volumeChapterCounts[v];
      if (count > 0) {
        return ChapterPosition(v, count - 1);
      }
    }
    return null;
  }

  static ChapterPosition? nextPosition(
    List<int> volumeChapterCounts,
    int volumeIndex,
    int chapterIndex,
  ) {
    if (volumeChapterCounts.isEmpty) return null;
    if (volumeIndex < 0 || volumeIndex >= volumeChapterCounts.length) return null;

    final currentCount = volumeChapterCounts[volumeIndex];
    if (chapterIndex >= -1 && chapterIndex + 1 < currentCount) {
      return ChapterPosition(volumeIndex, chapterIndex + 1);
    }

    for (var v = volumeIndex + 1; v < volumeChapterCounts.length; v++) {
      if (volumeChapterCounts[v] > 0) {
        return ChapterPosition(v, 0);
      }
    }
    return null;
  }

  static int totalSlots({
    required int prevCount,
    required int currentCount,
    required int nextCount,
  }) {
    return prevCount + currentCount + nextCount;
  }

  static int localToSlot({
    required int prevCount,
    required int localIndex,
  }) {
    return prevCount + localIndex;
  }

  static WindowSlotResolution? resolveSlot({
    required int slotIndex,
    required int prevCount,
    required int currentCount,
    required int nextCount,
  }) {
    final total = totalSlots(
      prevCount: prevCount,
      currentCount: currentCount,
      nextCount: nextCount,
    );
    if (slotIndex < 0 || slotIndex >= total) return null;
    if (slotIndex < prevCount) {
      return WindowSlotResolution(WindowSlotKind.prev, slotIndex);
    }
    if (slotIndex < prevCount + currentCount) {
      return WindowSlotResolution(WindowSlotKind.current, slotIndex - prevCount);
    }
    return WindowSlotResolution(
      WindowSlotKind.next,
      slotIndex - prevCount - currentCount,
    );
  }

  static int resolveInitialLocalIndex({
    required int pageCount,
    required int requestedIndex,
    required ChapterStartAnchor anchor,
  }) {
    if (pageCount <= 0) return 0;
    if (anchor == ChapterStartAnchor.end) return pageCount - 1;
    return requestedIndex.clamp(0, pageCount - 1);
  }
}
