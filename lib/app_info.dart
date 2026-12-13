/// Build metadata for the About panel, the welcome screen and the update check.
///
/// The values are injected at build time so a release build reports exactly
/// what it was cut from:
///
/// ```
/// flutter build macos --release \
///   --dart-define=FREK_VERSION=0.4.0 \
///   --dart-define=FREK_BUILD=4 \
///   --dart-define=FREK_GIT_SHA=$GITHUB_SHA
/// ```
///
/// The defaults mirror `pubspec.yaml`; `test/app_info_test.dart` fails when they
/// drift, so a local `flutter run` still shows the truth.
class AppInfo {
  const AppInfo._();

  static const String name = 'Frek IRC';
  static const String tagline = 'An IRCv3-native desktop IRC client.';
  static const String repository = 'https://github.com/evrenbetimen/frek-irc';
  static const String releases = 'https://github.com/evrenbetimen/frek-irc/releases';

  static const String version = String.fromEnvironment('FREK_VERSION', defaultValue: '0.5.0');
  static const int build = int.fromEnvironment('FREK_BUILD', defaultValue: 5);
  static const String gitSha = String.fromEnvironment('FREK_GIT_SHA', defaultValue: 'dev');

  static const String updateManifestUrl = String.fromEnvironment(
    'FREK_UPDATE_URL',
    defaultValue: 'https://github.com/evrenbetimen/frek-irc/releases/latest/download/update.json',
  );

  static const String unsignedNotice =
      'This build is unsigned. macOS will warn on first launch — open System '
      'Settings › Privacy & Security and choose "Open Anyway", or run '
      '"xattr -dr com.apple.quarantine /Applications/Frek IRC.app".';

  static String get versionLabel => '$version ($build)';

  static String get shortSha => gitSha.length > 7 ? gitSha.substring(0, 7) : gitSha;

  static String get buildLabel => gitSha == 'dev' ? 'dev build' : 'build $shortSha';
}
