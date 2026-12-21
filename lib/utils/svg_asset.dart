import 'package:flutter_svg/flutter_svg.dart';

class SvgAsset {
  static const favouriteIcon = 'assets/svgs/favorites.svg';
  static const favouriteIcon2 = 'assets/svgs/heart.svg';
  static const favouriteRedIcon = 'assets/svgs/heart_red.svg';
  static const starIcon = 'assets/svgs/star.svg';
  static const starFilledIcon = 'assets/svgs/filled_star.svg';
  static const listFilterIcon = 'assets/svgs/list-filter.svg';
  static const searchIcon = 'assets/svgs/search.svg';
  static const searchClearIcon = 'assets/svgs/search-clear.svg';
  static const headsetIcon = 'assets/svgs/headset.svg';
  static const appleIcon = 'assets/svgs/apple_logo.svg';
  static const googleIcon = 'assets/svgs/google_logo.svg';
  static const playersIcon = 'assets/svgs/players.svg';
  static const threeDots = 'assets/svgs/three_dots.svg';
  static const boardSettings = 'assets/svgs/board_settings.svg';
  static const languageIcon = 'assets/svgs/language.svg';
  static const timezoneIcon = 'assets/svgs/timezone.svg';
  static const boardColorDefault = 'assets/svgs/board_color_default.svg';
  static const boardColorBrown = 'assets/svgs/board_color_brown.svg';
  static const boardColorGreen = 'assets/svgs/board_color_green.svg';
  static const boardColorGrey = 'assets/svgs/board_color_grey.svg';
  static const boardColorOrange = 'assets/svgs/board_color_orange.svg';
  static const boardColorPurple = 'assets/svgs/board_color_purple.svg';
  static const boardColorBlue = 'assets/svgs/board_color_blue.svg';
  static const boardColorPink = 'assets/svgs/board_color_pink.svg';
  // Library/chrome book mark — not the report-classification book badge
  // (`assets/svgs/book.svg`), which is a gradient rounded-square glyph.
  static const bookIcon = 'assets/svgs/library_book.svg';
  static const addToLibraryIcon = 'assets/svgs/add_to_library.svg';
  static const tournamentPgnIcon = 'assets/svgs/pgn.svg';
  static const calendarIcon = 'assets/svgs/calendar.svg';
  static const tournamentIcon = 'assets/svgs/tournament.svg';
  static const calendarNavIcon = 'assets/svgs/calendar_nav.svg';
  static const libraryNavIcon = 'assets/svgs/library_nav.svg';
  static const feedNavIcon = 'assets/svgs/feed_nav.svg';
  static const forYouNavIcon = 'assets/svgs/for_you_nav.svg';
  static const botvinnikNavIcon = 'assets/svgs/botvinnik_nav.svg';

  /// The dock's Events mark: the trophy Events wore on the bar before 38.18,
  /// redrawn in the dock's weight (1.8 on 24, round caps and joins, one solid
  /// fill as Feed's play triangle and Botvinnik's eyes): a cup with handles,
  /// a stem that flares into its base, a star in the cup.
  static const eventsNavIcon = 'assets/svgs/events_nav.svg';
  static const searchNavIcon = 'assets/svgs/search_nav.svg';

  /// X's own mark (the About dialog's follow link).
  static const xLogo = 'assets/svgs/x_logo.svg';

  static const websiteIcon = 'assets/svgs/website.svg';
  static const infoIcon = 'assets/svgs/info.svg';
  static const premiumSelected = 'assets/svgs/selected.svg';
  static const premiumUnselected = 'assets/svgs/unselected.svg';
  static const selectedSvg = 'assets/svgs/selected.svg';
  static const chase_grid = 'assets/svgs/chase_grid.svg';
  static const classicalToolbar = 'assets/svgs/classical_toolbar.svg';
  static const boat = 'assets/svgs/chat-bot.svg';
  static const countryMan = 'assets/svgs/country_man.svg';
  static const pin = 'assets/svgs/pin.svg';
  static const unpine = 'assets/svgs/unpine.svg';
  static const active = 'assets/svgs/active.svg';

