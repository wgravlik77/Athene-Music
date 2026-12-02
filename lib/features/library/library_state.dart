import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/runtime.dart';
import '../../shared/widgets/common.dart';

Future<void> importMusic(BuildContext context, WidgetRef ref) async {
  try {
    final count = await ref.read(libraryStatusProvider.notifier).importAudio();
    if (count > 0 && context.mounted) {
      showNotice(
        context,
        'Imported $count audio ${count == 1 ? 'file' : 'files'}',
      );
    }
  } catch (error) {
    if (context.mounted) showNotice(context, displayError(error));
  }
}

class LibraryEmpty extends ConsumerWidget {
  const LibraryEmpty({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(libraryStatusProvider);
    final controller = ref.read(libraryStatusProvider.notifier);
    final platformScan = ref.watch(mediaProvider).scansDevice;
    if (status.scanning) {
      return const Padding(
        padding: EdgeInsets.only(top: 10),
        child: LoadingSkeleton(),
      );
    }
    if (status.error case final error?) {
      return EmptyLibraryState(
        icon: Icons.sync_problem_rounded,
        title: 'Couldn’t scan music',
        message: error,
        actionLabel: 'Try again',
        onAction: () => unawaited(controller.scan()),
        secondaryLabel: 'Import files',
        onSecondary: () => importMusic(context, ref),
      );
    }
    if (!status.access) {
      return EmptyLibraryState(
        icon: Icons.lock_outline_rounded,
        title: 'Allow access to music',
        message: 'Allow audio access to show the songs stored on your device.',
        actionLabel: 'Allow access',
        onAction: () async {
          final granted = await controller.requestAccess();
          if (!granted && context.mounted) {
            showNotice(
              context,
              'You can allow Music and audio in App settings.',
            );
          }
        },
        secondaryLabel: 'App settings',
        onSecondary: () => ref.read(mediaProvider).openSettings(),
      );
    }
    return EmptyLibraryState(
      icon: Icons.library_music_outlined,
      title: 'Your library is empty',
      message: 'Add audio to your device or import files to start listening.',
      actionLabel: 'Import files',
      onAction: () => importMusic(context, ref),
      secondaryLabel: platformScan ? 'Scan again' : null,
      onSecondary: platformScan ? () => unawaited(controller.scan()) : null,
    );
  }
}
