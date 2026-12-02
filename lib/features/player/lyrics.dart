import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../app/runtime.dart';
import '../../core/audio/playback_engine.dart';
import '../../core/platform/picked_text.dart';
import '../../shared/models/music.dart';
import '../../shared/widgets/common.dart';

class LyricLine {
  const LyricLine(this.time, this.text);
  final Duration time;
  final String text;
}

List<LyricLine> parseLrc(String text) {
  final timestamps = RegExp(r'\[(\d+):(\d{2})(?:[.:](\d{1,3}))?\]');
  final offset =
      int.tryParse(
        RegExp(
              r'\[offset:([+-]?\d+)\]',
              caseSensitive: false,
            ).firstMatch(text)?.group(1) ??
            '',
      ) ??
      0;
  final parsed = <LyricLine>[];
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final markers = timestamps.allMatches(line).toList();
    if (markers.isEmpty) continue;
    final words = line.substring(markers.last.end).trim();
    if (words.isEmpty) continue;
    for (final marker in markers) {
      final minutes = int.parse(marker.group(1)!);
      final seconds = int.parse(marker.group(2)!);
      if (seconds > 59) continue;
      final millis = int.parse((marker.group(3) ?? '').padRight(3, '0'));
      final time = ((minutes * 60 + seconds) * 1000 + millis + offset).clamp(
        0,
        1 << 40,
      );
      parsed.add(LyricLine(Duration(milliseconds: time), words));
    }
  }
  return parsed..sort((a, b) => a.time.compareTo(b.time));
}

int currentLyric(List<LyricLine> lyrics, Duration position) {
  var low = 0;
  var high = lyrics.length;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (lyrics[mid].time <= position) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low - 1;
}

Future<void> showLyrics(BuildContext context, WidgetRef ref, Track track) =>
    showMotionSheet<void>(context, ref, (_) => _LyricsSheet(track: track));

class _LyricsSheet extends ConsumerStatefulWidget {
  const _LyricsSheet({required this.track});
  final Track track;
  @override
  ConsumerState<_LyricsSheet> createState() => _LyricsSheetState();
}

class _LyricsSheetState extends ConsumerState<_LyricsSheet> {
  late final PlaybackEngine _engine = ref.read(playerProvider);
  late final _positions = _engine.positions;
  late Future<List<LyricLine>> _lines = _load();
  late final String _key = 'lyrics:${widget.track.id}';

  Future<List<LyricLine>> _load() async =>
      parseLrc(await ref.read(repositoryProvider).readSetting(_key) ?? '');

  Future<void> _pick() async {
    final repository = ref.read(repositoryProvider);
    try {
      final selected = await FilePicker.pickFile(type: FileType.any);
      if (selected == null) return;
      final text = await readPickedText(selected, maxMegabytes: 1);
      final lines = parseLrc(text);
      if (lines.isEmpty) {
        throw const FormatException(
          'No timestamped lyrics were found in this file.',
        );
      }
      await repository.writeSetting(_key, text);
      if (mounted) setState(() => _lines = Future.value(lines));
    } catch (error) {
      if (mounted) showNotice(context, displayError(error));
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * .62,
    child: Column(
      children: [
        SectionHeading('Lyrics', action: 'Import LRC', onAction: _pick),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              widget.track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: FutureBuilder<List<LyricLine>>(
            future: _lines,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LoadingSkeleton(rows: 3);
              }
              final lines = snapshot.data ?? const <LyricLine>[];
              if (lines.isEmpty) {
                return const EmptyLibraryState(
                  icon: Icons.lyrics_outlined,
                  title: 'No lyrics attached',
                  message: 'Import a local .lrc file for this song.',
                );
              }
              return StreamBuilder(
                stream: _positions
                    .map((position) => currentLyric(lines, position))
                    .distinct(),
                initialData: currentLyric(lines, _engine.position),
                builder: (context, active) => ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: lines.length,
                  itemBuilder: (context, index) => ListTile(
                    title: Text(
                      lines[index].text,
                      style: TextStyle(
                        color: index == active.data
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: index == active.data
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    onTap: _engine.frame.value.track?.id == widget.track.id
                        ? () => _engine.seek(lines[index].time)
                        : null,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
