import 'package:app_kit/app_kit.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/app.dart';
import 'package:music_player/features/playback/audio_handler.dart';
import 'package:music_player/features/widgets/widget_updater.dart';

Future<void> main() async {
  final container = ProviderContainer(
    // A failed load is shown to the user; retrying behind their back would
    // only hide unreadable data.
    retry: (_, _) => null,
    overrides: [documentFolderProvider.overrideWithValue('music')],
  );
  // Before the first frame: a headset may have started the app without one.
  await AudioService.init(
    builder: () => MusicAudioHandler(container),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.iq3run.music_player.playback',
      androidNotificationChannelName: '再生中の曲',
      androidNotificationIcon: 'drawable/ic_notification',
      androidNotificationOngoing: true,
      androidBrowsableRootExtras: {
        AndroidContentStyle.supportedKey: true,
        'android.media.browse.SEARCH_SUPPORTED': true,
      },
    ),
  );
  // After the service, which playing from a widget needs.
  WidgetUpdater(container).start();
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const MusicPlayerApp(),
    ),
  );
}
