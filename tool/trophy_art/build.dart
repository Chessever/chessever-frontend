// ignore_for_file: prefer_interpolation_to_compose_strings
import 'dart:convert';
import 'dart:io';

import 'art.dart';
import 'registry.dart';

void main(List<String> args) {
  final Directory outDir = Directory('build/trophy_art/out');
  if (!outDir.existsSync()) outDir.createSync(recursive: true);

  late List<TrophyArt> arts;
  late String label;
  if (args.isEmpty) {
    arts = allArt();
    label = 'all families';
  } else if (args.length == 1) {
    label = args.first;
    if (!kFamilies.containsKey(label)) {
      stderr.writeln('Unknown family "' + label + '". Known families: ' + familyNames.join(', '));
      exitCode = 64;
      return;
    }
    arts = artForFamily(label);
  } else {
    stderr.writeln('Usage: dart run tool/trophy_art/build.dart [family]');
    exitCode = 64;
    return;
  }

  if (arts.isEmpty) {
    stdout.writeln('No art registered for ' + label + '.');
    return;
  }

  for (final TrophyArt art in arts) {
    final Map<String, dynamic> doc = art.build();
    final String text = jsonEncode(doc);
    final List<int> bytes = utf8.encode(text);
    final File f = File(outDir.path + '/' + art.key + '.json');
    f.writeAsStringSync(text);
    final int gz = gzip.encode(bytes).length;
    stdout.writeln(
      art.key + '.json  raw ' + (bytes.length / 1024).toStringAsFixed(1) + ' KB (' + bytes.length.toString() + ' bytes), gzip ' + (gz / 1024).toStringAsFixed(1) + ' KB',
    );
    if (bytes.length >= 110 * 1024) {
      stderr.writeln('WARNING: ' + art.key + ' is over the 110 KB raw limit');
    }
  }
}

