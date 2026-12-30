-- 纯逻辑测试：模型映射、品质、材料、效果。离线跑：lua tools/test.lua
local data = dofile("mod/data.lua")
local logic = dofile("mod/logic.lua")

test("动物模型名映射到食材", function()
  eq(logic.species_for(data, "crm_deer_whitetailed_m_00").id, "deer", "白尾鹿")
  eq(logic.species_for(data, "crm_boar_wild_m_00").id, "boar", "野猪")
  eq(logic.species_for(data, "crb_chicken_leghorn_m_00").id, "chicken", "鸡")
  eq(logic.species_for(data, "crb_duck_mottled_m_00").id, "duck", "鸭")
  eq(logic.species_for(data, "crr_alligator_american_m_00").id, "gator", "短吻鳄")
  eq(logic.species_for(data, "crf_redsnapper_m_00").id, "fish", "鱼")
end)

test("不能吃的东西不进食材表", function()
  eq(logic.species_for(data, "crm_dog_boxer_m_00"), nil, "狗")
  eq(logic.species_for(data, "crm_cat_shorthairamerican_f_00"), nil, "猫")
  eq(logic.species_for(data, "crm_dolphin_shortbeakedcommon_m_00"), nil, "海豚")
  eq(logic.species_for(data, nil), nil, "没有模型名")
end)

test("品质按体型算，爆头加一档", function()
  local deer = logic.species_for(data, "crm_deer_whitetailed_m_00")
  local rabbit = logic.species_for(data, "crm_rabbit_cottontaileastern_m_00")
  local bear = logic.species_for(data, "crm_bear_blackamerican_m_00")
  eq(logic.grade_for(deer, {}), 2, "鹿两星")
  eq(logic.grade_for(deer, { headshot = true }), 3, "鹿爆头三星")
  eq(logic.grade_for(rabbit, {}), 1, "兔子一星")
  eq(logic.grade_for(rabbit, { headshot = true }), 2, "兔子爆头两星")
  eq(logic.grade_for(bear, { headshot = true }), 3, "熊最多三星")
end)

test("同类食材合并数量，保留最好的品质", function()
  local deer = logic.species_for(data, "crm_deer_whitetailed_m_00")
  local items = {}
  items = logic.add_ingredient(items, deer, 1)
  items = logic.add_ingredient(items, deer, 3)
  eq(#items, 1, "只有一条记录")
  eq(items[1].count, 2, "两块")
  eq(items[1].grade, 3, "保留三星")
  eq(items[1].name, "鹿肉", "名字")
end)

test("两个灶台效果不一样", function()
  local grill, pot = data.stations[1], data.stations[2]
  eq(grill.id, "grill", "烧烤架")
  eq(pot.id, "pot", "锅")
  local kinds = {}
  for _, b in ipairs(grill.buffs) do kinds[b.stat] = true end
  ok(kinds.health, "烧烤架回血")
  ok(not kinds.focus, "烧烤架不充专注")
  local potKinds = {}
  for _, b in ipairs(pot.buffs) do potKinds[b.stat] = true end
  ok(potKinds.focus, "锅充专注")
end)

test("吃下去的效果按品质放大", function()
  local buffs = data.stations[2].buffs   -- 锅：回血 25、专注 30
  local low = logic.buffs_for(buffs, { { grade = 1 } })
  eq(low[1].amount, 25, "一星不加成")
  local mid = logic.buffs_for(buffs, { { grade = 2 } })
  eq(mid[1].amount, 35, "两星 1.4 倍")
  local high = logic.buffs_for(buffs, { { grade = 3 } })
  eq(high[1].amount, 45, "三星 1.8 倍")
  eq(#high, 2, "两种效果")
  eq(high[2].stat, "focus", "有专注")
end)

test("扣掉一份食材", function()
  local deer = logic.species_for(data, "crm_deer_whitetailed_m_00")
  local items = logic.add_ingredient({}, deer, 2)
  logic.consume_one(items, items[1])
  eq(#items, 0, "扣光了就从清单里去掉")
  local items2 = logic.add_ingredient({}, deer, 2)
  items2 = logic.add_ingredient(items2, deer, 2)
  logic.consume_one(items2, items2[1])
  eq(items2[1].count, 1, "还剩一份")
end)

test("星星显示", function()
  eq(logic.stars(1), "★☆☆", "一星")
  eq(logic.stars(3), "★★★", "三星")
end)

test("区域表没问题", function()
  ok(#data.regions >= 5, "区域够多")
  for _, r in ipairs(data.regions) do
    ok(type(r.name) == "string" and r.name ~= "", "区域有名字")
    ok(type(r.x) == "number" and type(r.y) == "number", "区域有坐标")
  end
end)
