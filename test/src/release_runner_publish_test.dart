@Timeout(Duration(minutes: 5))
library;

import 'dart:io' as io;

import 'package:dcli/dcli.dart';
import 'package:dcli/posix.dart';
import 'package:path/path.dart';
import 'package:pub_release/pub_release.dart';
import 'package:test/test.dart';

/// Dry runs a release of a throw-away package and reports whether the post
/// release hook ran. A dry run never uploads anything.
void main() {
  final skip =
      io.Platform.isWindows ? 'the hook is a posix shell script' : null;

  test('a failed publish does not run the post release hooks', () async {
    // pub.dev rejects a package without a license.
    final result = await _dryRun(withLicense: false);

    expect(result.released, isFalse);
    expect(result.hookRan, isFalse);
  }, skip: skip);

  test('a successful publish runs the post release hooks', () async {
    final result = await _dryRun(withLicense: true);

    expect(result.released, isTrue);
    expect(result.hookRan, isTrue);
  }, skip: skip);
}

class _Result {
  _Result({required this.released, required this.hookRan});

  final bool released;
  final bool hookRan;
}

Future<_Result> _dryRun({required bool withLicense}) async {
  late _Result result;
  await withTempDirAsync((root) async {
    final packageRoot = join(root, 'package');
    createDir(join(packageRoot, 'lib'), recursive: true);
    join(packageRoot, 'pubspec.yaml').write('''
name: publish_test_package
version: 1.0.0
description: A package used to test the publish step of pub_release.
repository: https://example.com/publish_test_package
environment:
  sdk: '>=3.0.0 <4.0.0'
''');
    join(packageRoot, 'CHANGELOG.md').write('## 1.0.0\n\n- Initial version.\n');
    join(packageRoot, 'README.md').write('# publish_test_package\n');
    join(packageRoot, 'lib', 'publish_test_package.dart')
        .write('int answer() => 42;\n');
    if (withLicense) {
      join(packageRoot, 'LICENSE').write('Copyright 2026. Test only.\n');
    }

    // The post release hook leaves a marker behind.
    final marker = join(root, 'post_release_hook_ran');
    final hooks = join(packageRoot, 'tool', 'post_release_hook');
    createDir(hooks, recursive: true);
    final hook = join(hooks, 'mark.sh')..write('#!/bin/sh\ntouch "$marker"\n');
    chmod(hook, permission: '755');

    final runner = ReleaseRunner(packageRoot);
    final released = await runner.pubRelease(
        pubSpecDetails: runner.checkPackage(autoAnswer: true),
        versionMethod: VersionMethod.set,
        setVersion: Version.parse('1.0.1'),
        lineLength: 80,
        format: false,
        dryrun: true,
        ignoreWarnings: true,
        runTests: false,
        autoAnswer: true,
        allowTagging: false,
        tags: null,
        excludeTags: null,
        useGit: false);
    result = _Result(released: released, hookRan: exists(marker));
  });
  return result;
}
