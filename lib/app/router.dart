import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/home/home_screen.dart';
import '../features/library/collection_screen.dart';
import '../features/library/library_screen.dart';
import '../features/player/mini_player.dart';
import '../features/player/now_playing_screen.dart';
import '../features/search/search_screen.dart';
import '../features/settings/settings_screen.dart';
import '../shared/models/music.dart';
import '../shared/models/preferences.dart';
import '../shared/widgets/common.dart';
import '../shared/widgets/solar_icon.dart';
import 'motion/motion.dart';
import 'providers.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final root = GlobalKey<NavigatorState>();
  final shell = GlobalKey<NavigatorState>();
  Duration transitionDuration(BuildContext context, Duration duration) {
    final motion = ref.read(preferencesProvider).motion;
    if (motion == MotionLevel.off ||
        (MediaQuery.maybeOf(context)?.disableAnimations ?? false)) {
      return Duration.zero;
    }
    return motion == MotionLevel.soft ? duration * .55 : duration;
  }

  final router = GoRouter(
    navigatorKey: root,
    initialLocation: '/home',
    routes: [
      GoRoute(path: '/', redirect: (_, _) => '/home'),
      ShellRoute(
        navigatorKey: shell,
        builder: (context, state, child) =>
            _MusicShell(navigation: child, location: state.uri.path),
        routes: [
          StatefulShellRoute(
            builder: (context, state, branch) => branch,
            navigatorContainerBuilder: (context, navigation, children) =>
                _TabStack(index: navigation.currentIndex, children: children),
            branches: [
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/home',
                    pageBuilder: (context, state) => NoTransitionPage(
                      key: state.pageKey,
                      child: const HomeScreen(),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/library',
                    pageBuilder: (context, state) => NoTransitionPage(
                      key: state.pageKey,
                      child: const LibraryScreen(),
                    ),
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: '/search',
                    pageBuilder: (context, state) => NoTransitionPage(
                      key: state.pageKey,
                      child: const SearchScreen(),
                    ),
                  ),
                ],
              ),
            ],
          ),
          GoRoute(
            path: '/collection/:kind/:id',
            pageBuilder: (context, state) {
              final kind = CollectionKind.values
                  .where((kind) => kind.name == state.pathParameters['kind'])
                  .firstOrNull;
              return _motionPage(
                state,
                transitionDuration(context, MidnightMotion.reveal),
                kind == null
                    ? const _RouteError()
                    : CollectionScreen(
                        kind: kind,
                        id: state.pathParameters['id']!,
                      ),
              );
            },
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => _motionPage(
              state,
              transitionDuration(context, MidnightMotion.reveal),
              const SettingsScreen(),
            ),
          ),
        ],
      ),
      GoRoute(
        path: '/player',
        parentNavigatorKey: root,
        pageBuilder: (context, state) => _motionPage(
          state,
          transitionDuration(context, MidnightMotion.player),
          const NowPlayingScreen(),
          player: true,
        ),
      ),
    ],
    errorBuilder: (_, _) => const _RouteError(),
  );
  ref.onDispose(router.dispose);
  return router;
});

CustomTransitionPage<void> _motionPage(
  GoRouterState state,
  Duration duration,
  Widget child, {
  bool player = false,
}) => CustomTransitionPage<void>(
  key: state.pageKey,
  child: child,
  transitionDuration: duration,
  reverseTransitionDuration: duration * .81,
  transitionsBuilder: (context, primary, secondary, child) {
    if (duration == Duration.zero) return child;
    final curve = primary.drive(CurveTween(curve: MidnightMotion.curve));
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(
          begin: Offset(0, player ? .12 : .045),
          end: Offset.zero,
        ).animate(curve),
        child: ScaleTransition(
          scale: Tween(begin: player ? .975 : .99, end: 1.0).animate(curve),
          child: child,
        ),
      ),
    );
  },
);

class _MusicShell extends StatelessWidget {
  const _MusicShell({required this.navigation, required this.location});
  final Widget navigation;
  final String location;
  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: true,
    body: SafeArea(bottom: false, child: navigation),
    bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom > 0
        ? null
        : SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const MiniPlayer(),
                AnimatedBottomNavigation(location: location),
              ],
            ),
          ),
  );
}

class AnimatedBottomNavigation extends ConsumerWidget {
  const AnimatedBottomNavigation({super.key, required this.location});
  final String location;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Row(
        children: [
          for (final destination in const [
            ('Home', 'home-2'),
            ('Library', 'library'),
            ('Search', 'magnifer'),
          ])
            Expanded(
              child: _NavButton(
                destination: destination,
                selected: location == '/${destination.$1.toLowerCase()}',
                duration: duration,
                onTap: () => context.go('/${destination.$1.toLowerCase()}'),
              ),
            ),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.destination,
    required this.selected,
    required this.duration,
    required this.onTap,
  });
  final (String, String) destination;
  final bool selected;
  final Duration duration;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final iconColor = selected ? scheme.onPrimary : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: destination.$1,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(15),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: duration,
                  width: 42,
                  height: 27,
                  decoration: BoxDecoration(
                    color: selected ? scheme.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: AnimatedScale(
                    scale: selected ? 1.07 : 1,
                    duration: duration,
                    curve: MidnightMotion.spring,
                    child: Center(
                      child: SolarIcon(
                        destination.$2,
                        size: 21,
                        color: iconColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  destination.$1,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: selected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TabStack extends ConsumerWidget {
  const _TabStack({required this.index, required this.children});
  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final duration = MidnightMotion.time(context, ref, MidnightMotion.quick);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final (position, navigator) in children.indexed)
          Offstage(
            offstage: position != index,
            child: TickerMode(
              enabled: position == index,
              child: AnimatedOpacity(
                opacity: position == index ? 1 : 0,
                duration: duration,
                child: navigator,
              ),
            ),
          ),
      ],
    );
  }
}

class _RouteError extends StatelessWidget {
  const _RouteError();
  @override
  Widget build(BuildContext context) => Scaffold(
    body: EmptyLibraryState(
      icon: Icons.explore_off_outlined,
      title: 'Page unavailable',
      message: 'Return to the library to keep listening.',
      actionLabel: 'Library',
      onAction: () => context.go('/library'),
    ),
  );
}
