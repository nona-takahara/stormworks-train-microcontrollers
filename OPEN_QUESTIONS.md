# 仕様書の書き直しで残った質問と作業

仕様書（`SPEC.md` など）を書き直す途中で出た、まだ決まっていない質問と、決まったが未着手の作業を集めたファイルである。各項目は、それだけで読めるように書いてある。

回答は各項目の「回答:」に書く。決まった項目は、該当する仕様書に反映し、このファイルから削る。

仕様書の中では、確認が済んでいない記述に `[unconfirmed]` を付けてある。このファイルの項目が決まるまで、その印は動かさない。

## 質問

### `to NITS` の B5 は常に false でよいか

- 対象: `CHUSO2000_Signal_Gateway`
- 状況: NITS バスへ出す `to NITS` の B5 は、`CONST_BOOL`（常時 ON）を `NOT` した値、つまり常に false である。B5 に対応する信号源は、どこにもつながっていない。ノード名は `to_nits_reserved_bit_fixed_value`（予約ビットを固定値にしたもの）である。
- 分からないこと: NITS の仕様で B5 が何を表すか。常に false のままでよいか。
- 選択肢: 予約ビットなので、false のままでよい／何かをつなぐ予定がある。
- 回答:

### `CHUSO1800_Traction_Controller_main_renamed.sw-net` の扱い

- 状況: 利用者の回答は「`rename-and-sort` スキルの残骸なので消してよい」だった。ただし、2 つのファイルは同じ内容ではない。`THRESHOLD` 6 個の `max`（`main.sw-net` は 1、改名版は 0）、`PROPERTY_TOGGLE` 2 個のラベル、Lua の `script_ref` が違う。`CHUSO1800_Traction_Controller/SPEC.md` は改名版のノード名で書いてある。
- 分からないこと: このゲート版を今後も使うか（1800系は LuaCore 版へ移行済み）。使うなら、どちらの値が正しいか。
- 選択肢 A: `_main_renamed.sw-net` を `main.sw-net` に置き換える（ポート名の綴りも直す）。SPEC はそのまま使える。
- 選択肢 B: `_main_renamed.sw-net` を消し、SPEC を `main.sw-net` のノード名で書き直す。
- 回答:

## 回答済みで、反映先の仕様書がないもの

`CHUSO1200_Traction_Controller` の `SPEC.md` は、このリポジトリにない。仕様書を置くときに反映して、ここから削る。

- 絶対上限の回転数（4320 rpm）に達したら、電気回路だけを遮断する。
- 非常制動中は、発電制動を使わない。
- 直列の段数（11 段か 17 段か）を決める「適度な滑らかさ」の基準は、利用者が定義する（後回し）。

## 作業（決まったが未着手）

コードや手順の変更を伴うので、仕様書の書き直しでは手を付けていない。

- `CHUSO2000_Cab_Controller_V` の `main.sw-mcl` は、`id` が古い名前（`n###`）のまま残っている。よく使う回路をモジュールに分けたので、配置を一対一では戻せない。今は `export` のときに配置が自動で計算される。
- `CHUSO2000_Driver_Assistance_IV/SPEC.md` の n105 のメニューの番号の意味は、モニタ生成ツールの取り込みを待ってから書く。
- `LUA_CODING_GUIDE.md` の規約（位置引数と複数戻り値）を緩める。その前に、キーを共有する場合の実測で検証する。
- （別のセッションで扱う）`GeneralProbe` を使い、`TOGGLE` の初期値、`NUM_SWITCHBOX` の `b` 未接続、`CONST_BOOL`、`THRESHOLD` と `COUNTER` の `min` > `max` を実測する。ゲーム内で `GeneralProbe` が動くことの確認が先に要る。結果は、storm-mcl の Issue #102、#103 の根拠にできる。
