import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frek_irc/data/settings.dart';
import 'package:frek_irc/notify/notification_service.dart';
import 'package:frek_irc/platform/host_os.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('frek/notifications');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('settings', () {
    test('defaults notify mentions and private messages but not everything', () {
      const settings = AppSettings();
      expect(
        settings.wantsNotification(networkId: 'n1', isMention: true, isPrivate: false),
        isTrue,
      );
      expect(
        settings.wantsNotification(networkId: 'n1', isMention: false, isPrivate: true),
        isTrue,
      );
      expect(
        settings.wantsNotification(networkId: 'n1', isMention: false, isPrivate: false),
        isFalse,
      );
    });

    test('respects per-network mutes and do not disturb', () {
      const base = AppSettings();
      final muted = base.toggleMute('n1');
      expect(muted.isNetworkMuted('n1'), isTrue);
      expect(
        muted.wantsNotification(networkId: 'n1', isMention: true, isPrivate: true),
        isFalse,
      );
      expect(muted.wantsNotification(networkId: 'n2', isMention: true, isPrivate: false), isTrue);
      expect(muted.toggleMute('n1').isNetworkMuted('n1'), isFalse);

      final quiet = base.copyWith(doNotDisturb: true);
      expect(quiet.wantsNotification(networkId: 'n1', isMention: true, isPrivate: true), isFalse);
    });

    test('round-trips through JSON and survives junk', () {
      final settings = const AppSettings()
          .copyWith(
            mediaPreviews: false,
            uploadEndpoint: 'https://0x0.st',
            dccMaxBytes: 1024,
            notifyMentions: false,
          )
          .toggleMute('net-2');
      final decoded = AppSettings.decode(settings.encode());
      expect(decoded.mediaPreviews, isFalse);
      expect(decoded.uploadEndpoint, 'https://0x0.st');
      expect(decoded.dccMaxBytes, 1024);
      expect(decoded.notifyMentions, isFalse);
      expect(decoded.isNetworkMuted('net-2'), isTrue);

      expect(AppSettings.decode(null).mediaPreviews, isTrue);
      expect(AppSettings.decode('{not json').dccEnabled, isTrue);
      expect(AppSettings.decode('[]').linkPreviews, isTrue);
    });

    test('resolves a download directory inside the home folder', () {
      const settings = AppSettings();
      expect(settings.resolvedDownloadDirectory, isNotEmpty);
      expect(settings.resolvedDownloadDirectory, isNot(contains('..')));
      expect(settings.dccLimits.downloadDirectory, settings.resolvedDownloadDirectory);
    });
  });

  group('notification service', () {
    test('sends a notification with its routing payload', () async {
      final service = NotificationService(os: HostOs.macos)..attach();
      await service.show(title: 'alice in #frek-irc', body: 'hello', payload: 'net1|#frek-irc');
      expect(calls.single.method, 'show');
      final args = calls.single.arguments as Map<Object?, Object?>;
      expect(args['title'], 'alice in #frek-irc');
      expect(args['body'], 'hello');
      expect(args['payload'], 'net1|#frek-irc');
      service.dispose();
    });

    test('sets the dock badge', () async {
      final service = NotificationService(os: HostOs.macos)..attach();
      await service.setBadge(3);
      expect(calls.single.method, 'badge');
      expect((calls.single.arguments as Map<Object?, Object?>)['count'], 3);
      service.dispose();
    });

    test('routes a click back with the payload', () async {
      final service = NotificationService(os: HostOs.macos);
      final opened = <String>[];
      service.onOpen = opened.add;
      service.attach();
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('clicked', 'net1|#flutter'),
        ),
        (_) {},
      );
      expect(opened, ['net1|#flutter']);
      service.dispose();
    });

    test('ignores a missing native bridge', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final service = NotificationService(os: HostOs.macos);
      await service.show(title: 'x', body: 'y');
      await service.setBadge(1);
      expect(calls, isEmpty);
    });
  });
}
