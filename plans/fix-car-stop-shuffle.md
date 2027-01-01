# 車で曲を選んだら、シャッフルを止める

- 作成：2027-01-01 JST
- Issue：#21

## 原因

`playSongs` は、`shuffle` を渡さないと、今のシャッフルの状態を引き継ぐ。車の画面には切り替えるボタンがないため、一度シャッフルすると戻せない。

## 方針

`playSongs` はスマートフォンの画面やウィジェットも使うので変えず、`CarBrowser` から `shuffle: false` を渡す。

1. `play`：曲を選んだとき
2. `playSpoken`：声で指定したとき（曲を言わないときは変えない）
3. 両方のテストを `car_test.dart` に足す
4. READMEの「Android Autoで使う」に動きを書く
