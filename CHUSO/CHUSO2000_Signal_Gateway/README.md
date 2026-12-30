# CHUSO2000 Signal Gateway

NITS bus（編成内総括制御）と自車内の各マイコン（Cab Controller V・Traction
Controller・Door Min 等）との出入口を担うマイコン。`from NITS`/`to NITS`で
編成内の他車と接続し、自車側とは Control Commands Type 3 (CC3)・Simple IF
RX・Extended Commands RX・Rolling Stock Settings/Status の各コンポジットで
接続する。

上位の全体像は [`../SYSTEM_SPEC.md`](../SYSTEM_SPEC.md)・
[`../SignalComposite.md`](../SignalComposite.md) を正典とする。本書はこの
マイコン単体の入出力とブロック構成の見取り図であり、チャンネル番号・
ビット割付の正本ではない。

## ポート

| ポート | 方向 | 型 | 役割 |
|---|---|---|---|
| `from NITS` / `to NITS` | in / out | composite | NITS bus の生フレーム（受信・送信） |
| `Control Commands Type 3 front` | in | composite | 前位運転台側からの CC3。前後運転台の車両では Onecar Control が合成したもの、2001・2101 では Cab Controller の `Control Commands TX` が直接入る |
| `Simple IF RX` | out | composite | NITS から解読した編成全体の状態を自車機器へ中継 |
| `Extended Commands RX` | out | composite | 0x48–0x60 拡張コマンドのデコード結果・メモリレジスタ・各種内部ラッチ |
| `Rolling Stock Status w/ Inertia Composite` | in | composite | 自車のモータ・パンタグラフ・ブレーキ圧の状態 |
| `Rolling Stock Settings` | out | composite | `Inertia Composite`に軸動力有無フラグを付加して中継 |
| `CP Request` / `Door Open (A)` / `Door Open (B)` / `SOS Button 1` / `SOS Button 2` / `Battery` | in | boolean / number | 自車個別の入力信号 |
| `SOS Button` | out | boolean | `SOS Button 1`と`SOS Button 2`のOR |

チャンネル単位の定義は [`../SignalComposite.md`](../SignalComposite.md) の
「Simple Interface RX」「Extended Commands RX」「Control Commands Type 3
(CC3)」「Rolling Stock Settings」「Rolling Stock Status」の各節を参照する。

## main.sw-net のブロック構成

`main.sw-net`は信号の流れに沿って以下の順に並んでいる（見出しコメントと
一致）。

1. **Configuration properties** — NITS Ext. ID、Cab/Powered Axle/Side
   doors/Pantograph/Double Decker の各プロパティ
2. **NITS RX** — `scripts/n466.lua`によるバスフレーム解読
3. **Simple IF RX** — 解読結果を自車機器へ返送
4. **Address-match latch / local-mode gating** — 0x47 IDと自車IDの一致を
   ラッチする。一致から3秒間は「ローカルモード」とし、拡張コマンドの処理を有効にする
5. **Car position & consist size** — 自車の連結順位・編成両数の算出
6. **NITS TX watchdog / strobe** — `n440.lua`のクラッシュ検知に使う
   ウォッチドッグ回路（詳細は下記参照）
7. **CC3 (front) direct reads**
8. **Car fault aggregation** — モータ故障・低電圧・SOSボタンを「故障」1本へ集約
9. **Rolling Stock Settings / motor current gating**
10. **Extended Commands: door status decode & memory register bus** —
    `scripts/n688.lua`（ドア関連 0x42/0x48/0x49 デコード）と
    `scripts/n691.lua`（8本のメモリレジスタ・アドレス指定 0x4C 書換）
11. **Extended Commands: per-car info packer** — `scripts/n523.lua`
    （編成各車の力行/制動/故障/開扉/締切状態を3ワードへパック）
12. **Extended Commands: internal latches** — 室内灯・案内表示・パンタ
    ロック・ヒータ・増圧ブレーキ・CP動作・高加速・SIV許可・チャイム種別・
    自車締切の各内部ラッチ。ローカル側（`n688.lua`出力）とリモート側
    （NITSから解読した`n466.lua`/`n523.lua`出力）をORで合成する構造が
    共通する
13. **Extended Commands: final composite assembly**
14. **Car Status (0x4B) composite** — `Simple IF TX`向けの自車ステータス
    ワード生成
15. **Simple IF TX** — `scripts/n458.lua`による CC3→0x48–0x60 エンコード
16. **NITS TX: assemble command composite & write to bus**

`nits_tx_encoder_lua`（`n440.lua`）・`nits_rx_decoder_lua`（`n466.lua`）は
[`../../NITS_Simple_Bridge/`](../../NITS_Simple_Bridge/)と同名のスクリプトを
使う。`n466.lua`は同じ内容で、`Simple IF RX`のチャンネル割付も同じである。
片方を直すときは、もう片方も直す。`n440.lua`の入力の割付は独立している
（`NITS_Simple_Bridge/SPEC.md`のTX側の説明を、そのまま本機に適用できない）。ウォッチドッグ回路（6.）の仕組み自体は
[`../../NITS_Simple_Bridge/SPEC.md`](../../NITS_Simple_Bridge/SPEC.md)
「2. NITS TXフレーム生成」に解析済みの説明がある。

## 実装状況と方針

- `Simple IF RX` は、NITS Simple Bridge とチャンネル割付をそろえる（利用者の決定。2026-12-30）。以前は B6〜B15、B31、B32 が独自の割付だった。`Extended Commands RX` は独自のままにする。
- `to NITS` の B5 には、CC3 の B8（単行 前後選択正常）を渡す。NITS Simple Bridge が `Simple IF TX` の B8 を渡すのと同じである。以前は常に false だった。Cab Controller V は B8 を出さないので、Onecar Control のない車両では false のままである。
- `siv_permission_latch` の許可と禁止の判定は、未実装である。「SIV/MG 起動中・停止中」のステータスビットを流用しているのは暫定である。
- `cc3_front_id_tx_flag_read`（CC3 B32）は、NITS Simple Bridge で使われているので、維持する。
- `cross_seat_shio_hou_remote_read` と `cross_seat_su_hou_remote_read` の読みは、`shio_hou`、`su_hou` と切る。完全な地名ではないためである。名前は付け替えた。

## 未確認事項

確認状況は、リポジトリ直下の`OPEN_QUESTIONS.md`にある。
