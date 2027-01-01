-- ゲート網の疑似実行で、指令の値・遅延の段数・空転と滑走を確かめる。
-- 使い方(リポジトリ直下で):
--   node tools/sw-net-sim/build.mjs CHUSO/CHUSO2000_Inertia_Compensation/main.sw-net /tmp/inertia.graph.lua
--   lua CHUSO/CHUSO2000_Inertia_Compensation/test/sim_test.lua /tmp/inertia.graph.lua
package.path = "tools/sw-net-sim/?.lua;" .. package.path
local sim_mod = require("sim")

local A, K1, K2, B = 0.0267, 0.00284, 2.1e-6, 0.50 -- モ2000形の測定値から
local failed = 0
local function check(name, ok, detail)
    print((ok and "ok   " or "FAIL ") .. name .. (detail and ("  " .. detail) or ""))
    if not ok then failed = failed + 1 end
end

local function new_sim(wet)
    local sim = sim_mod.new(dofile(arg[1]))
    sim.mu = wet and 0.08 or 0.25
    return sim
end

local function step(sim, a, ab, v)
    local out = sim:step({
        ["Momelink Input"] = { n = { ab, a }, b = {} },
        ["Inertia Composite"] = { n = { K2, K1, A, B, [9] = sim.nd, [10] = sim.nb }, b = {} },
        ["Physics Input (Z+ is front)"] = { n = { [9] = v }, b = {} },
        ["Rail Adhesion"] = sim.mu,
        ["Momelink Line Front"] = { n = {}, b = {} }, ["Momelink Line Back"] = { n = {}, b = {} },
        ["Additional Data for Front"] = { n = { [15] = 1911, [16] = 7 }, b = { [16] = true } },
        ["Additional Data for Back"] = { n = { [1] = 3 }, b = {} },
    })
    out.Slip, out.Skid = sim:signal("slipping"), sim:signal("skidding")
    return out
end

local function run(sim, ticks, a, ab, v)
    local out
    for _ = 1, ticks do out = step(sim, a, ab, v) end
    return out
end

local function expect(a, ab, v)
    local b = (v ~= 0) and B * ab / math.abs(v) or 0
    return (A * a + K1 * v + K2 * v * math.abs(v)) / (1 - b), b
end

-- 1. 乾燥の通常運転では、式の値がそのまま出る
for _, c in ipairs({ { 0.8, 0, 10 }, { 0, 0.9, 15 }, { -0.5, 0.4, 20 }, { -0.8, 0, -10 }, { 0.5, 0, 0 }, { 0, 1, 0 } }) do
    local sim = new_sim(false)
    local out = run(sim, 30, c[1], c[2], c[3])
    local m, b = expect(c[1], c[2], c[3])
    check(string.format("formula a=%g a_b=%g v=%g", c[1], c[2], c[3]),
        math.abs(out.Motor - m) < 1e-9 and math.abs(out.Brake - math.min(B * c[2] / math.max(math.abs(c[3]), 0.01), 1)) < 1e-9 and not out.Slip and not out.Skid,
        string.format("m=%.5f b=%.5f", out.Motor, out.Brake))
end

-- 2. 遅延: 入力の変化から指令の変化まで 2 tick。走行抵抗の相殺(v)だけは 3 tick
local function latency(field, before, after)
    local sim = new_sim(false)
    local base = run(sim, 30, before[1], before[2], before[3])[field]
    for i = 1, 10 do
        if math.abs(step(sim, after[1], after[2], after[3])[field] - base) > 1e-12 then return i end
    end
end
for _, c in ipairs({
    { "Motor", { 0.5, 0, 10 }, { 0.8, 0, 10 }, "a" },
    { "Motor", { 0.5, 0, 10 }, { 0.5, 0, 12 }, "v" },
    { "Motor", { 0, 0.5, 10 }, { 0, 0.9, 10 }, "a_b" },
    { "Brake", { 0, 0.5, 10 }, { 0, 0.9, 10 }, "a_b" },
    { "Brake", { 0, 0.5, 10 }, { 0, 0.5, 12 }, "v" },
}) do
    local n = latency(c[1], c[2], c[3])
    local want = (c[4] == "v" and c[1] == "Motor") and 3 or 2
    check(string.format("latency %s -> %s = %d tick", c[4], c[1], want), n == want, tostring(n))
end

-- 3. 車輪の物理(車体の速度は 10 m/s に固定)
local limit = 0.08 * 9.81 * 85 / (85 + 36)
local function force(out, v) return (out.Motor * (1 - out.Brake) - K1 * v - K2 * v * math.abs(v)) / A end
local function ticks_until(sim, n, a, ab, v, done)
    for i = 1, n do
        if done(step(sim, a, ab, v)) then return i end
    end
end

local sim = new_sim(true)
local out = run(sim, 120, 0.3, 0, 10)
check("small demand sticks", not out.Slip and out["Wheel Speed"] == 10)

out = run(sim, 30, 1.0, 0, 10)
local w30 = out["Wheel Speed"] - 10
out = run(sim, 60, 1.0, 0, 10)
local w90 = out["Wheel Speed"] - 10
check("wheel keeps spinning up while demand exceeds adhesion", out.Slip and w90 > w30 and w30 > 0,
    string.format("w %.2f -> %.2f m/s", w30, w90))
check("transmitted force falls below the limit", force(out, 10) < limit * 0.85 and force(out, 10) > limit * 0.6,
    string.format("force %.3f, limit %.3f", force(out, 10), limit))

