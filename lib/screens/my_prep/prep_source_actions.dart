import 'dart:async';

import 'package:chessever2/services/restart_safety.dart';
import 'package:chessever2/services/analytics/telemetry.dart';
import 'package:chessever2/services/analytics/telemetry_events.dart';

import 'dart:io';

import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_access.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart';
import 'package:chessever2/screens/my_prep/prep_space_shortcut.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/services/prep_index.dart';
import 'package:chessever2/screens/my_prep/services/prep_repository.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart'
    show prepPgnName;
import 'package:chessever2/screens/my_prep/widgets/prep_import_dialog.dart';
import 'package:chessever2/screens/my_prep/services/prep_pgn_intake.dart';
import 'package:chessever2/screens/my_prep/services/prep_pgn_player.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_options_dialog.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_source_picker.dart';
import 'package:chessever2/services/import_jobs/import_jobs_provider.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

/// Detaches [account] from [profile] after asking, deleting its downloaded
/// games on this device. Manage sources and My Games' source bar (a hold on
/// an account) both run it. True once the source is gone.
Future<bool> prepDetachSource(
  BuildContext context,
  WidgetRef ref,
  PrepProfile profile,
  PrepAccount account,
) async {
  final confirmed = await showSmoothConfirmDialog(
    context: context,
    title: account.source.online
        ? 'Detach ${account.source.label} (${account.username})?'
        : 'Detach ${account.source.label}?',
    message:
        '${account.source.online ? account.username : account.displayName ?? account.username} and its downloaded games '
        'will be removed from this profile on this device. Other sources stay attached.',
    confirmText: 'Detach',
    isDangerous: true,
  );
  if (confirmed != true || !context.mounted) return false;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await ref
        .read(prepProfilesProvider.notifier)
        .removeAccount(profile.id, account);
    if (messenger != null) {
      showAppSnackOn(messenger, '${account.username} detached');
    }
    return true;
  } catch (_) {
    if (messenger != null) {
      showAppSnackOn(
        messenger,
        'Could not remove the downloaded games. Try again.',
        tone: AppSnackTone.danger,
      );
    }
    return false;
  }
}

Future<void> prepEditDownloadOptions(
  BuildContext context,
  WidgetRef ref,
  PrepProfile profile,
  PrepAccount account, {
  bool download = false,
}) async {
  final options = await showPrepDownloadOptionsDialog(
    context,
    account: account,
    download: download,
    onDeleteDownload: () => context.mounted
        ? prepDeleteDownload(ref, profile.id, account)
        : Future.value(false),
  );
  if (options == null || !context.mounted) return;
  final live = await prepSaveDownloadOptions(ref, profile.id, account, options);
  if (!context.mounted) return;
  if (live != null && prepOptionsNeedDownload(live, download: download)) {
    await prepRefreshAccount(context, ref, profile.id, live);
  }
}

/// The editor confirms first. Keep the operation owned by the saved profile,
/// even if the editor closes before its local file work finishes.
Future<bool> prepDeleteDownload(
  WidgetRef ref,
  String profileId,
  PrepAccount account,
) => ref.read(prepProfilesProvider.notifier).deleteDownload(profileId, account);

/// Stores [options] as [account]'s download scope, once any download it has
/// running has stopped. Returns the account as saved, or null when it has
/// left the profile. Safe to outlive the widget [ref] belongs to.
Future<PrepAccount?> prepSaveDownloadOptions(
  WidgetRef ref,
  String profileId,
  PrepAccount account,
  PrepDownloadPreferences options,
) async {
  final profiles = ref.read(prepProfilesProvider.notifier);
  await ref.read(prepSyncProvider.notifier).cancelAndWait(account);
  return profiles.saveDownloadOptions(profileId, account, options);
}

/// Whether saving a scope must fetch games: a first [download] always does,
/// and games already downloaded are replaced to match the new scope.
bool prepOptionsNeedDownload(PrepAccount account, {required bool download}) =>
    download || account.lastSyncAtMs != null;

