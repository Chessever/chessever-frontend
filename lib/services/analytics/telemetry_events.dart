/// Every feature-usage event the app logs through `Telemetry`, with its
/// `feature_area`. One name per user action, "Object Verbed" in Title Case,
/// so Amplitude's search finds a feature by its words ("Board", "Engine",
/// "Story") and `feature_area` groups them on one chart.
///
/// The full list with properties and call sites: docs/analytics-events.md.
/// The older events (`Tournament Opened`, `Bottom Nav Changed`, `paywall_*`,
/// purchases...) keep their names: in-app messages trigger on them.
abstract final class TelemetryEvents {
  // Navigation and screens.
  static const screenViewed = 'Screen Viewed';
  static const contextMenuOpened = 'Context Menu Opened';
  static const contextMenuActionSelected = 'Context Menu Action Selected';
  static const listFilterChanged = 'List Filter Changed';
  static const listViewChanged = 'List View Changed';
  static const onboardingStepViewed = 'Onboarding Step Viewed';
  static const onboardingPathChosen = 'Onboarding Path Chosen';
  static const onboardingStepFailed = 'Onboarding Step Failed';
  static const onboardingHomeReached = 'Onboarding Home Reached';
  static const onboardingPlayersRetried = 'Onboarding Players Retried';

  // Search.
  static const searchPerformed = 'Search Performed';
  static const searchResultSelected = 'Search Result Selected';

  // Settings and app.
  static const settingChanged = 'Setting Changed';
  static const feedbackSubmitted = 'Feedback Submitted';
  static const reviewPromptShown = 'Review Prompt Shown';
  static const updatePromptResolved = 'Update Prompt Resolved';
  static const appPatchApplied = 'App Patch Applied';
  static const permissionAnswered = 'Permission Answered';

  // Board.
  static const boardOpened = 'Board Opened';
  static const boardInteractionStarted = 'Board Interaction Started';
  static const boardSessionEnded = 'Board Session Ended';
  static const boardGameSwitched = 'Board Game Switched';
  static const boardFlipped = 'Board Flipped';
  static const boardPanelOpened = 'Board Panel Opened';
  static const boardLayoutChanged = 'Board Layout Changed';
  static const pgnExported = 'PGN Exported';
  static const pictureInPictureStarted = 'Picture In Picture Started';
  static const boardEditorOpened = 'Board Editor Opened';

  // Engine.
  static const engineToggled = 'Engine Toggled';
  static const engineSourceChanged = 'Engine Source Changed';
  static const engineSettingChanged = 'Engine Setting Changed';
  static const engineLineTapped = 'Engine Line Tapped';
  static const tobyPredictionViewed = 'Toby Prediction Viewed';

  // Game review.
  static const gameReportRequested = 'Game Report Requested';
  static const gameReportCompleted = 'Game Report Completed';
  static const gameReportFailed = 'Game Report Failed';
  static const gameReportInteracted = 'Game Report Interacted';

  // Likes.
  static const gameLikeToggled = 'Game Like Toggled';
  static const likePromptShown = 'Like Prompt Shown';
  static const likePromptAnswered = 'Like Prompt Answered';

  // Live events and players.
  static const roundChanged = 'Round Changed';
  static const tournamentDetailViewed = 'Tournament Detail Viewed';
  static const tournamentFollowChanged = 'Tournament Follow Changed';
  static const eventBarButtonTapped = 'Event Bar Button Tapped';
  static const playerProfileViewed = 'Player Profile Viewed';
  static const starAlertChoiceResolved = 'Star Alert Choice Resolved';
  static const trophyOpened = 'Trophy Opened';
  static const trophyEventOpened = 'Trophy Event Opened';

  // Home, discovery, content.
  static const contentCardOpened = 'Content Card Opened';
  static const mySpaceEdited = 'My Space Edited';
  static const storyOpened = 'Story Opened';
  static const storySessionEnded = 'Story Session Ended';
  static const videoPlayed = 'Video Played';
  static const articleOpened = 'Article Opened';
  static const raceStarted = 'Race Started';
  static const raceFinished = 'Race Finished';
  static const puzzleSolved = 'Puzzle Solved';

