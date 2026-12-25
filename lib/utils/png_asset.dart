class PngAsset {
  static const premiumIcon = 'assets/pngs/premium.webp';
  static const premium2Icon = 'assets/pngs/premium2.png';
  static const chesseverIcon = 'assets/pngs/chessever.png';
  static const fideLogo = 'assets/pngs/fide_logo.webp';
  static const newAppLogoCircle = 'assets/pngs/new_app_logo_circle.webp';
  static const newAppLogo = 'assets/pngs/new_app_logo.webp';
  // The ChessEver mark on a transparent ground: cyan squares, black king.
  static const chesseverMark = 'assets/pngs/chessever-mark.png';
  // The wordmark alone, white on a transparent ground.
  static const chesseverWordmark = 'assets/pngs/chessever-wordmark.png';
  // The referral contest's hill, one pixel per art pixel: scale it with
  // FilterQuality.none.
  static const contestHill = 'assets/pngs/contest_hill.png';
  static const botvinnikIcon = 'assets/pngs/botvinnik_icon.png';
  static const blitzIcon = 'assets/pngs/blitz.png';
  static const classicalIcon = 'assets/pngs/classical.png';
  static const rapidIcon = 'assets/pngs/rapid.png';
  // Same art as desktop. They carry their own colour, so they have no
  // light-theme twin.
  static const bulletIcon = 'assets/pngs/bullet.png';
  static const ultraBulletIcon = 'assets/pngs/ultra_bullet.png';

  // Light-theme twins of the three time-control glyphs, baked from the
  // originals (tool/generate_time_control_light_glyphs.py): the white owl and
  // rabbit coins become ink with a paper face, the bolt drops to #0F6ECA.
  // Render through `TimeControlGlyph`, which picks the twin for the theme.
  static const blitzIconLight = 'assets/pngs/blitz_light.png';
  static const classicalIconLight = 'assets/pngs/classical_light.png';
  static const rapidIconLight = 'assets/pngs/rapid_light.png';
  static const bK = 'assets/pngs/bK.png';

  // RookReview's own mark (rookreview.b-cdn.net/assets/rr_logo.png), shown
  // beside its articles in the Feed. A partner's mark is used as published,
  // never redrawn or recoloured.
  static const rookReviewMark = 'assets/pngs/partner_rookreview.png';
}
