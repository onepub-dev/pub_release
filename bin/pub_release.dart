#! /usr/bin/env dart
/* Copyright (C) S. Brett Sutton - All Rights Reserved
 * Unauthorized copying of this file, via any medium is strictly prohibited
 * Proprietary and confidential
 * Written by Brett Sutton <bsutton@onepub.dev>, Jan 2022
 */

import 'dart:io';

import 'package:args/args.dart';
import 'package:dcli/dcli.dart';
import 'package:pub_release/pub_release.dart' as pb;
import 'package:pub_release/pub_release.dart' hide Settings;
import 'package:pub_release/src/multi_release.dart';
import 'package:pub_release/src/version/version.g.dart';

/// @Throwing(ArgParserException)
/// @Throwing(ArgumentError)
/// @Throwing(UnsupportedError)
void main(List<String> args) async {
  final parser = _buildParser();

  late final ArgResults results;
  try {
    results = parser.parse(args);
  } catch (e) {
    print(red('$e'));
    results = parser.parse(['help']);
  }

  try {
    final settings = pb.Settings.load();

    final dryrun = results['dry-run'] as bool;
    final ignoreWarnings = results['ignore-warnings'] as bool;
    final useGit = results['git'] as bool;
    final runTests = results['test'] as bool;
    final testConcurrency = getTestConcurrency(results, settings);
    final autoAnswer = results['autoAnswer'] as bool;
    final verbose = results['verbose'] as bool;

    var format = settings.format;
    if (results.wasParsed('format')) {
      format = results['format'] as bool;
    }

    final noMulti = results['no-multi'] as bool;

    Settings().setVerbose(enabled: verbose);

    var multi = false;
    // was a command passed
    if (results.command != null) {
      switch (results.command!.name) {
        case 'help':
          showUsage(parser);
          exit(1);
        case 'multi':
          multi = true;
      }
    }

    checkMultiFlags(multi: multi, noMulti: noMulti);

    print('${DartScript.self.basename} $packageVersion');

    final lineLength = getLineLength(results, parser);

    if (results.wasParsed('askVersion') && results.wasParsed('setVersion')) {
      printerr(red('You may only pass one of "setVersion" or "askVersion"'));
      showUsage(parser);
      exit(1);
    }

    /// determine how the version will be set.
    var versionMethod = VersionMethod.ask;
    Version? parsedVersion;
    if (results.wasParsed('setVersion')) {
      versionMethod = VersionMethod.set;
      final version = results['setVersion'] as String;
      try {
        parsedVersion = Version.parse(version);
      } on FormatException catch (_) {
        printerr(red('The version no. "$version" passed to setVersion is not '
            'a valid version.'));
        exit(1);
      }
    }

    if (autoAnswer && versionMethod != VersionMethod.set) {
      printerr(red(
          'When using --autoAnswer you must also pass --setVersion=<version>'));
      exit(1);
    }

    String? tags;
    if (results.wasParsed('tags')) {
      tags = results['tags'] as String;
    }

    String? excludeTags;
    if (results.wasParsed('exclude-tags')) {
      excludeTags = results['exclude-tags'] as String;
    }

    var skipPackages = <String>[];
    if (results.wasParsed('skip-packages')) {
      final raw = results['skip-packages'] as String;
      skipPackages = raw
          .split(',')
          .map((value) => value.trim())
          .where((value) => value.isNotEmpty)
          .toList();
    }

    final bool released;
    try {
      if (multi) {
        released = await multiRelease(
            DartProject.fromPath(pwd).pathToProjectRoot,
            versionMethod,
            parsedVersion,
            lineLength: lineLength,
            format: format,
            dryrun: dryrun,
            ignoreWarnings: ignoreWarnings,
            runTests: runTests,
            testConcurrency: testConcurrency,
            autoAnswer: autoAnswer,
            tags: tags,
            excludeTags: excludeTags,
            useGit: useGit,
            skipPackages: skipPackages);
      } else {
        final runner = ReleaseRunner(pwd);
        final pubspecDetails = runner.checkPackage(autoAnswer: autoAnswer);

        released = await runner.pubRelease(
            pubSpecDetails: pubspecDetails,
            versionMethod: versionMethod,
            setVersion: parsedVersion,
            lineLength: lineLength,
            format: format,
            dryrun: dryrun,
            ignoreWarnings: ignoreWarnings,
            runTests: runTests,
            testConcurrency: testConcurrency,
            autoAnswer: autoAnswer,
            allowTagging: true,
            tags: tags,
            excludeTags: excludeTags,
            useGit: useGit);
      }
    } on UnitTestFailedException catch (e) {
      print('');
      print(e.message);
      exit(1);
    }
    print('');
    if (!released) {
      /// The reason has already been reported.
      exit(1);
    }
    if (dryrun) {
      print(blue('Dry run suceeded. You packages are ready to release'));
    } else {
      print(blue('Your packages have been published.'));
    }
  } on pb.PubReleaseException catch (e) {
    printerr(red(e.message));
    exit(1);
  }
}

/// @Throwing(UnsupportedError)
void checkMultiFlags({required bool multi, required bool noMulti}) {
  if (multi && noMulti) {
    printerr(red("You may only specify one of 'multi' or '--no-multi'"));
    exit(1);
  }

  /// If a multi yaml exists and they haven't specified either
  /// multi or noMulti then we can't proceed.
  if (MultiSettings.yamlExists() && !multi && !noMulti) {
    printerr(red('''
  This project is a multi-project release as it contains tools/pubrelease.multi.yaml.
  Either specify the 'multi' command or pass the --no-multi flag.'''));
    exit(1);
  }
}