/// Starts the first download of accounts the reader just attached, so a new
/// source never sits idle. Accounts from the add dialog are [scoped]: each
/// already carries the clocks and period chosen there. Otherwise ChessEver
/// starts at once with its saved scope and the online accounts ask once
/// which clocks and period to take, as desktop does. Declining leaves them
/// ready to download later.
Future<void> prepStartDownloads(
  BuildContext context,
  WidgetRef ref,
  String profileId,
  Iterable<PrepAccount> attached, {
  bool scoped = false,
}) async {
  final sync = ref.read(prepSyncProvider.notifier);
  final profiles = ref.read(prepProfilesProvider.notifier);
  PrepAccount? live(PrepAccount account) => profiles
      .byId(profileId)
      ?.accounts
      .where((a) => a.key == account.key)
      .firstOrNull;
  final fresh = [
    for (final account in attached)
      if (live(account) case final a?
          when a.lastSyncAtMs == null && !a.downloadDeleted)
        a,
  ];
  for (final account in fresh) {
    if (scoped || account.source == PrepSource.chessever) {
      unawaited(sync.syncAccount(profileId, account));
    }
  }
  if (scoped) return;
  final online = fresh.where((a) => a.source.online).toList();
  if (online.isEmpty || !context.mounted) return;
  final options = await showPrepDownloadOptionsDialog(
    context,
    account: online.first,
    others: online.sublist(1),
    download: true,
    initial: PrepDownloadPreferences.initialFor(online.first.source),
  );
  if (options == null) return;
  for (final account in online) {
    final clocks = options.timeControls.intersection(
      PrepTimeControl.offeredBy(account.source).toSet(),
    );
    // None of the chosen clocks exist on this site: nothing to take from it.
    if (options.timeControls.isNotEmpty && clocks.isEmpty) continue;
    final chosen = PrepDownloadPreferences(
      timeControls: clocks,
      range: options.range,
      fromDate: options.fromDate,
      toDate: options.toDate,
    );
    profiles.edit(profileId, (p) {
      final current = p.accounts.where((a) => a.key == account.key).firstOrNull;
      return current == null || current.downloadDeleted
          ? p
          : p.replaceAccount(current.copyWith(preferences: chosen));
    });
    if (live(account) case final ready?) {
      unawaited(sync.syncAccount(profileId, ready));
    }
  }
}

/// Online downloads offer the saved scope before the reader starts them.
Future<void> prepDownloadSource(
  BuildContext context,
  WidgetRef ref,
  PrepProfile profile,
  PrepAccount account,
) => account.source.online
    ? prepEditDownloadOptions(context, ref, profile, account, download: true)
    : prepRefreshAccount(context, ref, profile.id, account);

Future<void> prepChangeAccount(
  BuildContext context,
  WidgetRef ref,
  PrepProfile profile,
  PrepAccount account,
) async {
  final result = await showPrepSourcePicker(
    context,
    kind: profile.kind,
    only: account.source,
    attaching: true,
    // A downloaded account's scope is already chosen; its replacement
    // takes the same games without asking again.
    askScope: account.lastSyncAtMs == null,
    existingKeys: {for (final a in profile.accounts) a.key},
  );
  if (result == null || !context.mounted) return;
  final profiles = ref.read(prepProfilesProvider.notifier);
  final picked = result.accounts.single;
  final pinProfile = prepProfileAutoPinner(context);
  final sync = ref.read(prepSyncProvider.notifier);
  final replacement = account.lastSyncAtMs == null
      ? picked
      : picked.copyWith(preferences: account.preferences);
  try {
    // The picker does not offer accounts owned by another non-favorite profile.
    final owner = profiles.owning(
      replacement.source,
      replacement.externalId ?? replacement.username,
    );
    if (owner != null && owner.id != profile.id) {
      await profiles.removeAccount(owner.id, replacement);
    }
    if (profiles.byId(profile.id)?.accounts.any((a) => a.key == account.key) !=
        true) {
      return;
    }
    // Attach first so a failed validation cannot discard the current account.
    profiles.attach(profile.id, [replacement]);
    await profiles.removeAccount(profile.id, account);
    unawaited(pinProfile(profile.id));
    unawaited(sync.syncAccount(profile.id, replacement));
  } catch (error) {
    if (context.mounted) {
      showAppSnack(
        context,
        error is PrepException
            ? error.message
            : 'Could not change this account. Try again.',
        tone: AppSnackTone.danger,
      );
    }
    return;
  }
}

