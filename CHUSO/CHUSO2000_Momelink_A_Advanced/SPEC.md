# CHUSO 2000 Momelink-A Advanced

取り込み元は `Momelink-A Advanced (Inertia Like)`。このディレクトリでは、PID の値を `Inertia Composite` から読む対応と、
[慣性補完マイコン](../CHUSO2000_Inertia_Compensation/SPEC.md)とポートをそろえるためのポートを足した。
Momelink の演算は取り込んだままで、下の「ブロックの関係」は結線と式から読み取った説明である。空転と滑走は扱わない。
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

## ブロックの関係

各車が列車全体の目標速度を同じように計算し、自車の速度との差を PID で埋める。
角の中の英字は `main.sw-net` のノード名である。

```mermaid
flowchart TD
    rx["前後の車から受信<br/>front_* / back_*"]
    sens["自車のセンサーと指令<br/>motor_accel, brake_decel<br/>speed, yaw_rate, pitch, mass_delta"]
    link["連結の判定<br/>front_linked, back_linked"]
    mass["質量の積算<br/>own_mass, mass_sum_to_*<br/>train_mass_plus_own"]
    res["抵抗<br/>slope_accel, curve_resist_*<br/>running_resist, base_resist"]
    own["自車の速度変化<br/>own_drive_dv, own_resist_dv"]
    couple["連結時の速度合わせ<br/>*_velocity_before_link<br/>*_coupling_correction"]
    sum["駆動と抵抗の積算<br/>drive_sum_to_*, resist_sum_to_*"]
    integ["目標速度の積分<br/>velocity_to_*, target_velocity"]
    tx["前後の車へ送信<br/>front_line_write, back_line_write"]
    gate["PID の使用条件とリセット<br/>pid_active, pid_reset"]
    gain["PID の値<br/>p_gain, i_gain, d_gain, clamp_size"]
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
    integ -->|連結前の速度| couple
    integ -->|停車の判定| res
    mass --> tx
    sum --> tx
    integ --> tx
    integ --> vout
    integ -->|目標値と停車の判定| gate
    sens -->|速度の飛び, B1| gate
    integ -->|目標値| pid
    sens -->|実速度| pid
    gate --> pid
    gain --> pid
    pid --> pout
```

- **連結の判定:** 相手の N15 が 1911 で、N20 が毎 tick 反転していれば連結中とする。
- **積算:** 前へ送る値は自車と後ろ側の合計、後ろへ送る値は自車と前側の合計になる。
- **目標速度:** 後端の車と先頭の車がそれぞれ積分し、途中の車は中継する。各車は 2 つの平均を使う。`velocity_to_front` は符号が逆である。
- **連結時:** 連結した瞬間に 1 回だけ、質量で重み付けした速度の差を駆動の和に足す(運動量の保存)。
- **PID のリセット:** `PID Mode` が `Always On` のとき、停車と走行の切り替わりか、速度が 1 tick に 1 m/s を超えて変わったときに 1 tick 切る。

連結線のチャンネルは、N15 = ID、N16 = 速度、N17 = 駆動の和、N18 = 抵抗の和、N19 = 質量の和、N20 = 心拍。

曲線抵抗と PID のリセットの意図は次のとおり。

- `curve_resist` の 7.84 は、曲線抵抗 800/R [kg/t] を m/s² にした係数。
- `curve_resist_pool` と `curve_resist_smoothed` は、滑らかでない Stormworks の線路に合わせ、抵抗を一点でなく広い区間で受けるためのもの。効果があるかは分かっていない。
- 速度の飛びで PID を切るのは、壁などへの激突時にフィードバックを切るため。

物理センサーの `yaw_rate`(N11)と `pitch`(N15)というチャンネルの意味は、式の形からの推定で、確かめていない `[unconfirmed]`。

## 検証

`test/sim_test.lua` で、PID の値の切り替えとダミー出力を疑似実行で確かめる(使い方は先頭のコメント)。
PID 部品の出力は確かめていない。
