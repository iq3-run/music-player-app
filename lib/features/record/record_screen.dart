import 'package:app_kit/app_kit.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:music_player/features/library/artwork.dart';
import 'package:music_player/features/library/library.dart';
import 'package:music_player/features/library/library_controller.dart';
import 'package:music_player/features/library/song_list_screen.dart';
import 'package:music_player/features/library/song_tile.dart';
import 'package:music_player/features/playback/mini_player.dart';
import 'package:music_player/features/playback/play_history.dart';
import 'package:music_player/features/playback/playback_controller.dart';
import 'package:music_player/features/record/play_record.dart';
import 'package:music_player/features/record/record_chart.dart';

const _artists = 5;
const _songs = 50;

class RecordScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<RecordScreen> createState() => _RecordScreenState();
}

class _RecordScreenState extends ConsumerState<RecordScreen> {
  late final DateTime _today = ref.read(clockProvider)();
  late Period _period = Period.monthOf(_today);

  void _show(Period period) => setState(() => _period = period);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('再生の記録')),
    body: AsyncBody(
      value: ref.watch(playHistoryProvider),
      builder: (history) => history.plays.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'まだ記録がありません。\n曲を聴くと、ここで振り返れます。',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : AsyncBody(
              value: ref.watch(libraryProvider),
              builder: (library) => _list(
                history,
                library,
                PlayRecord(_period, history, library),
              ),
            ),
    ),
    bottomNavigationBar: const MiniPlayer(),
  );

  Widget _list(PlayHistory history, Library library, PlayRecord record) {
    final artists = record.artists.take(_artists).toList();
    final songs = record.songs.take(_songs).toList();
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 0, label: Text('月')),
              ButtonSegment(value: 1, label: Text('年')),
              ButtonSegment(value: 2, label: Text('全期間')),
            ],
            selected: {
              switch ((_period.year, _period.month)) {
                (null, _) => 2,
                (_, null) => 1,
                _ => 0,
              },
            },
            onSelectionChanged: (selected) {
              final year = _period.year ?? _today.year;
              _show(switch (selected.single) {
                0 => Period(year, year == _today.year ? _today.month : 12),
                1 => Period(year),
                _ => const Period.all(),
              });
            },
          ),
        ),
        _periodRow(history.plays, record.total),
        if (record.total == 0)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Text('この期間の記録はありません。', textAlign: TextAlign.center),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: RecordChart(
              record.bars,
              onOpen: _show,
              key: ValueKey(_period),
            ),
          ),
          if (artists.isNotEmpty) const _Heading('よく聴いたアーティスト'),
          for (final (name, count) in artists)
            if (library.artists.where((a) => a.name == name).firstOrNull
                case final artist?)
              ListTile(
                leading: Artwork(artist.songs.first, size: 48),
                title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: Text('$count回'),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SongListScreen.group(artist),
                  ),
                ),
              ),
          if (songs.isNotEmpty) const _Heading('よく聴いた曲'),
          for (final (i, (song, count)) in songs.indexed)
            SongTile(
              song,
              trailing: Padding(
                padding: const EdgeInsets.only(right: 20),
                child: Text('$count回'),
              ),
              onTap: () => ref.read(playbackProvider.notifier).playSongs([
                for (final (song, _) in songs) song,
              ], start: i),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              [
                '30秒（1分より短い曲は半分）聴くと、1回と数えます。',
                if (record.missing > 0)
                  'この端末にない曲の${record.missing}回は、順位に含みません。',
              ].join('\n'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ],
    );
  }

  Widget _periodRow(List<Play> plays, int total) {
    final isAll = _period.year == null;
    // Neither before the first play nor into the future.
    final canGoBack = plays.any((p) => _isBefore(p.at, _period));
    final canGoOn = !isAll && !_period.contains(_today);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Row(
        children: [
          IconButton(
            tooltip: '前の期間',
            icon: const Icon(Icons.chevron_left),
            onPressed: canGoBack ? () => _show(_period.previous) : null,
          ),
          Expanded(
            child: Column(
              children: [
                Text(
                  _period.label,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  '$total回',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '次の期間',
            icon: const Icon(Icons.chevron_right),
            onPressed: canGoOn ? () => _show(_period.next) : null,
          ),
        ],
      ),
    );
  }

  static bool _isBefore(DateTime at, Period period) =>
      switch ((period.year, period.month)) {
        (null, _) => false,
        (final year?, final month) => at.isBefore(DateTime(year, month ?? 1)),
      };
}

class _Heading extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}