Future<void> prepReinstallSource(
  BuildContext context,
  WidgetRef ref,
  PrepProfile profile,
  PrepAccount account,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final error = await ref
      .read(prepSyncProvider.notifier)
      .syncAccount(profile.id, account, force: true, reinstall: true);
  if (messenger != null) {
    showAppSnackOn(
      messenger,
      error ?? 'Games downloaded again',
      tone: error == null
          ? AppSnackTone.success
          : prepSyncStillPreparing(error)
          ? AppSnackTone.neutral
          : AppSnackTone.danger,
    );
  }
}

Future<void> prepExportSource(
  BuildContext context,
  WidgetRef ref,
  PrepProfile profile,
  PrepAccount account,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  try {
    final file = await ref.read(prepRepositoryProvider).gamesFile(account);
    if (!await file.exists() || await file.length() == 0) {
      if (messenger != null) {
        showAppSnackOn(messenger, 'Download games before exporting.');
      }
      return;
    }
    final shared = await Share.shareXFiles(
      [XFile(file.path, mimeType: 'application/x-chess-pgn')],
      subject: '${profile.name} · ${account.source.label}',
      sharePositionOrigin: origin,
    );
    Telemetry.log(TelemetryEvents.pgnExported, {
      'object': 'prep_source',
      'method': 'share',
      'import_source': account.source.name,
      'result': shared.status == ShareResultStatus.success
          ? 'completed'
          : shared.status == ShareResultStatus.dismissed
          ? 'dismissed'
          : 'unknown',
    });
  } catch (_) {
    if (messenger != null) {
      showAppSnackOn(
        messenger,
        'Could not export games.',
        tone: AppSnackTone.danger,
      );
    }
  }
}

Future<void> prepExportProfile(
  BuildContext context,
  WidgetRef ref,
  PrepProfile profile,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final box = context.findRenderObject() as RenderBox?;
  final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
  Directory? temporary;
  try {
    final repo = ref.read(prepRepositoryProvider);
    final files = [
      for (final account in profile.accounts)
        (await repo.gamesFile(account)).path,
    ];
    temporary = await Directory.systemTemp.createTemp('chessever-prep-export-');
    final path = '${temporary.path}/combined.pgn';
    final excluded = await PrepIndex.exclusions(profile.id);
    final count = await compute(_exportCombined, (path, files, excluded));
    if (count == 0) {
      if (messenger != null) {
        showAppSnackOn(messenger, 'Download games before exporting.');
      }
      return;
    }
    final shared = await Share.shareXFiles(
      [XFile(path, mimeType: 'application/x-chess-pgn')],
      subject: '${profile.name} · Combined',
      sharePositionOrigin: origin,
    );
    Telemetry.log(TelemetryEvents.pgnExported, {
      'object': 'prep_profile',
      'method': 'share',
      'games_count_bucket': TelemetryValues.countBucket(count),
      'result': shared.status == ShareResultStatus.success
          ? 'completed'
          : shared.status == ShareResultStatus.dismissed
          ? 'dismissed'
          : 'unknown',
    });
  } catch (_) {
    if (messenger != null) {
      showAppSnackOn(
        messenger,
        'Could not export games.',
        tone: AppSnackTone.danger,
      );
    }
  } finally {
    if (temporary != null && await temporary.exists()) {
      await temporary.delete(recursive: true);
    }
  }
}

int _exportCombined((String, List<String>, Set<String>) input) =>
    writeCombinedPrepGames(
      path: input.$1,
      sources: input.$2,
      excludedGames: input.$3,
    );

