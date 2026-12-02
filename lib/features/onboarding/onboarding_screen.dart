import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/motion/motion.dart';
import '../../app/providers.dart';
import '../../app/runtime.dart';
import '../../shared/widgets/artwork.dart';
import '../../shared/widgets/common.dart';
import '../library/library_state.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});
  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  bool _busy = false, _denied = false;

  Future<void> _finish({bool scan = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (scan) {
        final allowed = await ref
            .read(libraryStatusProvider.notifier)
            .requestAccess();
        if (!mounted) return;
        if (!allowed) {
          setState(() => _denied = true);
          return;
        }
      }
      await ref
          .read(preferencesProvider.notifier)
          .update((prefs) => prefs.copyWith(introSeen: true));
    } catch (error) {
      if (mounted) showNotice(context, displayError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = ref.watch(mediaProvider);
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AlbumBackground(),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 410),
                  child: Column(
                    children: [
                      MotionReveal(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const MidnightMark(),
                            const SizedBox(width: 11),
                            Text(
                              'Athene',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(letterSpacing: 2.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 25),
                      const MotionReveal(
                        order: 1,
                        child: AlbumArtwork(
                          size: 186,
                          radius: 28,
                          seed: 'onboarding',
                        ),
                      ),
                      const SizedBox(height: 24),
                      MotionReveal(
                        order: 2,
                        child: Text(
                          _denied
                              ? 'Allow audio access'
                              : 'Your music, offline.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineLarge,
                        ),
                      ),
                      const SizedBox(height: 12),
                      MotionReveal(
                        order: 3,
                        child: Text(
                          _denied
                              ? 'You can grant access in App settings or import individual audio files.'
                              : 'Play music stored on this device and keep your playlists and listening history on it.',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      MotionReveal(
                        order: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FilledButton.icon(
                              icon: _busy
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : Icon(
                                      _denied
                                          ? Icons.settings_outlined
                                          : Icons.library_music_rounded,
                                    ),
                              label: Text(
                                _busy
                                    ? 'Checking library…'
                                    : (!_denied && media.scansDevice
                                          ? 'Scan music library'
                                          : _denied
                                          ? 'Open App settings'
                                          : 'Continue'),
                              ),
                              onPressed: _busy
                                  ? null
                                  : (_denied
                                        ? media.openSettings
                                        : () =>
                                              _finish(scan: media.scansDevice)),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(
                                Icons.file_open_outlined,
                                size: 18,
                              ),
                              label: const Text('Import files'),
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      await importMusic(context, ref);
                                      if (mounted) await _finish();
                                    },
                            ),
                            TextButton(
                              onPressed: _busy ? null : _finish,
                              child: const Text('Continue without scanning'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
