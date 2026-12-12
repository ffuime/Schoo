# Schoo

課題・ToDo・テスト範囲と結果・時間割をまとめて管理する iOS アプリ（iOS 26 以降、SideStore で配布）。

- 今日：時刻に合わせて、期限切れ・次の授業・持ち物・今日の授業を並べ替えて表示
- 課題：未提出／提出済み／返却済み、週の帯と科目で絞り込み、スワイプで提出・延期・削除
- テスト：範囲と毎日の勉強量、点数の記録と推移グラフ
- 科目：時間割（コマをタップして変更）、科目ごとの課題・メモ・テスト
- 検索：課題・メモ・テスト範囲をまとめて検索
- 取り込み：左端のボタンからスクショや写真を読み込み、端末内の文字認識で課題の候補を作成

## ビルド

`main` に push すると GitHub Actions（macOS 26 / Xcode 26）が XcodeGen でプロジェクトを作り、署名なしの IPA を Artifacts に置きます。`v*` タグを push すると Release にも IPA を載せます。

## ライセンス表記

- フォント：LINE Seed JP（SIL Open Font License 1.1、`Schoo/Resources/Fonts/OFL.txt`）
- アイコン：Reicon（MIT）。一部の図形は Solar Icons（CC BY 4.0）をもとにしています。