  // Prep, repertoire, library, gamebase.
  static const chessAccountLinked = 'Chess Account Linked';
  static const gamesImported = 'Games Imported';
  static const prepProfileCreated = 'Prep Profile Created';
  static const repertoireEdited = 'Repertoire Edited';
  static const repertoireStarToggled = 'Repertoire Star Toggled';
  static const gameSaved = 'Game Saved';
  static const folderCreated = 'Folder Created';
  static const explorerMovePlayed = 'Explorer Move Played';

  // Collections (browsing only; purchases keep their own events).
  static const collectionOpened = 'Collection Opened';

  // Paywall and gift views (views only; purchases keep their own events).
  static const paywallViewed = 'Paywall Viewed';

  // Sharing and links.
  static const contentShared = 'Content Shared';
  static const deepLinkOpened = 'Deep Link Opened';

  // Notifications.
  static const notificationOpened = 'Notification Opened';
  static const inboxItemOpened = 'Inbox Item Opened';
  static const emailChoicePromptShown = 'Email Choice Prompt Shown';
  static const emailChoiceResolved = 'Email Choice Resolved';

  // Botvinnik.
  static const botvinnikOpened = 'Botvinnik Opened';
  static const botvinnikMessageSent = 'Botvinnik Message Sent';
  static const botvinnikResponseRated = 'Botvinnik Response Rated';

  /// `feature_area` per event. Every event above must be here (a test checks).
  static const Map<String, String> featureArea = {
    screenViewed: 'navigation',
    contextMenuOpened: 'navigation',
    contextMenuActionSelected: 'navigation',
    listFilterChanged: 'navigation',
    listViewChanged: 'navigation',
    onboardingStepViewed: 'navigation',
    onboardingPathChosen: 'navigation',
    onboardingStepFailed: 'navigation',
    onboardingHomeReached: 'navigation',
    onboardingPlayersRetried: 'navigation',
    searchPerformed: 'search',
    searchResultSelected: 'search',
    settingChanged: 'settings',
    feedbackSubmitted: 'settings',
    reviewPromptShown: 'settings',
    updatePromptResolved: 'settings',
    appPatchApplied: 'settings',
    permissionAnswered: 'notifications',
    boardOpened: 'board',
    boardInteractionStarted: 'board',
    boardSessionEnded: 'board',
    boardGameSwitched: 'board',
    boardFlipped: 'board',
    boardPanelOpened: 'board',
    boardLayoutChanged: 'board',
    pgnExported: 'board',
    pictureInPictureStarted: 'board',
    boardEditorOpened: 'board',
    engineToggled: 'engine',
    engineSourceChanged: 'engine',
    engineSettingChanged: 'engine',
    engineLineTapped: 'engine',
    tobyPredictionViewed: 'engine',
    gameReportRequested: 'review',
    gameReportCompleted: 'review',
    gameReportFailed: 'review',
    gameReportInteracted: 'review',
    gameLikeToggled: 'likes',
    likePromptShown: 'likes',
    likePromptAnswered: 'likes',
    roundChanged: 'live',
    tournamentDetailViewed: 'live',
    tournamentFollowChanged: 'live',
    eventBarButtonTapped: 'live',
    playerProfileViewed: 'players',
    trophyOpened: 'players',
    trophyEventOpened: 'players',
    starAlertChoiceResolved: 'notifications',
    contentCardOpened: 'home',
    mySpaceEdited: 'home',
    storyOpened: 'stories',
    storySessionEnded: 'stories',
    videoPlayed: 'video',
    articleOpened: 'news',
    raceStarted: 'feed',
    raceFinished: 'feed',
    puzzleSolved: 'feed',
    chessAccountLinked: 'prep',
    gamesImported: 'prep',
    prepProfileCreated: 'prep',
    repertoireEdited: 'repertoire',
    repertoireStarToggled: 'repertoire',
    gameSaved: 'library',
    folderCreated: 'library',
    explorerMovePlayed: 'gamebase',
    collectionOpened: 'collections',
    paywallViewed: 'paywall',
    contentShared: 'sharing',
    deepLinkOpened: 'sharing',
    notificationOpened: 'notifications',
    inboxItemOpened: 'notifications',
    emailChoicePromptShown: 'notifications',
    emailChoiceResolved: 'notifications',
    botvinnikOpened: 'botvinnik',
    botvinnikMessageSent: 'botvinnik',
    botvinnikResponseRated: 'botvinnik',
  };
}
