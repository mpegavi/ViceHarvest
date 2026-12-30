-- 跑整个 mod 的测试（用 ViceHook 的假游戏）。离线跑：lua tools/test.lua

-- 与 ViceHook 一样的 joaat（测试里没有 vh，自己算一遍）。
local function joaat(s)
  local h = 0
  for c in s:lower():gmatch(".") do
    h = (h + c:byte()) & 0xFFFFFFFF
    h = (h + (h << 10)) & 0xFFFFFFFF
    h = h ~ (h >> 6)
  end
  h = (h + (h << 3)) & 0xFFFFFFFF
  h = h ~ (h >> 11)
  return (h + (h << 15)) & 0xFFFFFFFF
end

local function dev(json)
  fake.event("viceharvest.dev", json)
  fake.frame(1)
end

local function stored()
  return (fake.storeTable or {}).viceharvest
end

local function promptId()
  for id, h in pairs(fake.hud) do
    if h.kind == "prompt" then return id end
  end
  return nil
end

local function spawnDeer()
  fake.models[101] = { name = "crm_deer_whitetailed_m_00", kind = "ped" }
  dev('{"cmd":"spawn","model":"crm_deer_whitetailed_m_00"}')
  local found
  for _, e in ipairs(fake.entities) do
    if e.kind == "ped" and e.model == 101 then found = e end
  end
  return found
end

test("Ctrl+Shift+Z 呼出窗口", function()
  fake.load("mod")
  fake.key("CTRL", true)
  fake.key("SHIFT", true)
  fake.key("Z", true)
  fake.frame(1)
  local opened = false
  for _, d in ipairs(fake.draws) do
    if d.kind == "text" and tostring(d.text):find("ViceHarvest 营地", 1, true) then opened = true end
  end
  ok(opened, "窗口打开了")
  fake.key("Z", false); fake.key("SHIFT", false); fake.key("CTRL", false)
end)

test("只按 Z 不会打开窗口", function()
  fake.load("mod")
  fake.key("Z", true)
  fake.frame(1)
  for _, d in ipairs(fake.draws) do
    if d.kind == "text" and tostring(d.text):find("ViceHarvest 营地", 1, true) then
      error("没按 Ctrl+Shift 也打开了")
    end
  end
end)

test("诊断会记下背包里新增的物品", function()
  fake.wardrobe = { "item_a" }
  fake.load("mod")
  fake.frame(70)                       -- 诊断每秒查一次
  fake.wardrobe = { "item_a", "item_b" }
  fake.frame(70)
  local joined = table.concat(fake.file_logs, "\n")
  ok(joined:find("背包多了物品", 1, true), "记下了新增物品")
  ok(joined:find("item_b") or joined:find("0x"), "带上了物品的 hash")
end)

test("挎包会挂到背上", function()
  fake.load("mod")
  fake.models[401] = { name = "prop_am_bag_player_rucksack_leather_01a", kind = "object" }
  fake.natives["ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME"] = function() return 5 end
  fake.frame(2)
  local attached = false
  for _, c in ipairs(fake.calls) do
    if c.name == "ENTITY::ATTACH_ENTITY_TO_ENTITY" then
      attached = true
      eq(c.args[3], 5, "挂在第 5 号骨头上")
      eq(c.args[1].model, 401, "挂的是背包模型")
    end
  end
  ok(attached, "背包挂上了")
end)

