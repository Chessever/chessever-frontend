import 'dart:async';

import 'package:chessever2/screens/library/widgets/library_context_menu.dart';
import 'package:chessever2/screens/my_prep/models/prep_models.dart';
import 'package:chessever2/screens/my_prep/prep_actions.dart';
import 'package:chessever2/screens/my_prep/prep_profile_screen.dart';
import 'package:chessever2/screens/my_prep/prep_source_actions.dart';
import 'package:chessever2/screens/my_prep/providers/prep_providers.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_common.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_source_dialog.dart';
import 'package:chessever2/screens/my_prep/widgets/prep_dialogs.dart';
import 'package:chessever2/screens/standings/providers/player_utils_provider.dart'
    show formatPlayerDisplayName;
import 'package:chessever2/theme/app_colors.dart';
import 'package:chessever2/utils/app_typography.dart';
import 'package:chessever2/utils/responsive_helper.dart';
import 'package:chessever2/utils/tablet_safe_menu.dart';
import 'package:chessever2/widgets/alert_dialog/alert_modal.dart';
import 'package:chessever2/widgets/app_snack.dart';
import 'package:chessever2/widgets/card_context_menu.dart';
import 'package:chessever2/widgets/page_header_row.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

class PrepSourcesScreen extends ConsumerWidget {
  const PrepSourcesScreen({
    super.key,
    this.profileId,
    this.playerDisplayName,
    this.knownSourceRows,
    this.ensureProfileForSource,
  });
  final String? profileId;
  final String? playerDisplayName;
  final List<Widget> Function(WidgetRef ref)? knownSourceRows;
  final Future<PrepProfile?> Function()? ensureProfileForSource;

