import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:frek_irc/media/link_preview.dart';
import 'package:frek_irc/state/app_controller.dart';
import 'package:frek_irc/ui/theme.dart';

/// Inline media and link previews for one chat line.
class MessageAttachments extends ConsumerWidget {
  const MessageAttachments({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final settings = state.settings;
    if (settings == null) return const SizedBox.shrink();

    final media = settings.mediaPreviews ? firstMediaLink(text) : null;
    final link = media == null && settings.linkPreviews ? firstUrl(text) : null;
    if (media == null && link == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (media != null) _MediaThumb(url: media.url, kind: media.kind),
          if (link != null) _LinkCard(url: link),
        ],
      ),
    );
  }
}

class _MediaThumb extends ConsumerStatefulWidget {
  const _MediaThumb({required this.url, required this.kind});

  final String url;
  final MediaKind kind;

  @override
  ConsumerState<_MediaThumb> createState() => _MediaThumbState();
}

class _MediaThumbState extends ConsumerState<_MediaThumb> {
  late Future<File?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<File?> _load() async {
    final cache = ref.read(appControllerProvider.notifier).mediaCache;
    if (cache == null) return null;
    return cache.fetch(widget.url);
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320, maxHeight: 220),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: FutureBuilder<File?>(
          future: _future,
          builder: (context, snapshot) {
            final file = snapshot.data;
            if (snapshot.connectionState == ConnectionState.waiting) {
              return Container(
                width: 200,
                height: 120,
                color: FrekColors.surfaceHover,
                alignment: Alignment.center,
                child: const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 1.5, color: FrekColors.accent),
                ),
              );
            }
            if (file == null) return const SizedBox.shrink();
            if (widget.kind == MediaKind.video) {
              return _VideoTile(path: file.path);
            }
            return GestureDetector(
              onTap: () => _open(file.path),
              child: Image.file(
                file,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => const SizedBox.shrink(),
              ),
            );
          },
        ),
      ),
    );
  }

  static void _open(String path) {
    if (!Platform.isMacOS) return;
    Process.run('open', <String>[path]);
  }
}

class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 240,
      height: 130,
      decoration: BoxDecoration(
        color: FrekColors.code,
        border: Border.all(color: FrekColors.border),
      ),
      child: InkWell(
        onTap: () {
          if (Platform.isMacOS) Process.run('open', <String>[path]);
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.play_circle_outline_rounded, size: 30, color: FrekColors.accent),
            const SizedBox(height: 6),
            Text(
              Uri.parse(path).pathSegments.isEmpty
                  ? 'video'
                  : Uri.parse(path).pathSegments.last,
              style: FrekText.faint.copyWith(fontSize: 10.5),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _LinkCard extends ConsumerStatefulWidget {
  const _LinkCard({required this.url});

  final String url;

  @override
  ConsumerState<_LinkCard> createState() => _LinkCardState();
}

class _LinkCardState extends ConsumerState<_LinkCard> {
  late Future<LinkPreview?> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(appControllerProvider.notifier).linkPreview(widget.url);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<LinkPreview?>(
      future: _future,
      builder: (context, snapshot) {
        final preview = snapshot.data;
        if (preview == null) return const SizedBox.shrink();
        return Container(
          constraints: const BoxConstraints(maxWidth: 360),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: FrekColors.surfaceHover,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: FrekColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                preview.siteName.isEmpty ? Uri.parse(preview.url).host : preview.siteName,
                style: FrekText.faint.copyWith(fontSize: 10),
              ),
              if (preview.title.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  preview.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FrekText.base.copyWith(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ],
              if (preview.description.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  preview.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FrekText.dim.copyWith(fontSize: 11),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
