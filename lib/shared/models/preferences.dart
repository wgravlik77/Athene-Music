enum Appearance { dark, light, system }

enum MotionLevel { full, soft, off }

enum InterruptionMode { duck, pause }

class Preferences {
  const Preferences({
    this.appearance = Appearance.dark,
    this.motion = MotionLevel.full,
    this.resume = true,
    this.resumeAfterInterruption = true,
    this.interruption = InterruptionMode.duck,
    this.hideShort = false,
    this.excluded = const {},
    this.introSeen = false,
  });

  factory Preferences.fromJson(Map<String, dynamic> json) => Preferences(
    appearance: switch (json['appearance']) {
      'light' => Appearance.light,
      'system' => Appearance.system,
      _ => Appearance.dark,
    },
    motion: MotionLevel.values.byName(json['motion'] as String? ?? 'full'),
    resume: json['resume'] as bool? ?? true,
    resumeAfterInterruption: json['resumeAfterInterruption'] as bool? ?? true,
    interruption: InterruptionMode.values.byName(
      json['interruption'] as String? ?? 'duck',
    ),
    hideShort: json['hideShort'] as bool? ?? false,
    excluded: (json['excluded'] as List?)?.cast<String>().toSet() ?? {},
    introSeen: json['introSeen'] as bool? ?? false,
  );

  final Appearance appearance;
  final MotionLevel motion;
  final bool resume, resumeAfterInterruption, hideShort, introSeen;
  final InterruptionMode interruption;
  final Set<String> excluded;

  Preferences copyWith({
    Appearance? appearance,
    MotionLevel? motion,
    bool? resume,
    bool? resumeAfterInterruption,
    InterruptionMode? interruption,
    bool? hideShort,
    Set<String>? excluded,
    bool? introSeen,
  }) => Preferences(
    appearance: appearance ?? this.appearance,
    motion: motion ?? this.motion,
    resume: resume ?? this.resume,
    resumeAfterInterruption:
        resumeAfterInterruption ?? this.resumeAfterInterruption,
    interruption: interruption ?? this.interruption,
    hideShort: hideShort ?? this.hideShort,
    excluded: excluded ?? this.excluded,
    introSeen: introSeen ?? this.introSeen,
  );

  Map<String, Object?> toJson() => {
    'appearance': appearance.name,
    'motion': motion.name,
    'resume': resume,
    'resumeAfterInterruption': resumeAfterInterruption,
    'interruption': interruption.name,
    'hideShort': hideShort,
    'excluded': excluded.toList(),
    'introSeen': introSeen,
  };
}

enum RepeatSetting { off, all, one }

class Session {
  const Session({
    required this.queue,
    required this.index,
    required this.position,
    required this.repeat,
    required this.shuffle,
    this.order = const [],
  });

  factory Session.fromJson(Map<String, dynamic> json) => Session(
    queue: (json['queue'] as List).cast<String>(),
    index: json['index'] as int,
    position: Duration(milliseconds: json['position'] as int),
    repeat: RepeatSetting.values.byName(json['repeat'] as String),
    shuffle: json['shuffle'] as bool,
    order: (json['order'] as List?)?.cast<int>() ?? [],
  );

  final List<String> queue;
  final int index;
  final Duration position;
  final RepeatSetting repeat;
  final bool shuffle;
  final List<int> order;
  String? get currentTrackId =>
      index >= 0 && index < queue.length ? queue[index] : null;

  Map<String, Object?> toJson() => {
    'queue': queue,
    'index': index,
    'currentTrackId': currentTrackId,
    'position': position.inMilliseconds,
    'repeat': repeat.name,
    'shuffle': shuffle,
    'order': order,
  };
}
