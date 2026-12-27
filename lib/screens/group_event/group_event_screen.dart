import 'dart:async';

import 'package:chessever2/repository/local_storage/local_storage_repository.dart';
import 'package:chessever2/screens/group_event/directory/events_directory_screen.dart';
import 'package:chessever2/utils/haptic_feedback_service.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The Events section's lists: Past | Current | Upcoming
/// ([eventsHomeCategories]), plus [search] while a query is active. The
/// personalised feed is not an Events list; it lives in For You > Today.
enum GroupEventCategory { past, current, upcoming, search }

/// The Events segments shown when no search is active, in display order.
const eventsHomeCategories = <GroupEventCategory>[
  GroupEventCategory.past,
  GroupEventCategory.current,
  GroupEventCategory.upcoming,
];

/// The segments the Events switcher renders. Search is appended (never
/// inserted) so the home segments keep their page index while a query runs.
List<GroupEventCategory> visibleEventCategories({
  required bool hasActiveSearch,
}) => hasActiveSearch
    ? const [...eventsHomeCategories, GroupEventCategory.search]
    : eventsHomeCategories;

/// Provider for the current search query used in search tab
final searchTabQueryProvider = StateProvider<String>((ref) => '');

final _mappedName = {
  GroupEventCategory.past: 'Past',
  GroupEventCategory.current: 'Current',
  GroupEventCategory.upcoming: 'Upcoming',
  GroupEventCategory.search: 'Search',
};

/// The list Events opens on unless a Premium viewer picked another (hold a
/// segment, or hold the dock's Events slot while on it). Search is a
/// transient segment, never a start page.
const GroupEventCategory kDefaultEventsCategory = GroupEventCategory.current;

const String defaultEventsCategoryPrefsKey = 'default_events_tab_v1';

GroupEventCategory readDefaultEventsCategory() {
  final name = SharedPreferencesService.instance.prefsOrNull?.getString(
    defaultEventsCategoryPrefsKey,
  );
  if (name == null) return kDefaultEventsCategory;
  for (final category in eventsHomeCategories) {
    if (category.name == name) return category;
  }
  return kDefaultEventsCategory;
}

Future<void> writeDefaultEventsCategory(GroupEventCategory category) async {
  assert(eventsHomeCategories.contains(category));
  final prefs =
      SharedPreferencesService.instance.prefsOrNull ??
      await SharedPreferencesService.instance.ensureInitialized();
  await prefs?.setString(defaultEventsCategoryPrefsKey, category.name);
}

/// The Events segment label, shared with the start-screen confirmation.
String groupEventCategoryLabel(GroupEventCategory category) =>
    _mappedName[category]!;

final selectedGroupCategoryProvider = StateProvider<GroupEventCategory>(
  (ref) => readDefaultEventsCategory(),
);

/// A link to an Events list closes an open Events search, even when it
/// targets the category already selected underneath the search results.
final eventsListLinkRequestProvider = StateProvider<int>((ref) => 0);

final groupEventSearchTabControllerProvider =
    Provider<GroupEventSearchTabController>(GroupEventSearchTabController.new);

class GroupEventSearchTabController {
  GroupEventSearchTabController(this._ref);

  final Ref _ref;
  GroupEventCategory _categoryBeforeSearch = readDefaultEventsCategory();

  /// The list Events returns to when the search ends: the one the viewer was
  /// on before it began.
  GroupEventCategory get categoryBeforeSearch => _categoryBeforeSearch;

  void showSearch() {
    final currentCategory = _ref.read(selectedGroupCategoryProvider);
    if (currentCategory != GroupEventCategory.search) {
      _categoryBeforeSearch = currentCategory;
    }
    _ref.read(selectedGroupCategoryProvider.notifier).state =
        GroupEventCategory.search;
  }

  void restorePreviousTab() {
    if (_ref.read(selectedGroupCategoryProvider) != GroupEventCategory.search) {
      return;
    }
    _ref.read(selectedGroupCategoryProvider.notifier).state =
        _categoryBeforeSearch;
  }
}

/// Opens the Events page pushed with its back ([eventsScreenRoute]).
/// Discovery's Events tile comes through here; the dock's Events section is
/// [EventsDirectoryScreen].
Future<void> openEventsScreen(BuildContext context) async {
  HapticFeedbackService.navigation();
  final container = ProviderScope.containerOf(context, listen: false);
  final previous = container.read(selectedGroupCategoryProvider);
  final linkToken = container.read(eventsListLinkRequestProvider);
  await Navigator.of(context).push(eventsScreenRoute());
  // The pushed page shares the selected period with the dock; put the dock's
  // back when it closes, unless a link chose a period meanwhile.
  if (container.read(eventsListLinkRequestProvider) == linkToken) {
    container.read(selectedGroupCategoryProvider.notifier).state = previous;
  }
}

/// The pushed Events page's route, for a caller with no home shell to hand
/// it to ([openEventsScreen]). Named as the `/group_event_screen` route is,
/// so the store-update reminder treats it the same way.
///
/// The page is its own Scaffold (its floating buttons and snacks need one
/// of their own), so the route holds it bare.
Route<void> eventsScreenRoute() => MaterialPageRoute<void>(
  settings: const RouteSettings(name: eventsScreenRouteName),
  builder: (_) => const EventsDirectoryScreen(root: false),
);

/// The pushed Events page's route name (`main.dart`'s named route too).
const String eventsScreenRouteName = '/group_event_screen';

/// The key of Cancel in the Events search row.
const String kEventsSearchCloseKey = 'events_search_close';

/// The key of the line the dock's Events page starts on, under the bar.
const String kEventsRootPageTopKey = 'events_root_page_top';

/// The key of the Events lists' Live first button.
const String kHomeLiveFirstButtonKey = 'events_live_first_button';
