/// Whether Toby requests carry who plays, the game's day and the running
/// clock. See `docs/toby_game_inputs.md`.
library;

import 'package:firebase_remote_config/firebase_remote_config.dart';

/// Remote Config key (Boolean). Publish `true` only once the live Gamebase
/// accepts the fields: an older one answers 400 and every position is asked
/// twice.
const tobyGameInputsConfigKey = 'toby_game_inputs_enabled';

/// The last activated value of [tobyGameInputsConfigKey]. False when it is
/// unpublished, and before Firebase is up. The app's forced-update policy
/// fetches Remote Config at every start and follows changes to this key.
bool tobyGameInputsEnabled() {
  try {
    return FirebaseRemoteConfig.instance.getBool(tobyGameInputsConfigKey);
  } catch (_) {
    return false;
  }
}