test("包满了就收不了", function()
  fake.files["config.ini"] = "[bag]\ncapacity = 1\n"
  fake.load("mod")
  fake.models[101] = { name = "crm_deer_whitetailed_m_00", kind = "ped" }
  local animal = spawnDeer()
  fake.natives["ENTITY::GET_IS_ANIMAL"] = function(p) return p == animal end
  fake.natives["ENTITY::IS_ENTITY_DEAD"] = function(p) return p == animal end
  fake.frame(25)
  local id = promptId()
  ok(id ~= nil, "有提示")
  fake.pressed_prompt = id
  fake.frame(1)
  eq(#((stored().items or {})), 1, "收到了第一份")
  -- 第二只：包满了
  local animal2 = spawnDeer()
  fake.natives["ENTITY::GET_IS_ANIMAL"] = function(p) return p == animal or p == animal2 end
  fake.natives["ENTITY::IS_ENTITY_DEAD"] = function(p) return p == animal or p == animal2 end
  fake.frame(25)
  local id2 = promptId()
  ok(id2 ~= nil, "第二只也有提示")
  fake.pressed_prompt = id2
  fake.frame(1)
  eq(#((stored().items or {})), 1, "包满了，没收第二份")
end)

test("mod 能加载，不报错", function()
  fake.load("mod")
  ok(fake.storeTable ~= nil, "store 在")
end)

test("选区域会在地图上放路标，并记住", function()
  fake.load("mod")
  dev('{"cmd":"mark","index":2}')
  local st = stored()
  ok(st ~= nil, "写进了存档")
  eq(st.region, "buckskin", "记住区域")
  local n = 0
  for _ in pairs(fake.markers) do n = n + 1 end
  eq(n, 1, "地图上有一个标记")
end)

test("靠近死动物会出提示，按下就收到背包", function()
  fake.load("mod")
  local animal = spawnDeer()
  ok(animal ~= nil, "生成了鹿")
  fake.natives["ENTITY::GET_IS_ANIMAL"] = function(ped) return ped == animal end
  fake.natives["ENTITY::IS_ENTITY_DEAD"] = function(ped) return ped == animal end

  fake.frame(25)          -- 扫描器每 300ms 跑一次
  local id = promptId()
  ok(id ~= nil, "出现了处理提示")

  fake.pressed_prompt = id
  fake.frame(1)
  local st = stored()
  ok(st and st.items and st.items[1], "进了背包")
  eq(st.items[1].id, "deer", "是鹿肉")
  eq(st.items[1].count, 1, "一块")
  eq(st.items[1].grade, 2, "两星")
end)

test("不能吃的动物不给食材", function()
  fake.load("mod")
  fake.models[102] = { name = "crm_dog_boxer_m_00", kind = "ped" }
  dev('{"cmd":"spawn","model":"crm_dog_boxer_m_00"}')
  local animal
  for _, e in ipairs(fake.entities) do
    if e.kind == "ped" and e.model == 102 then animal = e end
  end
  fake.natives["ENTITY::GET_IS_ANIMAL"] = function(ped) return ped == animal end
  fake.natives["ENTITY::IS_ENTITY_DEAD"] = function(ped) return ped == animal end
  fake.frame(25)
  local id = promptId()
  ok(id ~= nil, "也有提示")
  fake.pressed_prompt = id
  fake.frame(1)
  local st = stored()
  ok(not (st and st.items and st.items[1]), "背包还是空的")
end)

test("支起营地会摆出道具", function()
  fake.load("mod")
  fake.models[201] = { name = "prop_am_camping_stove_01a", kind = "object" }
  fake.models[202] = { name = "prop_am_firepit_05a", kind = "object" }
  fake.models[203] = { name = "prop_am_firewood_pile_01a", kind = "object" }
  dev('{"cmd":"camp"}')
  local st = stored()
  ok(st and st.camp, "营地记住了")
  eq(#fake.spawned, 3, "摆了三件道具")
end)

test("没材料做不了菜", function()
  fake.load("mod")
  fake.models[201] = { name = "prop_am_camping_stove_01a", kind = "object" }
  fake.models[202] = { name = "prop_am_firepit_05a", kind = "object" }
  fake.models[203] = { name = "prop_am_firewood_pile_01a", kind = "object" }
  dev('{"cmd":"camp"}')
  dev('{"cmd":"cook","index":1}')
  local st = stored()
  eq(#(st.dishes or {}), 0, "没有菜")
end)

test("见过的动物按物种记，地图上一个物种一个点", function()
  fake.load("mod")
  fake.models[101] = { name = "crm_deer_whitetailed_m_00", kind = "ped" }
  dev('{"cmd":"spawn","model":"crm_deer_whitetailed_m_00"}')
  local animal
  for _, e in ipairs(fake.entities) do
    if e.kind == "ped" and e.model == 101 then animal = e end
  end
  fake.natives["ENTITY::GET_IS_ANIMAL"] = function(p) return p == animal end
  fake.natives["ENTITY::IS_ENTITY_DEAD"] = function() return false end
  fake.frame(140)          -- 扫描器每 2 秒跑一次
  local st = stored()
  ok(st and st.sightings and st.sightings[1], "记下了见过的动物")
  eq(st.sightings[1].id, "deer", "是鹿")
  eq(st.sightings[1].count, 1, "一只")
  local n = 0
  for _ in pairs(fake.markers) do n = n + 1 end
  eq(n, 1, "地图上只有一个点")
end)

test("完整的流程：打猎 → 支营 → 烤 → 吃", function()
  fake.load("mod")
  -- 营地道具
  fake.models[201] = { name = "prop_am_camping_stove_01a", kind = "object" }
  fake.models[202] = { name = "prop_am_firepit_05a", kind = "object" }
  fake.models[203] = { name = "prop_am_firewood_pile_01a", kind = "object" }
  fake.models[301] = { name = "prop_am_eat_sandwich_sub_01a", kind = "object" }
  fake.models[302] = { name = "prop_am_spatula_01a", kind = "object" }
  -- 动物
  local animal = spawnDeer()
  fake.natives["ENTITY::GET_IS_ANIMAL"] = function(ped) return ped == animal end
  fake.natives["ENTITY::IS_ENTITY_DEAD"] = function(ped) return ped == animal end
  -- 动画字典存在
  fake.anims[joaat("ambient@scenarios@prop@bbqgas@cook@burgers@male_a@average@base")] = true
  fake.anims[joaat("ambient@scenarios@lean@wall@back@eat@handheldfood@male_a@average@base")] = true
  -- 记下回血前后的差别
  local health = 100
  fake.natives["ENTITY::GET_ENTITY_HEALTH"] = function() return health end
  fake.natives["ENTITY::SET_ENTITY_HEALTH"] = function(_, v) health = v end

  -- 1. 打死并收取
  fake.frame(25)
  local id = promptId()
  ok(id ~= nil, "有提示")
  fake.pressed_prompt = id
  fake.frame(1)
  local st = stored()
  eq(st.items[1].id, "deer", "收到鹿肉")

  -- 2. 支起营地
  dev('{"cmd":"camp"}')
  ok(stored().camp, "营地支起来了")

  -- 3. 烤肉
  dev('{"cmd":"cook","index":1}')
  eq(#(stored().items or {}), 0, "材料被扣掉了")
  local cookCall
  for _, c in ipairs(fake.calls) do
    if c.name == "TASK::PLAY_ENTITY_SCRIPTED_ANIM" then cookCall = c end
  end
  ok(cookCall ~= nil, "烹饪调了播动画的 native")
  local cookBuf = cookCall.args[2]
  eq(cookBuf:u32(0x08), joaat("ambient@scenarios@prop@bbqgas@cook@burgers@male_a@average@base"), "烤的是烧烤动画")
  eq(cookBuf:u32(0x0C), joaat("base"), "clip base")
  eq(cookBuf:i64(0x40), 0, "全身（槽位 0）")
  eq(cookBuf:i64(0x38), 3, "循环 + 停在最后一帧")
  fake.frame(300)          -- 烤肉要 4 秒
  local dishes = stored().dishes
  eq(#dishes, 1, "做好了一道菜")
  eq(dishes[1].id, "roast", "是烤肉")
  eq(dishes[1].grade, 2, "两星")

  -- 4. 吃
  local before = health
  dev('{"cmd":"eat","index":1}')
  ok(health > before, "血量涨了")
  eq(#(stored().dishes or {}), 0, "菜吃掉了")
  local eatCall
  for _, c in ipairs(fake.calls) do
    if c.name == "TASK::PLAY_ENTITY_SCRIPTED_ANIM" then eatCall = c end
  end
  ok(eatCall ~= nil, "吃的时候调了播动画的 native")
  local eatBuf = eatCall.args[2]
  eq(eatBuf:u32(0x08), joaat("ambient@scenarios@lean@wall@back@eat@handheldfood@male_a@average@base"),
     "播的是吃东西的动画")
  eq(eatBuf:u32(0x0C), joaat("base"), "clip base")
  eq(eatBuf:i64(0x40), 0, "全身（槽位 0）")

  -- 5. 手里拿着食物，吃完会收走
  local food, spatula
  for _, s in ipairs(fake.spawned) do
    if s.model == 301 then food = s end
    if s.model == 302 then spatula = s end
  end
  ok(food ~= nil, "手里有食物道具")
  ok(spatula ~= nil, "烹饪时手里有厨具")
  fake.frame(200)
  ok(food.deleted, "吃完道具被收走了")

  -- 6. 有日志
  ok(#fake.file_logs > 0, "写进了 mod.log")
  local joined = table.concat(fake.file_logs, "\n")
  ok(joined:find("收取"), "日志里有收取记录")
  ok(joined:find("做好了"), "日志里有烹饪记录")
  ok(joined:find("吃下"), "日志里有进食记录")
end)
