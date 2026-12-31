# app_kit

個人開発のFlutterアプリで共通に使う部品です。音に関するものは [song_audio](../song_audio) にあります。

- `DocumentStore`：アプリ専用の領域に、テキストを安全に保存する（置き換えは途中で落ちても壊れない）
- `DocumentNotifier`：JSON 1つを状態として持つRiverpodのNotifier。変更は順番に行い、保存できてから反映する
- `SerialQueue`：非同期の処理を1つずつ実行する
- `clockProvider`：テストで差し替えられる現在時刻
- 画面部品：`saveWithFeedback`、`showFormSheet`、`AsyncBody`、`ContentList`、`confirm` など

保存先のフォルダー名は、アプリごとに `documentFolderProvider` で指定します。