/// Checks if visual code is running and warn the user to shut it down
/// as it will create failures when we alter pubspec.yaml.
///
/// Essentialy vs-code sees the file change and then deletes .dart_tools
/// to recreate it.
///
/// If this happens whilst we are running a unit test then we will see an
/// error similar
/// to:
/// Unable to open file .dart_tool/pub/bin/test/test.dart ... snapshot for
/// writing snapshot changes
///
/// @Throwing(ArgumentError)
/// @Throwing(UnsupportedError)
// void checkForVsCode() {
//   if (ProcessHelper()
//       .getProcesses()
//       .where((proc) => proc.name == 'code')
//       .isNotEmpty) {
//     print(red('Visual Studio Code (vscode) has been detected. '
//         'If it has the current package open then please close it '
//         'before proceeding.'));
//     print("Vscode monitors the project's pubspec.yaml which the release "
//         'process is about to update.');
//     print('When Vscode detects the change it will recreate the .dart_tools '
//         'directory which can interfere with unit tests.');
//     ask('Press enter to continue');
//   }
// }

int? getTestConcurrency(ArgResults results, pb.Settings settings) {
  if (!results.wasParsed('test-concurrency')) {
    return settings.testConcurrency;
  }

  final value = results['test-concurrency'] as String;
  final concurrency = int.tryParse(value);
  if (concurrency == null || concurrency < 1) {
    throw pb.PubReleaseException(
        '--test-concurrency must be a positive integer, found "$value".');
  }
  return concurrency;
}

int getLineLength(ArgResults results, ArgParser parser) {
  var lineLength = 80;

  if (results.wasParsed('line')) {
    final lineArg = results['line'] as String;
    final lineLength0 = int.tryParse(lineArg);
    if (lineLength0 == null) {
      print(red('--line argument must be an integer, found $lineArg'));
      showUsage(parser);
      exit(1);
    }
    lineLength = lineLength0;
  }
  return lineLength;
}

void showUsage(ArgParser parser) {
  print('''
Releases a dart project:
      * Increments the version no. in pubspec.yaml
      * Regenerates src/util/version.g.dart with the new version no.
      * Creates a git tag with the version no. in the form 'v<version-no>'
      * Updates the CHANGELOG.md with a new version no. and the set of
      * git commit messages.
      * Commits the above changes
      * Pushes the final results to git
      * Runs docker unit tests checking that they have passed (?how)
      * Publishes the package using 'dart pub publish'
  
  If the 'multi' command is passed than a simultaneous release of related packages is performed.

Usage:

pub_release [multi|help] [--dry-run] [--[no]-test] [--line=nn] [--askVersion|--setVersion] [--tags="tag,.."] [--skip-packages="a,b"]

${parser.usage}
      ''');
}

/// @Throwing(ArgumentError)
ArgParser _buildParser() => ArgParser()
  ..addFlag('askVersion',
      abbr: 'k',
      defaultsTo: true,
      negatable: false,
      help: 'Prompts the user for the new version no.')
  ..addOption('setVersion',
      abbr: 's',
      help: 'Allows you to set the version no. from the cli. '
          '--setVersion=1.0.0')
  ..addFlag('autoAnswer',
      abbr: 'a', help: 'Supresses any questions from being asked.')
  ..addFlag('dry-run',
      abbr: 'd',
      negatable: false,
      help: 'Validate but do not publish the package.')
  ..addFlag('ignore-warnings',
      negatable: false, help: 'Passes --ignore-warnings to dart pub publish.')
  ..addFlag('test',
      abbr: 't', defaultsTo: true, help: 'Runs the package(s) unit tests.')
  ..addOption('test-concurrency',
      help: 'Maximum number of test suites to run concurrently (positive '
          'integer). Overrides test-concurrency in tool/.pubrelease.yaml. '
          "Defaults to critical_test's concurrency.")

  // parser.addFlag('runfailed',
  //     abbr: 'f', help: 'Reruns unit tests that failed on a prior run.');

  ..addOption('line',
      abbr: 'l',
      defaultsTo: '80',
      help: 'Specifies the line length to use when formatting.')
  ..addFlag(
    'format',
    abbr: 'f',
    defaultsTo: true,
    help: '''
Allows you to control whether code is formatted as part of the relase.
Use --no-format to supress formatting.
''',
  )
  ..addFlag(
    'verbose',
    abbr: 'v',
    negatable: false,
    help: 'Outputs detailed logging.',
  )
  ..addOption('tags',
      abbr: 'g',
      help: 'Select unit tests to run via their tags. The syntax must confirm '
          'to the --tags option in the test package.')
  ..addFlag('git',
      abbr: 'i',
      defaultsTo: true,
      help: 'Controls whether git operations are performed as part of the '
          'release.')
  ..addOption('exclude-tags',
      abbr: 'x',
      help: 'Select unit tests to exclude via their tags. '
          'The syntax must confirm to the --exclude-tags option '
          'in the test package.')
  ..addOption('skip-packages',
      help: 'Comma separated list of package names to skip when running '
          'the multi command.')
  ..addFlag('no-multi',
      abbr: 'm',
      negatable: false,
      help: 'Use --no-multi to disable a multi-project build when you have a '
          'pubrelease.multi.yaml file')
  ..addCommand('help')
  ..addCommand('multi');