  static const share = 'assets/svgs/share.svg';
  static const zero_ads = 'assets/svgs/zero_list.svg';
  static const tour_list = 'assets/svgs/tour_list.svg';

  static const libary_book = 'assets/svgs/libary_book.svg';
  static const laptop = 'assets/svgs/laptop.svg';

  static const refresh = 'assets/svgs/refresh.svg';

  /// A camera with a plus in its body: add a video to the game (the board
  /// bar, on the laptop icon's 24pt grid and 2px stroke).
  static const left_arrow = 'assets/svgs/left_arrow.svg';

  static const right_arrow = 'assets/svgs/right_arrows.svg';
  static const chat = 'assets/svgs/chat.svg';
  static const check = 'assets/svgs/check.svg';
  static const twemoji_notebook = 'assets/svgs/twemoji_notebook.svg';
  static const folderOutline = 'assets/svgs/folder_outline.svg';

  //Hamburger Icons
  static const analysisBoard = 'assets/svgs/hamburger/analysis_board.svg';
  static const email = 'assets/svgs/hamburger/email.svg';
  static const leaveFeedback = 'assets/svgs/hamburger/leave_feedback.svg';
  static const openingExplorer = 'assets/svgs/hamburger/opening_explorer.svg';
  static const privacyPolicy = 'assets/svgs/hamburger/privacy_policy.svg';
  static const settings = 'assets/svgs/hamburger/settings.svg';
  static const versionIcon = 'assets/svgs/hamburger/version_icon.svg';

  /// The marks Home's first frame draws: the dock, Today's search button
  /// and the event cards' star and heart. The splash precaches only these
  /// (M6); [preCacheRest] takes the others after Home is up.
  static const List<String> homeFirstFrameAssets = [
    forYouNavIcon,
    eventsNavIcon,
    botvinnikNavIcon,
    feedNavIcon,
    searchNavIcon,
    searchIcon,
    starIcon,
    starFilledIcon,
    favouriteIcon2,
    favouriteRedIcon,
  ];

  /// Precaches [homeFirstFrameAssets].
  static void preCacheHome() => _preCache(homeFirstFrameAssets);

  /// Precaches every other mark in [allAssets], away from the first frames.
  static void preCacheRest() => _preCache(
    allAssets.where((asset) => !homeFirstFrameAssets.contains(asset)),
  );

  static void _preCache(Iterable<String> assets) {
    for (final asset in assets) {
      final loader = SvgAssetLoader(asset);
      svg.cache.putIfAbsent(
        loader.cacheKey(null),
        () => loader.loadBytes(null),
      );
    }
  }

  /// Every mark the app precaches.
  static const List<String> allAssets = [
    favouriteIcon,
    favouriteIcon2,
    favouriteRedIcon,
    starIcon,
    starFilledIcon,
    listFilterIcon,
    searchIcon,
    searchClearIcon,
    headsetIcon,
    appleIcon,
    googleIcon,
    playersIcon,
    threeDots,
    boardSettings,
    languageIcon,
    timezoneIcon,
    boardColorDefault,
    boardColorBrown,
    boardColorGreen,
    boardColorGrey,
    boardColorOrange,
    boardColorPurple,
    boardColorBlue,
    boardColorPink,
    bookIcon,
    addToLibraryIcon,
    tournamentPgnIcon,
    calendarIcon,
    tournamentIcon,
    calendarNavIcon,
    forYouNavIcon,
    libraryNavIcon,
    feedNavIcon,
    botvinnikNavIcon,
    eventsNavIcon,
    searchNavIcon,
    websiteIcon,
    infoIcon,
    premiumSelected,
    premiumUnselected,
    selectedSvg,
    chase_grid,
    classicalToolbar,
    boat,
    countryMan,
    pin,
    unpine,
    active,
    share,
    zero_ads,
    tour_list,
    libary_book,
    laptop,
    refresh,
    left_arrow,
    right_arrow,
    chat,
    check,
    twemoji_notebook,
    folderOutline,
    analysisBoard,
    email,
    leaveFeedback,
    openingExplorer,
    privacyPolicy,
    settings,
    versionIcon,
  ];
}
