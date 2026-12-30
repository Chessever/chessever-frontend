/// What this launch has already put in front of the reader without being
/// asked. A question that can wait for another day (the emails) stays away
/// once any of them was up.
enum LaunchPrompt {
  review,
  inAppMessage,
  starAlerts,
  notifications,
  tracking,
  update,
  email,
}

abstract final class LaunchPrompts {
  static final _shown = <LaunchPrompt>{};

  static bool get any => _shown.isNotEmpty;

  static bool had(LaunchPrompt prompt) => _shown.contains(prompt);

  static void shown(LaunchPrompt prompt) => _shown.add(prompt);
}