  static Future<void> open(BuildContext context, String profileId) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => PrepSourcesScreen(profileId: profileId),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = profileId == null
        ? null
        : ref.watch(prepProfileProvider(profileId!));
    final knownRows = knownSourceRows?.call(ref) ?? const <Widget>[];
    final colors = context.colors;
    final gutter = ResponsiveHelper.adaptive(phone: 20.sp, tablet: 32.sp);
    return Scaffold(
      backgroundColor: colors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeaderRow(
              title: 'Sources',
              trailing: [
                if (profile != null)
                  CardMoreButton(
                    vertical: true,
                    tooltip: 'Profile actions',
                    color: colors.iconPrimary,
                    actions: (_) => [
                      for (final action in prepProfileMenu(
                        context,
                        ref,
                        profile,
                      ))
                        if (action.icon != Icons.add_link_rounded) action,
                    ],
                  ),
              ],
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: ResponsiveHelper.contentMaxWidth,
                    ),
                    child: profile == null && playerDisplayName == null
                        ? const SizedBox.shrink()
                        : ListView(
                            padding: EdgeInsets.fromLTRB(
                              gutter,
                              8.h,
                              gutter,
                              32.h,
                            ),
                            children: [
                              Text(
                                playerDisplayName ?? profile!.name,
                                style: AppTypography.textLgBold.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                              SizedBox(height: 20.h),
                              Material(
                                color: colors.surface,
                                borderRadius: BorderRadius.circular(12.br),
                                clipBehavior: Clip.antiAlias,
                                child: Column(
                                  children: [
                                    for (final source in PrepSource.values)
                                      for (final account
                                          in (profile?.accounts ??
                                                  const <PrepAccount>[])
                                              .where(
                                                (account) =>
                                                    account.source == source,
                                              )) ...[
                                        PrepAccountRow._settings(
                                          key: ValueKey(account.key),
                                          profile: profile!,
                                          account: account,
                                          showInlineDownload:
                                              knownSourceRows != null,
                                        ),
                                      ],
                                    ...knownRows,
                                    if (knownRows.isNotEmpty ||
                                        profile?.accounts.isNotEmpty == true)
                                      const Divider(height: 1),
                                    if (profile != null ||
                                        ensureProfileForSource != null)
                                      _addSource(context, ref, profile),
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
      ),
    );
  }

  Widget _addSource(
    BuildContext context,
    WidgetRef ref,
    PrepProfile? profile,
  ) => GlassPopupMenuButton<PrepSource>(
    key: const ValueKey('prep_add_source'),
    tooltip: 'Add source',
    color: context.colors.surfaceElevated,
    onSelected: (source) async {
      final profiles = ref.read(prepProfilesProvider.notifier);
      var created = false;
      var target = profile;
      if (target == null) {
        final held = {
          for (final p in ref.read(prepProfilesProvider).valueOrNull ?? [])
            p.id,
        };
        target = await ensureProfileForSource?.call();
        created = target != null && !held.contains(target.id);
      }
      if (target == null) return;
      try {
        if (!context.mounted) return;
        if (source == PrepSource.manual) {
          await prepImportSource(context, ref, target);
        } else {
          await prepAddAccountTo(context, ref, target, source: source);
        }
      } finally {
        // A profile made only to hold this source goes again when the
        // reader cancels: it would sync and take an opponent slot empty.
        if (created && profiles.byId(target.id)?.accounts.isEmpty == true) {
          await profiles.delete(target.id);
        }
      }
    },
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 10.h),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Add source',
                style: AppTypography.textSmBold.copyWith(
                  color: context.colors.textPrimary,
                ),
              ),
            ),
            Icon(Icons.add_rounded, color: context.colors.iconPrimary),
          ],
        ),
      ),
    ),
    itemBuilder: (_) => [
      for (final source in [...PrepSource.playerSources, PrepSource.manual])
        PopupMenuItem(
          key: ValueKey('prep_attach_${source.name}'),
          value: source,
          enabled:
              source != PrepSource.chessever ||
              profile?.databaseAccount == null,
          child: Row(
            children: [
              PrepSourceMark(source: source, size: 22.sp),
              SizedBox(width: 12.w),
              Expanded(
                child: Text(
                  source == PrepSource.manual ? 'Import PGN' : source.label,
                  style: AppTypography.textSmRegular,
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

/// One attached source: its mark, username, download state and actions.
class PrepAccountRow extends ConsumerWidget {
  const PrepAccountRow({
    super.key,
    required this.profile,
    required this.account,
    this.onOpenProfile,
  }) : _opensSettings = false,
       _showInlineDownload = false;

  // Other surfaces still use the download/details popup for their source rows.
  const PrepAccountRow._settings({
    super.key,
    required this.profile,
    required this.account,
    required bool showInlineDownload,
  }) : onOpenProfile = null,
       _showInlineDownload = showInlineDownload,
       _opensSettings = true;

  final bool _opensSettings;
  final bool _showInlineDownload;
  final PrepProfile profile;
  final PrepAccount account;

  /// Where the popup's "Go to profile" leads. Opens the profile on this
  /// source by default; a list already sitting on that profile leads back
  /// to it instead.
  final VoidCallback? onOpenProfile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final status = ref.watch(prepSyncProvider.select((s) => s[account.key]));
    final busy = status != null;
    final title = _opensSettings && account.source == PrepSource.chessever
        ? formatPlayerDisplayName(prepAccountName(account))
        : prepAccountName(account);
    return InkWell(
      key: ValueKey('prep_account_${account.key}'),
      onTap: () => _opensSettings ? _settings(context) : _details(context),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16.w, 14.h, 4.w, 14.h),
        child: Row(
          children: [
            PrepSourceMark(source: account.source, size: 24.sp),
            SizedBox(width: 14.w),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    semanticsLabel: '$title on ${account.source.label}',
                    style: AppTypography.textSmBold.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 4.h),
                  if (busy)
                    PrepShimmerText(
                      status.message,
                      semanticsLabel: 'Download progress: ${status.message}',
                      style: AppTypography.textXsRegular.copyWith(
                        color: colors.textSecondary,
                      ),
                    )
                  else
                    Text(
                      account.downloadError != null
                          ? 'Download failed · Tap for details'
                          : account.hasPendingDownload
                          ? 'Preparing on our server · Tap for details'
                          : account.source != PrepSource.manual &&
                                account.lastSyncAtMs == null &&
                                account.gameCount == 0
                          ? 'Ready to download'
                          : prepGamesLabel(account.gameCount),
                      style: AppTypography.textXsRegular.copyWith(
                        color: account.downloadError != null
                            ? colors.danger
                            : colors.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            if (_showInlineDownload &&
                !busy &&
                !account.hasPendingDownload &&
                account.source != PrepSource.manual &&
                account.lastSyncAtMs == null &&
                account.gameCount == 0)
              OutlinedButton(
                onPressed: () => prepEditDownloadOptions(
                  context,
                  ref,
                  profile,
                  account,
                  download: true,
                ),
                child: const Text('Download'),
              ),
            CardMoreButton(
              vertical: true,
              tooltip: 'Actions for $title on ${account.source.label}',
              color: colors.iconSecondary,
              actions: (_) => _opensSettings
                  ? _gameActions(context, ref)
                  : _menu(context, ref),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _settings(BuildContext context) => showAlertModal<void>(
    context: context,
    child: Consumer(
      builder: (context, ref, _) {
        final liveProfile = ref.watch(prepProfileProvider(profile.id));
        final live = liveProfile?.accounts
            .where((candidate) => candidate.key == account.key)
            .firstOrNull;
        final busy = ref.watch(
          prepSyncProvider.select((status) => status.containsKey(account.key)),
        );
        return PrepDialogCard(
          icon: PrepSourceMark(source: account.source, size: 24.sp),
          title: 'Account settings',
          subtitle:
              '${prepAccountName(live ?? account)} · ${account.source.label}',
          children: [
            if (liveProfile != null && live != null) ...[
              if (live.source != PrepSource.manual &&
                  live.lastSyncAtMs == null &&
                  live.gameCount == 0 &&
                  !live.hasPendingDownload &&
                  !busy)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.download_rounded),
                  title: const Text('Download games'),
                  onTap: () => prepEditDownloadOptions(
                    context,
                    ref,
                    liveProfile,
                    live,
                    download: true,
                  ),
                ),
              if (live.source != PrepSource.manual)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.tune_rounded),
                  title: const Text('Edit download scope'),
                  subtitle: Text(live.preferences.rangeLabel),
                  enabled: !busy,
                  onTap: busy
                      ? null
                      : () => prepEditDownloadOptions(
                          context,
                          ref,
                          liveProfile,
                          live,
                        ),
                ),
              if (busy)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.stop_rounded),
                  title: const Text('Stop download'),
                  onTap: () => ref.read(prepSyncProvider.notifier).cancel(live),
                ),
              if (live.downloadError case final error?)
                Text(error, style: TextStyle(color: context.colors.danger)),
              if (live.source.online) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.edit_rounded),
                  title: const Text('Change username'),
                  onTap: () async {
                    await prepChangeAccount(context, ref, liveProfile, live);
                    if (!context.mounted ||
                        ModalRoute.isCurrentOf(context) != true) {
                      return;
                    }
                    final current = ref.read(prepProfileProvider(profile.id));
                    if (current?.accounts.any((a) => a.key == live.key) !=
                        true) {
                      Navigator.of(context).pop();
                    }
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.open_in_new_rounded),
                  title: Text('Open ${live.source.label} profile'),
                  onTap: () => _openExternalProfile(context, live),
                ),
              ],
            ],
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ),
          ],
        );
      },
    ),
  );

  List<LibraryMenuAction> _gameActions(BuildContext context, WidgetRef ref) => [
    if (account.source != PrepSource.manual &&
        (account.lastSyncAtMs != null || account.gameCount > 0))
      LibraryMenuAction(
        icon: Icons.refresh_rounded,
        label: 'Refresh games',
        enabled: !ref.read(prepSyncProvider).containsKey(account.key),
        onSelected: () => prepRefreshAccount(context, ref, profile.id, account),
      ),
    _exportAction(context, ref),
    _detachAction(context, ref),
  ];

  /// The source's popup, and the profile when the reader asks for it there.
  Future<void> _details(BuildContext context) async {
    final toProfile = await showPrepSourceDialog(
      context,
      profileId: profile.id,
      accountKey: account.key,
    );
    if (toProfile != true || !context.mounted) return;
    if (onOpenProfile case final open?) {
      open();
    } else {
      unawaited(
        PrepProfileScreen.open(context, profile.id, accountKey: account.key),
      );
    }
  }

  List<LibraryMenuAction> _menu(BuildContext context, WidgetRef ref) => [
    LibraryMenuAction(
      icon: Icons.info_outline_rounded,
      label: 'Account details',
      onSelected: () => _details(context),
    ),
    if (account.source != PrepSource.manual)
      LibraryMenuAction(
        icon: Icons.download_rounded,
        label: ref.read(prepSyncProvider).containsKey(account.key)
            ? 'Stop download'
            : account.lastSyncAtMs == null
            ? 'Download games'
            : 'Refresh games',
        onSelected: () => ref.read(prepSyncProvider).containsKey(account.key)
            ? ref.read(prepSyncProvider.notifier).cancel(account)
            : prepDownloadSource(context, ref, profile, account),
      ),
    if (account.source != PrepSource.manual)
      LibraryMenuAction(
        icon: Icons.tune_rounded,
        label: 'Download options',
        enabled: !ref.read(prepSyncProvider).containsKey(account.key),
        onSelected: () =>
            prepEditDownloadOptions(context, ref, profile, account),
      ),
    if (account.source.online)
      LibraryMenuAction(
        icon: Icons.edit_rounded,
        label: 'Change username',
        onSelected: () => prepChangeAccount(context, ref, profile, account),
      ),
    if (account.source != PrepSource.manual)
      LibraryMenuAction(
        icon: Icons.person_outline_rounded,
        label: 'Refresh profile details',
        onSelected: () async {
          final error = await prepRefreshProfileDetails(
            ref,
            profile.id,
            account: account,
          );
          if (context.mounted) {
            showAppSnack(
              context,
              error ?? 'Profile details refreshed',
              tone: error == null ? AppSnackTone.neutral : AppSnackTone.danger,
            );
          }
        },
      ),
    if (account.source.online)
      LibraryMenuAction(
        icon: Icons.open_in_new_rounded,
        label: 'Open ${account.source.label} profile',
        onSelected: () => _openExternalProfile(context, account),
      ),
    _exportAction(context, ref),
    if (account.source != PrepSource.manual)
      LibraryMenuAction(
        icon: Icons.restart_alt_rounded,
        label: 'Download again',
        enabled: !ref.read(prepSyncProvider).containsKey(account.key),
        onSelected: () => prepReinstallSource(context, ref, profile, account),
      ),
    _detachAction(context, ref),
  ];

  LibraryMenuAction _exportAction(BuildContext context, WidgetRef ref) =>
      LibraryMenuAction(
        icon: Icons.ios_share_rounded,
        label: 'Export PGN',
        enabled:
            account.gameCount > 0 &&
            !ref.read(prepSyncProvider).containsKey(account.key),
        onSelected: () => prepExportSource(context, ref, profile, account),
      );

  LibraryMenuAction _detachAction(BuildContext context, WidgetRef ref) =>
      LibraryMenuAction(
        icon: Icons.link_off_rounded,
        label: 'Detach source',
        destructive: true,
        onSelected: () => prepDetachSource(context, ref, profile, account),
      );

  static Future<void> _openExternalProfile(
    BuildContext context,
    PrepAccount account,
  ) async {
    if (!await launchUrl(
          Uri.parse(account.profileUrl),
          mode: LaunchMode.externalApplication,
        ) &&
        context.mounted) {
      showAppSnack(
        context,
        'Could not open the profile.',
        tone: AppSnackTone.danger,
      );
    }
  }
}
