# CHUSO 2000 Momelink-A Advanced

原本は `Momelink-A Advanced (Inertia Like)`。このディレクトリでは、`Inertia Composite` からの PID パラメータ受信と、
[慣性補完マイコン](../CHUSO2000_Inertia_Compensation/SPEC.md)とのポート互換用の端子を追加した。
Momelink の演算部は原本から変更していない。下の「ブロックの関係」は結線と演算式の解析に基づく説明である。空転と滑走は対象外。
ゲーム内の動作は未確認 `[unconfirmed]`。

## ポート

大きさは 5×2。全ポートの位置・型・入出力方向は慣性補完マイコンと一致するため、換装時の再結線は不要の見込み。

追加ポートは次の 4 点。

| 位置 (x, z) | ポート | 内容 |
|---|---|---|
| (4, 1) | `Inertia Composite`(composite 入力) | PID パラメータの受信 |
| (0, 0) | `Rail Adhesion`(number 入力) | 配線用ダミー。未使用 |
| (3, 1) | `Brake`(number 出力) | ダミー。**常に 0** |
| (4, 0) | `Free Wheel Speed`(number 出力) | `Physics Input` の N9(車体速度)の直接出力 |

**`Brake` にブレーキの実機をつないでも、このマイコンの搭載中は制動力が発生しない。**

## PID パラメータ

| ch | パラメータ |
|---|---|
| N5 | P Gain |
| N6 | I Gain |
| N7 | D Gain |
| N8 | Clamp Size(`PID Output` の絶対値の上限) |

N8 が 0(未受信)の場合は、4 値ともこのマイコンのプロパティ値を適用する。
N8 の受信時は、N5〜N7 の 0 も有効値として扱う。PID を無効化するには、プロパティ `PID Mode` を `Off` にする。

## ブロックの関係

各車両が編成全体の目標速度を共通の方式で演算し、自車速度との偏差を PID 制御で補償する。
図中の英字は `main.sw-net` のノード名である。

```mermaid
flowchart TD
    rx["前後車両からの受信<br/>front_* / back_*"]
    sens["自車のセンサー値・指令値<br/>motor_accel, brake_decel<br/>speed, yaw_rate, pitch, mass_delta"]
    link["連結判定<br/>front_linked, back_linked"]
    mass["質量の累積和<br/>own_mass, mass_sum_to_*<br/>train_mass_plus_own"]
    res["抵抗<br/>slope_accel, curve_resist_*<br/>running_resist, base_resist"]
    own["自車の速度変化量<br/>own_drive_dv, own_resist_dv"]
    couple["連結時の速度補正<br/>*_velocity_before_link<br/>*_coupling_correction"]
    sum["駆動・抵抗成分の累積和<br/>drive_sum_to_*, resist_sum_to_*"]
    integ["目標速度の積分演算<br/>velocity_to_*, target_velocity"]
    tx["前後車両への送信<br/>front_line_write, back_line_write"]
    gate["PID の有効条件・リセット<br/>pid_active, pid_reset"]
    gain["PID パラメータ<br/>p_gain, i_gain, d_gain, clamp_size"]
    pid["PID<br/>speed_pid, pid_output_clamp"]
    vout(["Output / Target velocity"])
    pout(["PID Output"])

    rx --> link
    rx --> mass
    rx --> couple
    rx --> sum
    rx --> integ
    link --> mass
    link --> couple
    link --> sum
    link --> integ
    sens --> mass
    sens --> res
    sens --> own
    mass --> res
    mass --> own
    mass --> couple
    res --> own
    own --> sum
    couple --> sum
    sum --> integ
    integ -->|連結前速度| couple
    integ -->|停車判定| res
    mass --> tx
    sum --> tx
    integ --> tx
    integ --> vout
    integ -->|目標値・停車判定| gate
    sens -->|速度急変, B1| gate
    integ -->|目標値| pid
    sens -->|実速度| pid
    gate --> pid
    gain --> pid
    pid --> pout
```

- **連結判定:** 相手車両の N15 が 1911 で、かつ N20 が毎 tick 反転していれば連結状態と判定する。
- **累積和:** 前位への送信値は自車以後の総和、後位への送信値は自車以前の総和である。
- **目標速度:** 後尾車と先頭車がそれぞれ積分演算し、中間車は中継伝送する。各車両は両者の平均値を採用する。`velocity_to_front` は符号反転値である。
- **連結時:** 連結検出時に 1 回だけ、質量比で重み付けした速度差を駆動成分へ加算する(運動量保存)。
- **PID のリセット:** `PID Mode` が `Always On` の場合、停車状態と走行状態の遷移時、または 1 tick あたり 1 m/s を超える速度急変時に、1 tick 無効化する。

車両間伝送のチャンネル割付は、N15 = ID、N16 = 速度、N17 = 駆動成分、N18 = 抵抗成分、N19 = 質量、N20 = ハートビート。

曲線抵抗と PID リセットの設計意図は次のとおり。

- `curve_resist` の 7.84 は、曲線抵抗 800/R [kg/t] を加速度 [m/s²] へ換算した係数。
- `curve_resist_pool` と `curve_resist_smoothed` は、Stormworks の線路の不整を考慮し、曲線抵抗の作用を一点集中させず広い区間へ分散させるための平滑化処理。有効性は未検証。
- 速度急変時の PID 無効化は、壁などへの衝突時にフィードバックを遮断するためのもの。

物理センサーの `yaw_rate`(N11)と `pitch`(N15)というチャンネル割付は、演算式からの推定であり未検証 `[unconfirmed]`。

## 検証

`test/sim_test.lua` で、PID パラメータの選択とダミー出力を疑似実行により検証する(使用方法は先頭のコメント)。
PID 部品の出力は未検証。
