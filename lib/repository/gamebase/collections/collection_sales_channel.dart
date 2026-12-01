import 'package:flutter/foundation.dart';

/// Where this build may sell a collection (CONTRACT §2.2): the `offers`
/// query parameter on every gamebase collections read, and the `channel` of
/// the purchase function. The phone sells through its own store only.
enum CollectionSalesChannel {
  appStore('app_store'),
  playStore('play_store');

  const CollectionSalesChannel(this.apiValue);

  final String apiValue;
}

/// Set by tests to pin (or, with [debugNoCollectionSalesChannel], drop) the
/// channel this build reports.
@visibleForTesting
CollectionSalesChannel? debugCollectionSalesChannelOverride;

/// Set by tests to make this build report no channel at all.
@visibleForTesting
bool debugNoCollectionSalesChannel = false;

/// `app_store` on iOS and `play_store` on Android. Null anywhere else (the
/// web, desktop hosts): no `offers` is sent, so the server leaves paid
/// collections out, as it does for an old build.
CollectionSalesChannel? currentCollectionSalesChannel() {
  if (debugNoCollectionSalesChannel) return null;
  final pinned = debugCollectionSalesChannelOverride;
  if (pinned != null) return pinned;
  if (kIsWeb) return null;
  return switch (defaultTargetPlatform) {
    TargetPlatform.iOS => CollectionSalesChannel.appStore,
    TargetPlatform.android => CollectionSalesChannel.playStore,
    _ => null,
  };
}
