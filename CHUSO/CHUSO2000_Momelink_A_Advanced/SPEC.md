# CHUSO 2000 Momelink-A Advanced

取り込み元は `Momelink-A Advanced (Inertia Like)`。このディレクトリでは、PID の値を `Inertia Composite` から読む対応と、
[慣性補完マイコン](../CHUSO2000_Inertia_Compensation/SPEC.md)とポートをそろえるためのポートを足した。
Momelink の演算は取り込んだままで、この文書では説明しない。空転と滑走は扱わない。
ゲーム内の動作はまだ確認していない `[unconfirmed]`。

## ポート

大きさは 5×2。全ポートの位置・型・向きは慣性補完マイコンと同じなので、差し替えても再結線は要らない見込み。

足したポートは次の 4 つ。

| 位置 (x, z) | ポート | 内容 |
|---|---|---|
| (4, 1) | `Inertia Composite`(composite 入力) | PID の値を読む |
| (0, 0) | `Rail Adhesion`(number 入力) | 結線用のダミー。読まない |
| (3, 1) | `Brake`(number 出力) | ダミー。**常に 0** |
| (4, 0) | `Free Wheel Speed`(number 出力) | `Physics Input` の N9(車体の速度)をそのまま出す |

**`Brake` にブレーキの実機をつないでも、このマイコンを載せている間はブレーキが効かない。**

## PID の値

| ch | 値 |
|---|---|
| N5 | P Gain |
| N6 | I Gain |
| N7 | D Gain |
| N8 | Clamp Size(`PID Output` の絶対値の上限) |

N8 が 0(送っていない)なら、4 つともこのマイコンのプロパティの値を使う。
N8 を送るときは、N5〜N7 の 0 もそのまま 0 として使う。PID を止めるには、プロパティ `PID Mode` を `Off` にする。

## 検証

`test/sim_test.lua` で、PID の値の切り替えとダミー出力を疑似実行で確かめる(使い方は先頭のコメント)。
PID 部品の出力は確かめていない。
