import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/runtime.dart';
import '../../shared/models/music.dart';
import '../../shared/models/preferences.dart';
import '../../shared/widgets/artwork.dart';
import '../../shared/widgets/common.dart';
import '../library/library_state.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late Future<int> _cache = ref.read(mediaProvider).cacheSize();
  MotionLevel _lastMotion = MotionLevel.full;

  Future<void> _update(Preferences Function(Preferences) change) async {
    try {
      await ref.read(preferencesProvider.notifier).update(change);
    } catch (error) {
      if (mounted) showNotice(context, displayError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesProvider);
    final library = ref.watch(libraryStatusProvider);
    final stats = ref.watch(statsProvider).value;
    final media = ref.read(mediaProvider);
    return CustomScrollView(
      slivers: [
        const SliverAppBar(pinned: true, title: Text('Settings')),
        SliverList.list(
          children: [
            const SectionHeading('Appearance'),
            _ChoiceSetting<Appearance>(
              title: 'Theme',
              icon: Icons.dark_mode_outlined,
              value: prefs.appearance,
              options: const {
                Appearance.light: 'Light',
                Appearance.dark: 'Dark',
                Appearance.system: 'Follow system',
              },
              onChanged: (value) =>
                  _update((prefs) => prefs.copyWith(appearance: value)),
            ),
            _ChoiceSetting<MotionLevel>(
              title: 'Animation intensity',
              icon: Icons.animation_rounded,
              value: prefs.motion,
              options: const {
                MotionLevel.full: 'Full',
                MotionLevel.soft: 'Soft',
                MotionLevel.off: 'Off',
              },
              onChanged: (value) {
                if (value != MotionLevel.off) _lastMotion = value;
                _update((prefs) => prefs.copyWith(motion: value));
              },
            ),
            SwitchListTile(
              title: const Text('Reduce motion'),
              subtitle: const Text(
                'Also follows Android’s accessibility setting',
              ),
              value: prefs.motion == MotionLevel.off,
              onChanged: (off) {
                if (off) _lastMotion = prefs.motion;
                _update(
                  (prefs) => prefs.copyWith(
                    motion: off ? MotionLevel.off : _lastMotion,
                  ),
                );
              },
            ),
            const SizedBox(height: 18),
            const SectionHeading('Music library'),
            if (media.scansDevice)
              ListTile(
                leading: const Icon(Icons.refresh_rounded),
                title: const Text('Rescan device'),
                subtitle: Text(
                  library.scanning
                      ? 'Scanning music…'
                      : 'Look for new and changed audio files',
                ),
                trailing: library.scanning
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : null,
                onTap: library.scanning
                    ? null
                    : () {
                        final controller = ref.read(
                          libraryStatusProvider.notifier,
                        );
                        if (library.access) {
                          unawaited(controller.scan());
                        } else {
                          unawaited(controller.requestAccess());
                        }
                      },
              ),
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: const Text('Import audio files'),
              onTap: () => importMusic(context, ref),
            ),
            SwitchListTile(
              title: const Text('Hide short audio'),
              subtitle: const Text('Hide clips shorter than 30 seconds'),
              value: prefs.hideShort,
              onChanged: (value) =>
                  _update((prefs) => prefs.copyWith(hideShort: value)),
            ),
            ListTile(
              leading: const Icon(Icons.folder_off_outlined),
              title: const Text('Excluded folders'),
              subtitle: Text('${prefs.excluded.length} excluded'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _chooseFolders(prefs),
            ),
            const SizedBox(height: 18),
            const SectionHeading('Playback'),
            SwitchListTile(
              title: const Text('Remember playback'),
              subtitle: const Text('Restore the queue and position on pause'),
              value: prefs.resume,
              onChanged: (value) =>
                  _update((prefs) => prefs.copyWith(resume: value)),
            ),
            _ChoiceSetting<InterruptionMode>(
              title: 'Brief interruptions',
              icon: Icons.hearing_rounded,
              value: prefs.interruption,
              options: const {
                InterruptionMode.duck: 'Lower volume',
                InterruptionMode.pause: 'Pause playback',
              },
              onChanged: (value) =>
                  _update((prefs) => prefs.copyWith(interruption: value)),
            ),
            SwitchListTile(
              title: const Text('Resume after interruptions'),
              subtitle: const Text('Resume after temporary audio focus loss'),
              value: prefs.resumeAfterInterruption,
              onChanged: (value) => _update(
                (prefs) => prefs.copyWith(resumeAfterInterruption: value),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.bar_chart_rounded),
              title: const Text('Listening history'),
              subtitle: Text(
                stats == null
                    ? 'Loading…'
                    : '${stats.count} plays  ·  ${clockLabel(stats.time)} listened',
              ),
            ),
            const SizedBox(height: 18),
            const SectionHeading('Storage'),
            FutureBuilder<int>(
              future: _cache,
              builder: (context, snapshot) => ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('Clear artwork cache'),
                subtitle: Text(
                  snapshot.hasError
                      ? 'Cache size unavailable'
                      : snapshot.hasData
                      ? '${((snapshot.data ?? 0) / 1048576).toStringAsFixed(1)} MB on device'
                      : 'Calculating…',
                ),
                onTap: () async {
                  try {
                    await media.clearCache();
                    if (!mounted) return;
                    PaintingBinding.instance.imageCache.clear();
                    ref.invalidate(artworkProvider);
                    setState(() => _cache = media.cacheSize());
                    if (context.mounted) {
                      showNotice(context, 'Artwork cache cleared');
                    }
                  } catch (error) {
                    if (context.mounted) {
                      showNotice(context, displayError(error));
                    }
                  }
                },
              ),
            ),
            const SizedBox(height: 18),
            const SectionHeading('About'),
            const ListTile(
              leading: MidnightMark(),
              title: Text('Athene'),
              subtitle: Text(
                'Version 1.0.0 · Offline music player\n'
                'Solar icons by 480 Design · CC BY 4.0',
              ),
              isThreeLine: true,
            ),
            const SizedBox(height: 26),
          ],
        ),
      ],
    );
  }

  Future<void> _chooseFolders(Preferences prefs) async {
    final selected = Set<String>.of(prefs.excluded);
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final folders = {
            ...?ref.watch(foldersProvider).value,
            ...prefs.excluded,
          }.toList()..sort();
          return StatefulBuilder(
            builder: (context, modify) => AlertDialog(
              title: const Text('Excluded folders'),
              scrollable: true,
              content: SizedBox(
                width: 360,
                child: folders.isEmpty
                    ? const Text(
                        'Folders appear after you scan or import music.',
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final folder in folders)
                            CheckboxListTile(
                              title: Text(folder),
                              value: selected.contains(folder),
                              contentPadding: EdgeInsets.zero,
                              onChanged: (checked) => modify(() {
                                if (checked ?? false) {
                                  selected.add(folder);
                                } else {
                                  selected.remove(folder);
                                }
                              }),
                            ),
                        ],
                      ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, selected),
                  child: const Text('Save'),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (result != null && mounted) {
      await _update((prefs) => prefs.copyWith(excluded: result));
    }
  }
}

class _ChoiceSetting<T> extends StatelessWidget {
  const _ChoiceSetting({
    required this.title,
    required this.icon,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String title;
  final IconData icon;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(options[value] ?? ''),
    trailing: Icon(
      Icons.chevron_right_rounded,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    onTap: () async {
      final chosen = await showDialog<T>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(title),
          children: [
            for (final option in options.entries)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(context, option.key),
                child: Row(
                  children: [
                    Expanded(child: Text(option.value)),
                    if (option.key == value)
                      Icon(
                        Icons.check_rounded,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
      if (chosen != null && context.mounted) onChanged(chosen);
    },
  );
}