local n = ticks_until(sim, 600, 0, 0, 10, function(o) return not o.Slip end)
check("re-adhesion takes time after demand is cut", n and n > 10, tostring(n) .. " tick")
out = run(sim, 60, 0, 0, 10)
check("after re-adhesion the commands are the plain formula", math.abs(out.Motor - expect(0, 0, 10)) < 1e-9)

out = run(sim, 600, 0, 1.0, 10)
check("heavy braking locks the wheel, not beyond", out.Skid and math.abs(out["Wheel Speed"]) < 1e-9,
    string.format("wheel %.3f m/s", out["Wheel Speed"]))
check("locked wheel releases when brake is cut", ticks_until(sim, 900, 0, 0, 10, function(o) return not o.Skid end) ~= nil)

sim = new_sim(true)
out = run(sim, 90, -1.0, 0, -10)
check("reverse spins the same way", out.Slip and out["Wheel Speed"] < -10, string.format("wheel %.2f", out["Wheel Speed"]))

sim = new_sim(true)
out = run(sim, 120, 0, 1.0, 0)
check("standing with brake does not spin", not out.Slip and not out.Skid and out.Motor == 0)

sim = new_sim(false)
sim.mu = 0
out = run(sim, 120, 1.0, 0, 10)
check("unconnected adhesion (0) is dry: normal demand sticks",
    not out.Slip and math.abs(out.Motor - expect(1.0, 0, 10)) < 1e-9)
out = run(sim, 120, 2.0, 0, 10)
check("unconnected adhesion (0) is dry: heavy demand slips", out.Slip)

-- 4. 軸の構成。1 軸駆動 + 4 軸制動(気動車)
local function axles(nd, nb, wet)
    local s = new_sim(wet)
    s.nd, s.nb = nd, nb
    return s
end

sim = axles(4, 4, true)
out = run(sim, 120, 0.3, 0, 10)
check("4 driven axles: 0.3 m/s2 sticks", not out.Slip)
sim = axles(1, 4, true)
out = run(sim, 120, 0.3, 0, 10)
check("1 driven axle: 0.3 m/s2 spins the drive wheel only",
    out.Slip and out["Wheel Speed"] > 10.5 and out["Free Wheel Speed"] == 10,
    string.format("drive %.2f free %.2f", out["Wheel Speed"], out["Free Wheel Speed"]))
check("1 driven axle: only its share of adhesion is lost", force(out, 10) > limit / 4 * 0.6 and force(out, 10) < limit / 4,
    string.format("force %.3f", force(out, 10)))
sim = axles(1, 4, false)
out = run(sim, 60, 0.3, 0, 10)
check("1 driven axle, dry: plain formula", not out.Slip and math.abs(out.Motor - expect(0.3, 0, 10)) < 1e-9)
sim = axles(1, 4, true)
out = run(sim, 600, 0, 1.0, 10)
check("heavy braking locks both wheel groups", out.Skid and out["Wheel Speed"] == 0 and out["Free Wheel Speed"] == 0,
    string.format("drive %.2f free %.2f", out["Wheel Speed"], out["Free Wheel Speed"]))
sim = axles(0, 4, true)
out = run(sim, 120, 0.3, 0, 10)
check("trailer car never spins", not out.Slip and out["Free Wheel Speed"] == 10)
out = run(sim, 600, 0, 1.0, 10)
check("trailer car can skid", out.Skid and out["Free Wheel Speed"] < 1)

sim = new_sim(true)
out = run(sim, 120, 0.3, 0, 10)
check("no axle counts sent: treated as 4 driven, 4 braked", not out.Slip)

-- 5. 限界を超えて要求が跳んでも、指令は突き出ない
for _, mu in ipairs({ 0.12, 0.08 }) do
    for _, nd in ipairs({ 4, 1 }) do
        sim = axles(nd, 4, true)
        sim.mu = mu
        local lim, peak = mu * 9.81 * 85 / 121, 0
        for i = 1, 1200 do
            out = step(sim, 1.0 - 0.5 * ((i - 1) % 60) / 60, 0, 10)
            if i > 10 then peak = math.max(peak, force(out, 10)) end
        end
        check(string.format("sawtooth never exceeds adhesion (mu=%g, %d driven)", mu, nd), peak <= lim * nd / 4 + 1e-9,
            string.format("peak %.3f, limit %.3f", peak, lim * nd / 4))
    end
end

-- 6. 付加データは連結線へ 1 tick で中継し、Momelink の ID だけ消す
sim = new_sim(false)
out = step(sim, 0, 0, 0)
local front, back = out["Momelink Line Front_2"], out["Momelink Line Back_2"]
check("additional data is relayed without the Momelink ID",
    front.n[15] == 0 and front.n[16] == 7 and front.b[16] == true and back.n[1] == 3 and back.n[15] == 0)

-- 7. モーター指令は ±1 に収まる(停止間際は b が 1 をまたぐ)
check("brake holds at standstill", run(new_sim(false), 30, 0, 1.0, 0).Brake == 1)
check("no brake demand, no brake at standstill", run(new_sim(false), 30, 0, 0, 0).Brake == 0)
sim = new_sim(false)
sim.mu = 100 -- 粘着の限界に当てずに、指令の上限を見る
check("motor command is clamped to 1", run(sim, 30, 100, 0, 10).Motor == 1)
check("motor command is clamped to -1", run(sim, 30, -100, 0, 10).Motor == -1)
for _, v in ipairs({ 0.501, 0.499 }) do
    out = run(new_sim(false), 30, 0.5, 1.0, v)
    check(string.format("near stop stays within 1 (v=%g)", v), math.abs(out.Motor) <= 1, string.format("m=%.3f", out.Motor))
end

os.exit(failed == 0 and 0 or 1)
