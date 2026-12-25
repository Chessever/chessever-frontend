import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The ChessEver mark, five squares with the king cut out of the middle one,
/// in one [color] on any ground. The shapes are those of the animated logo
/// (`assets/lottie/chessever_logo.json`).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.width, required this.color});

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) => SvgPicture.string(
    _svg,
    width: width,
    height: width * 480 / 504,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    excludeFromSemantics: true,
  );

  static const _king =
      'M560.9 332.3C558 331.9 555.3 329.4 555 327.0'
      'C554.5 323.5 555.2 322 559.4 318.0'
      'C561.8 315.6 563.6 313.1 563.3 312.4'
      'C563.1 311.7 564.5 308.3 566.5 304.9'
      'C573.8 292.3 577 281.8 577 269.8C577 264.4 576.8 264 574.7 264.0'
      'C568.2 264 567.6 255.9 573.9 254.5'
      'C577.8 253.7 577.5 252.3 571.4 239.1'
      'C564.8 225.1 565.2 223.9 578.5 219.3'
      'C585.6 216.8 586.5 216.2 586.8 213.8'
      'C587.1 211.5 586.7 211.1 584.3 210.8'
      'C580.5 210.4 580.5 207 584.2 205.2C585.9 204.4 587 203.1 587 201.9'
      'C587 200.4 587.7 200 590.5 200.0C593.6 200 594 200.3 594 202.5'
      'C594 204.3 594.7 205.1 596.5 205.6C598.3 206 599 206.9 599 208.6'
      'C599 210.5 598.5 211 596.5 211.0C594.4 211 594 211.5 594 213.8'
      'C594 216.9 595.2 217.7 604.9 221.1C614.7 224.5 615 226 608.6 239.9'
      'C602.4 253.4 602.4 253.4 606.2 255.1'
      'C612.4 257.9 611.8 263.4 605.1 264.2L602.5 264.5L602.8 273.5'
      'C603.2 285 605 291.2 611.1 302.9C613.8 308 615.7 312.6 615.5 313.1'
      'C615.2 313.5 616.7 315.3 618.9 317.1'
      'C627.5 323.9 626.2 331.3 616.3 332.3'
      'C610.2 333 565.4 332.9 560.9 332.3z';

  static const _svg =
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="337 27 504 480">'
      '<rect x="337" y="27" width="162" height="158" rx="20"/>'
      '<rect x="675" y="27" width="166" height="158" rx="20"/>'
      '<rect x="337" y="345" width="162" height="162" rx="20"/>'
      '<rect x="675" y="345" width="166" height="162" rx="20"/>'
      '<path fill-rule="evenodd" d="M525 188H651A20 20 0 0 1 671 208V328'
      'A20 20 0 0 1 651 348H525A20 20 0 0 1 505 328V208A20 20 0 0 1 525 188Z'
      '$_king"/></svg>';
}