/// Whose games a PGN holds is read from the games themselves (see
/// [readPrepPgnPlayer]), so their side is never guessed and nobody types a
/// name. Each imported file is a source, so My Games counts it towards
/// [kFreePrepOwnSources]. Without a [profile] the files start a new one of
/// [kind], named after the player in the PGN; a new opponent counts towards
/// [kFreePrepOpponents].
Future<void> prepImportSource(
  BuildContext context,
  WidgetRef ref,
  PrepProfile? profile, {
  PrepKind kind = PrepKind.opponent,
}) async {
  if (!await prepMayAttach(context, profile, kind: kind) || !context.mounted) {
    return;
  }
  final mine = (profile?.kind ?? kind) == PrepKind.mine;
  final held = profile?.accounts.length ?? 0;
  // At the limit already, the check above let the reader on only through a
  // subscription, which may not have reached the subscription state yet:
  // the files are not counted against the free limit then.
  final subscribedPastLimit = held >= kFreePrepOwnSources;
  final container = ProviderScope.containerOf(context, listen: false);
  final repo = ref.read(prepRepositoryProvider);
  final profiles = ref.read(prepProfilesProvider.notifier);
  final pinProfile = prepProfileAutoPinner(context);
  await showPrepImportDialog(
    context,
    pickFiles: () async {
      final files = await RestartSafety.instance.during(
        () => FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pgn', 'bz2', 'zst'],
          allowMultiple: true,
          withData: false,
        ),
      );
      if (files == null || files.files.isEmpty) return null;
      if (mine &&
          !subscribedPastLimit &&
          held + files.files.length > kFreePrepOwnSources &&
          !container.read(prepUnlimitedProvider)) {
        final room = kFreePrepOwnSources - held;
        throw PrepException(
          'My Games links $kFreePrepOwnSources sources without Premium. '
          '${room == 1 ? 'Choose one file.' : 'Choose up to $room files.'}',
        );
      }
      final inputs = <PrepPgnInput>[];
      for (final file in files.files) {
        if (file.size > kPrepImportMaxBytes) {
          throw PrepException('${file.name} is larger than 64 MB.');
        }
        final bytes =
            file.bytes ??
            (file.path == null ? null : await File(file.path!).readAsBytes());
        if (bytes == null) {
          throw PrepException('Could not read ${file.name}.');
        }
        inputs.add((
          label: file.name,
          pgn: await compute(decodePrepPgn, (file.name, bytes)),
        ));
      }
      return inputs;
    },
    onImport: (inputs, {player}) async {
      if (inputs.any((input) => input.pgn.length > kPrepImportMaxBytes)) {
        throw const PrepException('Paste a PGN smaller than 64 MB.');
      }
      final reading = await compute(_readPlayer, (
        [for (final input in inputs) input.pgn],
        player != null ? [player] : [...?profile?.aliases],
      ));
      if (!reading.resolved) return reading;
      final accounts = <PrepAccount>[];
      final prepared = <PrepAccount>[];
      final String profileId;
      try {
        for (final (i, input) in inputs.indexed) {
          var account = PrepAccount(
            source: PrepSource.manual,
            username: input.label,
            // The file's name as a reader says it; [username] keeps the
            // name it was picked under.
            displayName: prepPgnName(input.label),
            externalId: '${DateTime.now().microsecondsSinceEpoch}-$i',
            playerAliases: reading.names,
            preferences: const PrepDownloadPreferences(
              range: PrepDateRange.all,
            ),
          );
          prepared.add(account);
          final target = await repo.gamesFile(account);
          final int count;
          try {
            count = await compute(_saveManual, (
              target.path,
              input.pgn,
              reading.names,
            ));
          } on PrepException catch (error) {
            throw inputs.length == 1
                ? error
                : PrepException(
                    'No games by ${reading.name} in ${input.label}.',
                  );
          }
          account = account.copyWith(
            gameCount: count,
            lastSyncAtMs: DateTime.now().millisecondsSinceEpoch,
          );
          accounts.add(account);
        }
        if (profile == null) {
          profileId = profiles
              .create(
                // A PGN starts the reader's own profile or an opponent's.
                kind: kind == PrepKind.mine ? kind : PrepKind.opponent,
                name: reading.name,
                accounts: accounts,
              )
              .id;
        } else {
          if (profiles.byId(profile.id) == null) {
            throw const PrepException('This profile was removed.');
          }
          // Validate every selected database before attaching any of them.
          profiles.attach(profile.id, accounts);
          profileId = profile.id;
        }
      } catch (_) {
        for (final account in prepared) {
          await repo.deleteGames(account);
        }
        rethrow;
      }
      // The imported games go on to the opening tree as a job of their own,
      // shown wherever the reader goes (import contract 5.1).
      final imported = profiles.byId(profileId);
      if (imported != null) {
        container
            .read(importJobsProvider.notifier)
            .pgnImported(imported, accounts);
      }
      // A shortcut failure must never roll back an imported source's files.
      unawaited(pinProfile(profileId));
      return reading;
    },
  );
}

PrepPgnReading _readPlayer((List<String>, List<String>) input) =>
    readPrepPgnPlayer(input.$1, known: input.$2);

int _saveManual((String, String, List<String>) input) => writeImportedPrepGames(
  path: input.$1,
  pgn: input.$2,
  playerNames: input.$3,
);
