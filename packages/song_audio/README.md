# song_audio

端末にある曲を扱うFlutterプラグインです（Android専用）。

- `DeviceMusic`：曲の一覧、ジャケット、音量の分析（ITU-R BS.1770のラウドネスとピーク）、メディア音量
- `SongPlayer`：曲のリストを途切れずに再生する。速度とピッチは別々に変えられ、曲ごとに音量を調整できる
- `Loudness.gainFor`：目標の大きさに揃えるための調整幅。音割れする手前で止める

1曲だけを再生するアプリでも、要素が1つのリストを渡せばそのまま使えます。

## 他のアプリから使う

```yaml
dependencies:
  song_audio:
    git:
      url: https://github.com/iq3-run/music-player-app
      path: packages/song_audio
      ref: <使いたいコミット>
```

`app_kit` も同じ方法で使えます。

## テスト

Kotlinの音量計測は `LoudnessMeterTest` で確かめています。アプリのフォルダーから `cd android && ./gradlew :song_audio:testDebugUnitTest` で実行します。
