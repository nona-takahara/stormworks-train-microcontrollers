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

local function new_sim(wet, p, q)
    local graph = dofile(arg[1])
    for _, node in ipairs(graph.nodes) do
        if node.type == "PROPERTY_NUMBER" then
            if p and node.attrs.n == "Readhesion Cut p" then node.attrs.value = p end
            if q and node.attrs.n == "Readhesion Recover q" then node.attrs.value = q end
        end
    end
    local sim = sim_mod.new(graph)
    sim.mu = wet and 0.08 or 0.25
    return sim
end

local function step(sim, a, ab, v)
    return sim:step({
        ["Momelink Input"] = { n = { ab, a }, b = {} },
        ["Inertia Composite"] = { n = { K2, K1, A, B }, b = {} },
        ["Physics Sensor"] = { n = { [9] = v }, b = {} },
        ["Rail Adhesion"] = sim.mu,
    })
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
        math.abs(out.Motor - m) < 1e-9 and math.abs(out.Brake - b) < 1e-9 and not out.Slip and not out.Skid,
        string.format("m=%.5f b=%.5f", out.Motor, out.Brake))
end

-- 2. 遅延: 入力の変化から指令の変化まで、モーターもブレーキも 2 tick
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
    check(string.format("latency %s -> %s = 2 tick", c[4], c[1]), n == 2, tostring(n))
end

-- 3. 湿潤で限界を超える要求は、空転と再粘着を繰り返す。抵抗の相殺は残る
local function cycle(a, ab, v, flag)
    local sim = new_sim(true)
    local onsets, prev_low, min_m, max_m = 0, false, math.huge, -math.huge
    local out_flag = false
    for i = 1, 600 do
        local out = step(sim, a, ab, v)
        if i > 10 then
            local value = (flag == "Slip") and out.Motor or out.Brake
            min_m, max_m = math.min(min_m, value), math.max(max_m, value)
            local low = value < ((flag == "Slip") and (A * a * 0.5 + K1 * v) or (B * ab / v * 0.5))
            if low and not prev_low then onsets = onsets + 1 end
            prev_low = low
        end
        out_flag = out_flag or out[flag]
    end
    return onsets, out_flag, min_m, max_m
end
local sim
local n, f, lo, hi = cycle(1.0, 0, 10, "Slip")
check("wet slip repeats", n >= 3 and f, string.format("%d times in 10 s, motor %.4f..%.4f", n, lo, hi))
check("slip keeps resistance cancel", lo >= K1 * 10)
n, f, lo, hi = cycle(0, 1.0, 10, "Skid")
check("wet skid repeats", n >= 3 and f, string.format("%d times in 10 s, brake %.4f..%.4f", n, lo, hi))
n, f = cycle(0.3, 0, 10, "Slip")
check("wet, small demand does not slip", not f)

-- 4. p と q だけで性格が変わる
sim = new_sim(true, 0.7, 0) -- 手動復帰: 要求を 0 にするまで戻らない
local low = run(sim, 600, 1.0, 0, 10).Motor
check("q=0 holds the cut", run(sim, 300, 1.0, 0, 10).Motor == low and run(sim, 1, 1.0, 0, 10).Slip)
run(sim, 10, 0, 0, 10)
check("q=0 recovers after demand returns to 0", not run(sim, 10, 0.3, 0, 10).Slip)
sim = new_sim(true, 0.05, 0.02) -- 高性能: 限界の近くで細かく絞る
run(sim, 60, 1.0, 0, 10)
local worst, sum = math.huge, 0
for _ = 1, 300 do
    local accel = (run(sim, 1, 1.0, 0, 10).Motor - K1 * 10 - K2 * 100) / A
    worst, sum = math.min(worst, accel), sum + accel
end
local limit = 0.08 * 9.81 * 85 / (85 + 36)
check("fast re-adhesion stays near the limit", worst > limit * 0.85 and sum / 300 < limit * 1.1,
    string.format("limit %.3f, mean %.3f, min %.3f m/s2", limit, sum / 300, worst))
sim = new_sim(true)
run(sim, 100, 5.0, 0, 10)
local peak = 0
for _ = 1, 300 do peak = math.max(peak, run(sim, 1, 5.0, 0, 10).Motor) end
check("large demand is still cut far enough", run(sim, 1, 5.0, 0, 10).Slip, string.format("peak motor %.4f", peak))

sim = new_sim(false)
sim.mu = 0
check("unconnected adhesion (0) does not slip", not run(sim, 30, 1.0, 0, 10).Slip)

os.exit(failed == 0 and 0 or 1)
