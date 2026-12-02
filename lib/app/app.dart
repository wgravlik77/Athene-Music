import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/onboarding/onboarding_screen.dart';
import '../shared/models/preferences.dart';
import '../shared/widgets/common.dart';
import 'motion/motion.dart';
import 'providers.dart';
import 'router.dart';
import 'runtime.dart';
import 'theme/midnight_theme.dart';

class MidnightBootstrap extends StatefulWidget {
  const MidnightBootstrap({super.key, this.initialize = MidnightRuntime.open});
  final Future<MidnightRuntime> Function() initialize;
  @override
  State<MidnightBootstrap> createState() => _MidnightBootstrapState();
}

class _MidnightBootstrapState extends State<MidnightBootstrap> {
  late Future<MidnightRuntime> _runtime = widget.initialize();

  @override
  Widget build(BuildContext context) => FutureBuilder<MidnightRuntime>(
    future: _runtime,
    builder: (context, snapshot) {
      if (snapshot.data case final runtime?) {
        return ProviderScope(
          overrides: [runtimeProvider.overrideWithValue(runtime)],
          child: const MidnightApp(),
        );
      }
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Athene',
        theme: midnightDarkTheme,
        builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: midnightSystemOverlay(Theme.of(context).brightness),
          child: child!,
        ),
        home: Scaffold(
          body: snapshot.hasError
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const MidnightMark(),
                        const SizedBox(height: 15),
                        const Text('Couldn’t open Athene'),
                        const SizedBox(height: 10),
                        Text(
                          displayError(snapshot.error!),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: () =>
                              setState(() => _runtime = widget.initialize()),
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                )
              : const _Splash(),
        ),
      );
    },
  );
}

class _Splash extends StatelessWidget {
  const _Splash();
  @override
  Widget build(BuildContext context) => Center(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 340),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MidnightMark(size: 66),
          const SizedBox(height: 18),
          Text(
            'Athene',
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(letterSpacing: 3.1),
          ),
        ],
      ),
      builder: (_, value, child) => Opacity(opacity: value, child: child),
    ),
  );
}

class MidnightApp extends ConsumerStatefulWidget {
  const MidnightApp({super.key});
  @override
  ConsumerState<MidnightApp> createState() => _MidnightAppState();
}

class _MidnightAppState extends ConsumerState<MidnightApp>
    with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<String>? _errors;
  StreamSubscription<bool>? _mediaNotification;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _errors = ref.read(playerProvider).errors.stream.listen((message) {
      _messenger.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
        );
    });
    _mediaNotification = AudioService.notificationClicked.listen((clicked) {
      if (!clicked) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            !ref.read(preferencesProvider).introSeen ||
            ref.read(playerProvider).frame.value.current == null) {
          return;
        }
        final router = ref.read(routerProvider);
        if (router.routeInformationProvider.value.uri.path != '/player') {
          unawaited(router.push<void>('/player'));
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed != _foreground && mounted) {
      setState(() => _foreground = resumed);
    }
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(ref.read(libraryStatusProvider.notifier).foreground());
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        unawaited(ref.read(playerProvider).checkpoint());
      case AppLifecycleState.inactive:
        break;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_errors?.cancel());
    unawaited(_mediaNotification?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final preferences = ref.watch(preferencesProvider);
    ref.watch(libraryStatusProvider.notifier);
    return MaterialApp.router(
      routerConfig: router,
      scaffoldMessengerKey: _messenger,
      title: 'Athene',
      debugShowCheckedModeBanner: false,
      theme: midnightLightTheme,
      darkTheme: midnightDarkTheme,
      themeMode: switch (preferences.appearance) {
        Appearance.dark => ThemeMode.dark,
        Appearance.light => ThemeMode.light,
        Appearance.system => ThemeMode.system,
      },
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: midnightSystemOverlay(Theme.of(context).brightness),
        child: TickerMode(
          enabled: _foreground,
          child: AnimatedSwitcher(
            duration:
                preferences.motion == MotionLevel.off ||
                    MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : MidnightMotion.reveal,
            child: preferences.introSeen ? child! : const OnboardingScreen(),
          ),
        ),
      ),
    );
  }
}
