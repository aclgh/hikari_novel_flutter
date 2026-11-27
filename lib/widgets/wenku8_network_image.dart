import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:hikari_novel_flutter/common/image_url_helper.dart';
import 'package:hikari_novel_flutter/common/log.dart';
import 'package:hikari_novel_flutter/service/api_service.dart';

class Wenku8NetworkImage extends StatefulWidget {
  final String imageUrl;
  final BoxFit? fit;
  final double? width;
  final double? height;
  final double? minPlaceholderHeight;
  final bool compactError;

  const Wenku8NetworkImage({
    super.key,
    required this.imageUrl,
    this.fit,
    this.width,
    this.height,
    this.minPlaceholderHeight,
    this.compactError = false,
  });

  static String shortError(Object error) {
    var msg = error.toString().replaceAll('\n', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (msg.startsWith('Exception: ')) {
      msg = msg.substring('Exception: '.length).trim();
    }
    if (msg.isEmpty) {
      return 'Load failed';
    }
    return msg;
  }

  @override
  State<Wenku8NetworkImage> createState() => _Wenku8NetworkImageState();
}

class _Wenku8NetworkImageState extends State<Wenku8NetworkImage> {
  late List<String> _candidates;
  int _candidateIndex = 0;
  int _retryNonce = 0;
  int? _scheduledFallbackIndex;

  @override
  void initState() {
    super.initState();
    _candidates = ImageUrlHelper.fallbackCandidates(widget.imageUrl);
  }

  @override
  void didUpdateWidget(covariant Wenku8NetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.imageUrl != oldWidget.imageUrl) {
      _candidates = ImageUrlHelper.fallbackCandidates(widget.imageUrl);
      _candidateIndex = 0;
      _retryNonce = 0;
      _scheduledFallbackIndex = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_candidates.isEmpty) {
      return _buildErrorDisplay(context, 'Invalid image URL');
    }

    final currentUrl = _candidates[_candidateIndex];
    return CachedNetworkImage(
      key: ValueKey('${currentUrl}_$_retryNonce'),
      imageUrl: currentUrl,
      httpHeaders: ApiService.instance.imageHeaders,
      fit: widget.fit,
      width: widget.width,
      height: widget.height,
      progressIndicatorBuilder: (context, url, downloadProgress) {
        final indicator = Center(child: CircularProgressIndicator(value: downloadProgress.progress));
        if (widget.minPlaceholderHeight != null) {
          return SizedBox(height: widget.minPlaceholderHeight, width: widget.width, child: indicator);
        }
        return indicator;
      },
      errorWidget: (context, url, error) {
        Log.e('Image load failed ($currentUrl): $error');
        if (_candidateIndex + 1 < _candidates.length) {
          if (_scheduledFallbackIndex != _candidateIndex) {
            _scheduledFallbackIndex = _candidateIndex;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (_candidateIndex + 1 < _candidates.length) {
                setState(() {
                  _candidateIndex++;
                });
              }
            });
          }
          const indicator = Center(child: CircularProgressIndicator());
          if (widget.minPlaceholderHeight != null) {
            return SizedBox(height: widget.minPlaceholderHeight, width: widget.width, child: indicator);
          }
          return indicator;
        }
        return _buildErrorDisplay(context, Wenku8NetworkImage.shortError(error));
      },
    );
  }

  Widget _buildErrorDisplay(BuildContext context, String msg) {
    final content = Center(
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image_outlined, size: widget.compactError ? 20 : 28),
            const SizedBox(height: 4),
            Text(
              msg,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );

    if (!widget.compactError) {
      return SizedBox(
        height: widget.minPlaceholderHeight,
        width: widget.width,
        child: InkWell(
          onTap: () {
            setState(() {
              _candidateIndex = 0;
              _retryNonce++;
              _scheduledFallbackIndex = null;
            });
          },
          child: content,
        ),
      );
    }

    return SizedBox(width: widget.width, height: widget.height, child: content);
  }
}
