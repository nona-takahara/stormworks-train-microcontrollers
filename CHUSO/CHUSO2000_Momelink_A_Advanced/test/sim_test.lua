-- PID パラメータの選択とダミー出力の疑似実行による検証。
-- 使い方(リポジトリ直下で):
--   node tools/sw-net-sim/build.mjs CHUSO/CHUSO2000_Momelink_A_Advanced/main.sw-net /tmp/momelink_a.graph.lua
--   lua CHUSO/CHUSO2000_Momelink_A_Advanced/test/sim_test.lua /tmp/momelink_a.graph.lua
package.path = "tools/sw-net-sim/?.lua;" .. package.path
local sim_mod = require("sim")

local failed = 0
local function check(name, ok, detail)
    print((ok and "ok   " or "FAIL ") .. name .. (detail and ("  " .. detail) or ""))
    if not ok then failed = failed + 1 end
end

local function run(inertia)
    local sim = sim_mod.new(dofile(arg[1]))
    local out
    for _ = 1, 30 do
        out = sim:step({
            ["Momelink Input"] = { n = { 0.5, 0.2, 0 }, b = { true } },
            ["Physics Input (Z+ is front)"] = { n = { [9] = 12.5 }, b = {} },
            ["Momelink Line Front"] = { n = {}, b = {} }, ["Momelink Line Back"] = { n = {}, b = {} },
            ["Additional Data for Front"] = { n = {}, b = {} }, ["Additional Data for Back"] = { n = {}, b = {} },
            ["Inertia Composite"] = { n = inertia, b = {} },
            ["Rail Adhesion"] = 0,
        })
    end
    return sim, out
end

local function gains(sim)
    return { sim:signal("p_gain"), sim:signal("i_gain"), sim:signal("d_gain"), sim:signal("clamp_size") }
end

local function same(a, b)
    for i = 1, 4 do if math.abs(a[i] - b[i]) > 1e-9 then return false end end
    return true
end

-- プロパティの既定値は P, I, D = 0、Clamp Size = 0.4
local sim, out = run({})
check("N8 = 0 ではプロパティ値を適用", same(gains(sim), { 0, 0, 0, 0.4 }))
check("Brake は 0", out.Brake == 0)
check("Free Wheel Speed は車体速度", out["Free Wheel Speed"] == 12.5)

check("N5〜N7 のみの受信ではプロパティ値を適用", same(gains((run({ [5] = 0.3, [6] = 0.01, [7] = 0.02 }))), { 0, 0, 0, 0.4 }))
check("N8 受信時は N5〜N8 を適用", same(gains((run({ [5] = 0.3, [6] = 0.01, [7] = 0.02, [8] = 0.7 }))), { 0.3, 0.01, 0.02, 0.7 }))

os.exit(failed == 0 and 0 or 1)
