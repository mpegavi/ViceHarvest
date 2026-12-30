-- ViceHarvest：GTA VI 打猎 → 烹饪 → 进食。
-- 基于 ViceHook 的 Lua mod（需要 ViceHook.dll + ViceLua.asi，或装了 ViceMenu）。
-- 数据在 data.lua，规则在 logic.lua，这里只做粘合。

local data = require("data")
local logic = require("logic")
local diag = require("diag")

local STORE_KEY = "viceharvest"
local CAMP_OWNER = "ViceHarvest"

local state = vh.store.get(STORE_KEY) or {}
state.items = state.items or {}      -- 食材
state.dishes = state.dishes or {}    -- 做好的菜
state.region = state.region or nil   -- 记住上次选的动物区域
state.camp = state.camp or nil       -- 营地位置
state.sightings = state.sightings or {}  -- 见过的活物

local sightingMarkers = {}   -- 地图上那些动物点的标记 id

local ui = { open = false, page = 1, region = 1, recipe = 1, dish = 1 }
local PAGES = { "动物区域", "行囊", "烹饪", "营地", "发现", "日志", "设置", "诊断" }

-- ---- 日志 -------------------------------------------------------------------------------------
-- 三处都写：ViceHook.log（排查用）、mod.log（本 mod 文件夹，跨会话）、游戏内的日志页。

local LOG_MAX = 80
local logLines = {}

-- ---- 设置（存在 mod 文件夹的 config.ini 里） ---------------------------------------------------

local function cfgGet(section, key, default)
  if vh.has("config") then
    local v = vh.config.get(section, key, default)
    if v ~= nil then return v end
  end
  return default
end

local function cfgSet(section, key, value)
  if vh.has("config") then vh.config.set(section, key, value) end
end

-- 快捷键："ctrl+shift+z" 这种写法。修饰键要按着，最后那个键要刚按下。
local function parseCombo(str)
  local mods, key = {}, nil
  for part in tostring(str or ""):lower():gmatch("[^+]+") do
    part = part:match("^%s*(.-)%s*$")
    if part == "ctrl" or part == "control" then mods.ctrl = true
    elseif part == "shift" then mods.shift = true
    elseif part == "alt" then mods.alt = true
    elseif part ~= "" then key = part:upper() end
  end
  return mods, key
end

local function comboPressed(combo)
  local mods, key = parseCombo(combo)
  if not key then return false end
  if mods.ctrl and not vh.key_down("CTRL") then return false end
  if mods.shift and not vh.key_down("SHIFT") then return false end
  if mods.alt and not vh.key_down("ALT") then return false end
  return vh.key_pressed(key)
end

local function logEvent(text)
  local line = os.date("%H:%M:%S") .. "  " .. tostring(text)
  logLines[#logLines + 1] = line
  if #logLines > LOG_MAX then table.remove(logLines, 1) end
  vh.log(text)
  if cfgGet("log", "file", true) and vh.has("log_file") then vh.log_file(text) end
end


local processed = {}   -- 已经处理过的尸体
local target = nil     -- 面前那具可以处理的尸体
local targetName = nil
local prompt = nil
local marker = nil     -- 地图路标（运行时，mod 关掉就没了）
local campObjects = {}

local ANIM = {
  cook = { "ambient@scenarios@prop@bbqgas@cook@burgers@male_a@average@base", "base" },
  cook_f = { "ambient@scenarios@prop@flattopgrill@cook@meat@male_a@average@base", "base_food_patty" },
  eat = { "ambient@scenarios@lean@wall@back@eat@handheldfood@male_a@average@base", "base" },
}

-- ---- 小工具 -----------------------------------------------------------------------------------

local function save() vh.store.set(STORE_KEY, state) end

local function me() return vh.native("PLAYER::PLAYER_PED_ID") end

local function here() return vh.native("ENTITY::GET_ENTITY_COORDS", me(), true) end

local function dist(a, b)
  if not a or not b then return math.huge end
  local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- 直接用 TASK::PLAY_ENTITY_SCRIPTED_ANIM 播完整身体动画。
-- vh.anim.play 会先清任务，再用它自己的固定参数（槽位 = 1，半身/次要层）播，游戏里"在播"但人物不动；
-- 这里按 m0-mod-menu 在游戏里验证过的参数播：槽位 0 = 全身，blend 8.0，anim_flags 0x1 循环 / 0x2 停在最后一帧。
local function playFullBody(dict, clip, loop, hold_last)
  local dh, ch = vh.joaat(dict), vh.joaat(clip)
  vh.anim.request(dict)
  if not vh.anim.loaded(dict) then return false, "loading" end
  local b = vh.buffer(0x90)
  b:set_u32(0x08, dh)        -- clip dict hash
  b:set_u32(0x0C, ch)        -- clip hash
  b:set_f32(0x10, 0.0)       -- start phase
  b:set_f32(0x14, 1.0)       -- playback rate
  b:set_f32(0x18, 1.0)       -- weight
  b:set_u32(0x1C, 0)         -- filter hash
  b:set_f32(0x20, 8.0)       -- blend in
  b:set_f32(0x24, 8.0)       -- blend out
  b:set_i32(0x28, -1)        -- duration: whole clip
  b:set_u32(0x34, 0)         -- misc flags
  local flags = 0
  if loop then flags = flags | 1 end
  if hold_last then flags = flags | 2 end
  b:set_i64(0x38, flags)     -- anim flags
  b:set_i64(0x40, 0)         -- 0 = 全身（1 = 上半身 / 次要层）
  b:set_i64(0x48, 0)         -- ai / physics flags
  b:set_f32(0x50, 8.0)       -- blend out alt
  vh.native("TASK::CLEAR_PED_TASKS", me(), true, false)
  vh.native("TASK::PLAY_ENTITY_SCRIPTED_ANIM", me(), b)
  return true
end

local function tryPlay(anim, loop, attempts)
  if not vh.anim.exists(anim[1]) then
    logEvent("动画字典不在游戏里：" .. anim[1])
    return false
  end
  local ok, why = playFullBody(anim[1], anim[2], loop, true)
  if ok then
    logEvent("播放动画：" .. anim[2] .. (loop and "（循环）" or ""))
    return true
  end
  if why == "loading" and attempts > 0 then
    -- 字典还没加载完，稍后再试
    vh.after(100, function() tryPlay(anim, loop, attempts - 1) end)
  else
    logEvent("动画没播成：" .. tostring(why))
  end
  return false
end

local function playAnim(anim, loop)
  if not anim then return false end
  return tryPlay(anim, loop == true, 20)
end

local animUntil = 0   -- 动画播放期间锁输入，免得走路把动作打断

local function stopAnim(anim)
  if anim then vh.anim.stop(me(), anim[1], anim[2]) end
  animUntil = 0
end

-- 找一根骨头：候选名里第一个查得到的
local function boneIndex(bones)
  for _, name in ipairs(bones) do
    local idx = vh.native("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", me(), vh.joaat(name))
    if idx and idx > 0 then return idx, name end
  end
  return nil
end

local function handBoneIndex()
  return boneIndex(HAND_BONES)
end

-- 把一个实体挂到玩家身上的某根骨上；挂不上返回 nil
local function attachToBone(obj, bones, offset)
  local idx, name = boneIndex(bones)
  if not idx then return nil end
  local ok = pcall(vh.native, "ENTITY::ATTACH_ENTITY_TO_ENTITY", obj, me(), idx,
                   offset.pos, offset.rot, false, false, false, false, 0)
  if not ok then return nil end
  return name
end

local function recipeById(id)
  for _, r in ipairs(data.recipes) do if r.id == id then return r end end
  return nil
end

-- ---- 地图区域 ---------------------------------------------------------------------------------

local function markRegion(index)
  local r = data.regions[index or ui.region]
  if not r then return end
  if marker then vh.marker_remove(marker) end
  local m = vh.marker_add({ x = r.x, y = r.y, z = r.z }, "waypoint")
  if not m then
    vh.notify("地图标记失败")
    return
  end
  marker = m
  state.region = r.id
  save()
  logEvent("地图标记：" .. r.name)
  vh.notify("已在地图标记：" .. r.name .. "（" .. r.note .. "）")
end

local function regionName()
  for _, r in ipairs(data.regions) do if r.id == state.region then return r.name end end
  return nil
end

-- ---- 身上的挎包 -------------------------------------------------------------------------------

local bagObjects = {}   -- 背上的包
local bagPed = nil      -- 包挂在谁身上（换角色/重生后要重挂）

local function bagCapacity()
  local n = tonumber(cfgGet("bag", "capacity", "8")) or 8
  return n
end

local function bagVisible()
  return cfgGet("bag", "visible", true)
end

-- 包里现在有多少份（食材 + 菜）
local function bagCount()
  local n = 0
  for _, it in ipairs(state.items or {}) do n = n + (it.count or 1) end
  n = n + #(state.dishes or {})
  return n
end

local function clearBag()
  for _, obj in ipairs(bagObjects) do
    pcall(vh.native, "ENTITY::DETACH_ENTITY", obj, true, true)
    vh.delete_entity(obj)
  end
  bagObjects = {}
end

-- 把包挂到背上；玩家换了角色（重生、换主角）就重挂
local function ensureBag()
  if not bagVisible() then
    if #bagObjects > 0 then clearBag() end
    return
  end
  local ped = me()
  if bagPed == ped and #bagObjects > 0 then return end
  clearBag()
  bagPed = ped
  local key = vh.find_model(data.bag.model) or vh.find_model(data.bag.alt_model)
  if not key then
    logEvent("没有背包模型：" .. data.bag.model)
    return
  end
  local at = vh.native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", ped, { x = 0.0, y = -0.15, z = 0.0 })
  local obj = vh.spawn_object(key, at)
  if not obj then return end
  vh.entity_owner(obj, CAMP_OWNER)
  local bone = attachToBone(obj, data.bag.bones, data.bag.offset)
  if bone then
    bagObjects[#bagObjects + 1] = obj
    logEvent("挎包挂到 " .. bone .. " 上：" .. data.bag.model)
  else
    -- 查不到背骨就摆在身后
    bagObjects[#bagObjects + 1] = obj
    logEvent("没找到背骨，挎包摆在身后")
  end
end

-- 包不在身上时，每帧把它摆在身后
local function updateBag()
  if #bagObjects == 0 then return end
  local at = vh.native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", me(), { x = 0.0, y = -0.15, z = 0.0 })
  for _, obj in ipairs(bagObjects) do
    vh.native("ENTITY::SET_ENTITY_COORDS", obj, at, false, false, false, false, 0.0)
  end
end

-- ---- 猎物 -------------------------------------------------------------------------------------

-- 扫一圈周围的活物，按"物种"记下见过的地方：地图上每个物种一个点，不是每只动物一个点。
local SIGHT_RADIUS = 120
local SIGHT_CELL = 40      -- 多近算同一只（米）
local refreshSightingMarkers   -- 前向声明

local function scanForAnimals()
  local p = here()
  local list = vh.nearby("ped", p, cfgGet("scan", "radius", SIGHT_RADIUS))
  if not list then return end
  local changed = false
  for _, ped in ipairs(list) do
    if not vh.native("ENTITY::IS_ENTITY_DEAD", ped) and vh.native("ENTITY::GET_IS_ANIMAL", ped) then
      local model = vh.model_name(vh.model_key(ped))
      local species = logic.species_for(data, model)
      if species then
        local at = vh.native("ENTITY::GET_ENTITY_COORDS", ped, true)
        local rec
        for _, s in ipairs(state.sightings) do
          if s.id == species.id then rec = s break end
        end
        if not rec then
          rec = { id = species.id, name = species.name, cells = {}, x = at.x, y = at.y, z = at.z, at = os.time() }
          state.sightings[#state.sightings + 1] = rec
          logEvent("发现：" .. species.name)
        end
        -- 30 米一格，同一格只算一只
        local cell = math.floor(at.x / SIGHT_CELL) .. "," .. math.floor(at.y / SIGHT_CELL)
        if not rec.cells[cell] then
          rec.cells[cell] = true
          rec.count = (rec.count or 0) + 1
          changed = true
        end
        rec.x, rec.y, rec.z = at.x, at.y, at.z
        rec.at = os.time()
      end
    end
  end
  if changed then
    save()
    refreshSightingMarkers()
  end
end

-- 地图上每个见过的物种一个点（自己标的标记，橙色 objective 样式，和蓝色路标区分）。
refreshSightingMarkers = function()
  for _, id in ipairs(sightingMarkers) do vh.marker_remove(id) end
  sightingMarkers = {}
  if not cfgGet("map", "animal_points", true) then return end
  for _, s in ipairs(state.sightings) do
    local id = vh.marker_add({ x = s.x, y = s.y, z = s.z }, "objective")
    if id then
      vh.marker_colour(id, "orange")
      sightingMarkers[#sightingMarkers + 1] = id
    end
  end
end

local function scanForCarcass()
  local p = here()
  local list = vh.nearby("ped", p, 12)
  local best, bestD
  for _, ped in ipairs(list or {}) do
    if not processed[ped] then
      local isAnimal = vh.native("ENTITY::GET_IS_ANIMAL", ped)
      if isAnimal and vh.native("ENTITY::IS_ENTITY_DEAD", ped) then
        local d = dist(p, vh.native("ENTITY::GET_ENTITY_COORDS", ped, true))
        if not bestD or d < bestD then best, bestD = ped, d end
      end
    end
  end
  if best == target then return end
  target = best
  targetName = nil
  if target then
    local model = vh.model_name(vh.model_key(target))
    local species = logic.species_for(data, model)
    targetName = species and species.name or "猎物"
  end
end

local function harvest()
  local ped = target
  if not ped then return end
  processed[ped] = true
  target = nil
  local model = vh.model_name(vh.model_key(ped))
  local species = logic.species_for(data, model)
  if not species then
    logEvent("不能吃：" .. tostring(model))
    vh.notify("这东西不能吃")
    return
  end
  if bagCount() >= bagCapacity() then
    logEvent("包满了（" .. bagCapacity() .. " 份），先去营地吃掉点东西")
    vh.notify("包满了，先去营地吃点东西或把东西放下")
    return
  end
  local grade = logic.grade_for(species, {})
  if cfgGet("quality", "headshot", false) then
    -- 这个 native 的置信度只是 "guide"，没在游戏里核实过，默认关着
    local ok, headshot = pcall(vh.native, "PED::_PED_WAS_KILLED_BY_HEADSHOT", ped)
    if ok and headshot then grade = logic.grade_for(species, { headshot = true }) end
  end
  state.items = logic.add_ingredient(state.items, species, grade)
  save()
  logEvent("收取：" .. species.name .. " " .. logic.stars(grade))
  vh.emit("viceharvest:harvested", { id = species.id, name = species.name, grade = grade })
  vh.notify("获得 " .. species.name .. " " .. logic.stars(grade))
end

-- ---- 手上的道具 -------------------------------------------------------------------------------

-- 候选的手骨名，游戏里的写法各版本可能不同，取第一个能查到的。
local HAND_BONES = { "SKEL_R_HAND", "SKEL_Hand_R", "SKEL_R_Hand", "SKEL_R_FOREARM", "SKEL_L_HAND" }
local held = {}   -- 手上的道具：{ obj = , attached = bool }
local releaseProp   -- 前向声明：holdProp 里要用

-- 手里拿一个道具：挂到手上；挂不上就每帧摆在身前。
local function holdProp(modelName, ms)
  if not modelName then return nil end
  local key = vh.find_model(modelName)
  if not key then
    logEvent("没有这个道具模型：" .. modelName)
    return nil
  end
  local at = vh.native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", me(), { x = 0.2, y = 0.6, z = 0.1 })
  local obj = vh.spawn_object(key, at)
  if not obj then return nil end
  vh.entity_owner(obj, CAMP_OWNER)

  local attached = false
  local bone = attachToBone(obj, HAND_BONES, data.hand_offset)
  if bone then
    attached = true
    logEvent("道具挂到 " .. tostring(bone) .. " 上：" .. modelName)
  else
    logEvent("没找到手骨，道具摆在身前：" .. modelName)
  end

  held[#held + 1] = { obj = obj, attached = attached }
  vh.after(ms, function() releaseProp(obj) end)
  return obj
end

releaseProp = function(obj)
  for i, h in ipairs(held) do
    if h.obj == obj then table.remove(held, i) break end
  end
  if not obj then return end
  pcall(vh.native, "ENTITY::DETACH_ENTITY", obj, true, true)
  vh.delete_entity(obj)
end

-- 挂在手上的道具每帧跟着走；没挂上的摆在身前。
local function updateHeld()
  for _, h in ipairs(held) do
    if not h.attached then
      local at = vh.native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", me(), { x = 0.2, y = 0.6, z = 0.1 })
      vh.native("ENTITY::SET_ENTITY_COORDS", h.obj, at, false, false, false, false, 0.0)
    end
  end
end

-- ---- 营地 -------------------------------------------------------------------------------------

-- 调试用：在玩家面前生成一只动物，方便试流程。
local function spawnAnimal(modelName)
  if not modelName then return end
  local key = vh.find_model(modelName)
  if not key then
    vh.notify("没有这个模型：" .. tostring(modelName))
    return
  end
  local at = vh.native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", me(), { x = 0, y = 3, z = 0 })
  local animal = vh.spawn_ped(key, at, 0)
  if animal then vh.notify("生成了一只 " .. modelName) end
  return animal
end

local function nearCamp()
  if not state.camp then return false end
  return dist(here(), state.camp) <= 6
end

local function buildCamp()
  if state.camp then
    vh.notify("营地已经支着了")
    return
  end
  local at = vh.native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", me(), { x = 0, y = 2, z = 0 })
  local made = {}
  for i, name in ipairs(data.camp_props) do
    local key = vh.find_model(name)
    if key then
      local obj = vh.spawn_object(key, { x = at.x + (i - 1) * 1.2, y = at.y, z = at.z })
      if obj then
        vh.entity_owner(obj, CAMP_OWNER)
        vh.native("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", obj, true, true)
        made[#made + 1] = obj
      end
    end
  end
  if #made == 0 then
    vh.notify("营地道具没生成出来")
    return
  end
  campObjects = made
  state.camp = { x = at.x, y = at.y, z = at.z }
  save()
  logEvent("支起营地")
  vh.notify("支起了营地")
end

local function removeCamp()
  for _, obj in ipairs(campObjects) do vh.delete_entity(obj) end
  campObjects = {}
  state.camp = nil
  save()
  logEvent("拆掉营地")
  vh.notify("拆掉了营地")
end

-- ---- 烹饪与进食 -------------------------------------------------------------------------------

local function cook(index)
  local recipe = data.recipes[index or ui.recipe]
  if not recipe then return end
  local ok, missing = logic.can_cook(recipe, state.items)
  if not ok then
    logEvent("材料不够：" .. tostring(missing))
    vh.notify("材料不够：" .. tostring(missing))
    return
  end
  if not nearCamp() then
    logEvent("没有营地，不能烹饪")
    vh.notify("要先支起营地，并待在营地旁边")
    return
  end
  local used
  state.items, used = logic.consume_for(recipe, state.items)
  save()
  holdProp(data.hold.cook, recipe.seconds * 1000)
  if playAnim(ANIM.cook, true) then animUntil = vh.ticks() + recipe.seconds * 1000 end
  logEvent("开始烹饪：" .. recipe.name)
  vh.notify("开始烹饪：" .. recipe.name)
  vh.after(recipe.seconds * 1000, function()
    stopAnim(ANIM.cook)
    local grade = 3
    for _, it in ipairs(used or {}) do
      local g = it.grade or 1
      if g < grade then grade = g end
    end
    state.dishes[#state.dishes + 1] = { id = recipe.id, name = recipe.name, grade = grade }
    save()
    logEvent("做好了：" .. recipe.name .. " " .. logic.stars(grade))
    vh.emit("viceharvest:cooked", { id = recipe.id, name = recipe.name, grade = grade })
    vh.notify("做好了：" .. recipe.name .. " " .. logic.stars(grade) .. "（到行囊页选中就能吃）")
  end)
end

local function applyBuff(b)
  local m = me()
  if b.stat == "health" then
    local cur = vh.native("ENTITY::GET_ENTITY_HEALTH", m)
    vh.native("ENTITY::SET_ENTITY_HEALTH", m, cur + b.amount, m, true, true)
  elseif b.stat == "stamina" then
    vh.native("PED::_RESTORE_PED_STAMINA", m, b.amount)
  elseif b.stat == "focus" then
    -- 专注：游戏的特殊能力。参数含义还没在 1.0.2.1 上核实过，先记一笔日志。
    local before = vh.native("PLAYER::VI_GET_PLAYER_SPECIAL_ABILITY_AMOUNT", m, 0)
    vh.native("PLAYER::VI_CHARGE_SPECIAL_ABILITY", m, 0, b.amount, true, true)
    logEvent("专注 buff：之前=" .. tostring(before) .. " 充能=" .. tostring(b.amount))
  end
end

local function eat(index)
  local dish = state.dishes[index or ui.dish]
  if not dish then return end
  local recipe = recipeById(dish.id)
  if not recipe then return end
  local buffs = logic.buffs_for(recipe, { { grade = dish.grade or 1 } })
  local parts = {}
  for _, b in ipairs(buffs) do
    applyBuff(b)
    parts[#parts + 1] = b.stat .. "+" .. tostring(b.amount)
  end
  table.remove(state.dishes, index or ui.dish)
  if (index or ui.dish) > #state.dishes then ui.dish = math.max(1, #state.dishes) end
  save()
  holdProp(data.hold.eat[recipe.id], 2600)
  if playAnim(ANIM.eat, false) then animUntil = vh.ticks() + 2600 end
  logEvent("吃下：" .. dish.name .. " " .. logic.stars(dish.grade) .. "（" .. table.concat(parts, "、") .. "）")
  vh.notify("吃下了 " .. dish.name .. " " .. logic.stars(dish.grade))
end

-- ---- 界面 -------------------------------------------------------------------------------------

local function itemsLabel()
  if #state.items == 0 then return "（空）" end
  local parts = {}
  for _, it in ipairs(state.items) do
    parts[#parts + 1] = it.name .. " " .. logic.stars(it.grade) .. " x" .. (it.count or 1)
  end
  return table.concat(parts, "、")
end

local function drawWindow()
  ui.page = vh.ui.list("页面", PAGES, ui.page)
  vh.ui.separator()

  if ui.page == 1 then
    local names = {}
    for i, r in ipairs(data.regions) do names[i] = r.name end
    ui.region = vh.ui.list("动物区域", names, ui.region)
    local r = data.regions[ui.region]
    if r then vh.ui.label(r.note) end
    if vh.ui.button("在地图上标记") then markRegion() end
  elseif ui.page == 2 then
    vh.ui.label("包：" .. bagCount() .. "/" .. bagCapacity() .. " 份　食材：" .. itemsLabel())
    vh.ui.separator()
    if #state.dishes == 0 then
      vh.ui.label("料理：（空）—— 做好后出现在这里")
    else
      local names = {}
      for i, d in ipairs(state.dishes) do names[i] = "吃 " .. d.name .. " " .. logic.stars(d.grade) end
      local picked = vh.ui.list("料理（选中就吃下）", names, 0)
      if picked and picked > 0 then eat(picked) end
    end
  elseif ui.page == 3 then
    local names = {}
    for i, r in ipairs(data.recipes) do
      local need = {}
      for _, n in ipairs(r.need) do need[#need + 1] = n.name or n.id or n.kind end
      names[i] = r.name .. "（" .. table.concat(need, "+") .. "）"
    end
    ui.recipe = vh.ui.list("配方", names, ui.recipe)
    if vh.ui.button("烹饪") then cook() end
  elseif ui.page == 4 then
    vh.ui.label(state.camp and "营地：已支起" or "营地：还没支")
    if not state.camp and vh.ui.button("支起营地") then buildCamp() end
    if state.camp and vh.ui.button("拆掉营地") then removeCamp() end
  elseif ui.page == 5 then
    if #state.sightings == 0 then
      vh.ui.label("还没发现动物（走近一点看看）")
    else
      local p = here()
      for _, s in ipairs(state.sightings) do
        vh.ui.label(s.name .. " x" .. (s.count or 1) .. "  " .. string.format("%.0f 米", dist(p, s)))
      end
    end
    if vh.ui.button("清空发现记录") then
      state.sightings = {}
      save()
      refreshSightingMarkers()
    end
  elseif ui.page == 7 then
    vh.ui.label("设置（存在 config.ini，删掉它就恢复默认）")
    vh.ui.separator()

    local presets = data.hotkey_presets
    local curKey = cfgGet("keys", "window", presets[1])
    local keyPick = 1
    for i, k in ipairs(presets) do if k == curKey then keyPick = i end end
    local chosenKey = vh.ui.list("呼出窗口的快捷键", presets, keyPick)
    if presets[chosenKey] ~= curKey then cfgSet("keys", "window", presets[chosenKey]) end

    local bagOn = cfgGet("bag", "visible", true)
    local newBagOn = vh.ui.checkbox("背着挎包", bagOn)
    if newBagOn ~= bagOn then
      cfgSet("bag", "visible", newBagOn)
      clearBag()
      bagPed = nil
    end
    local caps = { 4, 8, 16, 32 }
    local capNames = { "4 份", "8 份", "16 份", "32 份" }
    local curCap = bagCapacity()
    local capIdx = 2
    for i, c in ipairs(caps) do if c == curCap then capIdx = i end end
    local pickedCap = vh.ui.list("背包容量", capNames, capIdx)
    if caps[pickedCap] ~= curCap then cfgSet("bag", "capacity", tostring(caps[pickedCap])) end

    local radii = { 60, 120, 200 }
    local radiusNames = { "60 米", "120 米", "200 米" }
    local cur = cfgGet("scan", "radius", 120)
    local pick = 1
    for i, r in ipairs(radii) do if r == cur then pick = i end end
    local chosen = vh.ui.list("扫描半径", radiusNames, pick)
    if radii[chosen] ~= cur then cfgSet("scan", "radius", radii[chosen]) end

    local points = cfgGet("map", "animal_points", true)
    local newPoints = vh.ui.checkbox("地图上显示动物点", points)
    if newPoints ~= points then
      cfgSet("map", "animal_points", newPoints)
      refreshSightingMarkers()
    end

    local status = cfgGet("hud", "status", true)
    local newStatus = vh.ui.checkbox("显示左上角状态", status)
    if newStatus ~= status then cfgSet("hud", "status", newStatus) end

    local logFile = cfgGet("log", "file", true)
    local newLogFile = vh.ui.checkbox("写 mod.log", logFile)
    if newLogFile ~= logFile then cfgSet("log", "file", newLogFile) end

    local head = cfgGet("quality", "headshot", false)
    local newHead = vh.ui.checkbox("爆头提高品质（未验证，慎开）", head)
    if newHead ~= head then cfgSet("quality", "headshot", newHead) end

    vh.ui.separator()
    vh.ui.label("版本 " .. tostring(vh.mod.version))
    vh.ui.label("更新：Windows 上运行 ViceHarvest-Setup，或 ViceMenu > Mods > ViceHarvest > 检查新版本")
    if vh.ui.button("恢复默认设置") then
      cfgSet("keys", "window", data.hotkey_presets[1])
      cfgSet("bag", "visible", true)
      cfgSet("bag", "capacity", "8")
      cfgSet("scan", "radius", 120)
      cfgSet("map", "animal_points", true)
      cfgSet("hud", "status", true)
      cfgSet("log", "file", true)
      cfgSet("quality", "headshot", false)
      refreshSightingMarkers()
      vh.notify("已恢复默认")
    end
  elseif ui.page == 8 then
    vh.ui.label("排查用：把这些状态记进日志")
    vh.ui.separator()
    for _, sw in ipairs(diag.switches) do
      local v = cfgGet("diag", sw.key, true)
      local nv = vh.ui.checkbox(sw.label, v)
      if nv ~= v then cfgSet("diag", sw.key, nv) end
    end
    vh.ui.separator()
    vh.ui.label("日志：mods\\scripts\\viceharvest\\mod.log")
  else
    vh.ui.label("最近的记录（同时写在 mod.log 和 ViceHook.log）")
    vh.ui.separator()
    if #logLines == 0 then
      vh.ui.label("（还没有记录）")
    else
      local from = math.max(1, #logLines - 14)
      for i = from, #logLines do vh.ui.label(logLines[i]) end
    end
    if vh.ui.button("清空屏幕上的记录") then logLines = {} end
  end
  vh.ui.separator()
  vh.ui.label("↑↓ 选择 · 回车 确认 · 退格 关闭")
end

local function toggle()
  ui.open = not ui.open
  vh.ui.focus(ui.open and "ViceHarvest 营地" or nil)
end

vh.on_frame(function()
  updateHeld()
  ensureBag()
  updateBag()

  -- 诊断：把拾取/携带/物品交互的状态记进日志
  diag.tick(logEvent)

  -- 动画播放时锁住游戏输入（mod 自己还能读到键）
  if vh.ticks() < animUntil then
    vh.block_input("keyboard")
    vh.block_input("pad")
  end

  -- 呼出窗口的快捷键（默认 Ctrl+Shift+Z，可在设置里换）
  if comboPressed(cfgGet("keys", "window", data.hotkey_presets[1])) then toggle() end

  -- 猎物提示
  if target then
    if not prompt then prompt = vh.hud.prompt("处理猎物（" .. (targetName or "猎物") .. "）") end
  elseif prompt then
    vh.hud.clear(prompt, "prompt")
    prompt = nil
  end
  if prompt and vh.hud.pressed(prompt) then
    vh.hud.clear(prompt, "prompt")
    prompt = nil
    harvest()
  end

  -- 窗口
  if ui.open then
    local open = vh.ui.window("ViceHarvest 营地", 0.06, 0.12, 0.30, drawWindow)
    if not open then
      ui.open = false
      vh.ui.focus(nil)
    end
  end

  -- 左上角一行状态
  local y = 0.03
  if not cfgGet("hud", "status", true) then return end
  if state.region then
    vh.draw.text("目标：" .. tostring(regionName()), 0.02, y, 0.028, 0xFFFFFFFF)
    y = y + 0.035
  end
  -- 最近的、见过的动物
  if #state.sightings > 0 then
    local p = here()
    local best, bestD
    for _, s in ipairs(state.sightings) do
      local d = dist(p, s)
      if not bestD or d < bestD then best, bestD = s, d end
    end
    if best then
      vh.draw.text("附近见过：" .. best.name .. " " .. string.format("%.0f 米", bestD),
                   0.02, y, 0.028, 0xFFB46AFF)
      y = y + 0.035
    end
  end
  if state.camp then
    vh.draw.text("营地已支起（" .. tostring(#state.items) .. " 份食材）", 0.02, y, 0.028, 0x9AE8C0FF)
  end
end)

vh.every(300, scanForCarcass)
vh.every(2000, scanForAnimals)


-- 装了 ViceMenu 的话，菜单里也有一个入口
if vh.has("page") then
  local page = vh.page("ViceHarvest")
  page:action("打开营地窗口", toggle)
  page:info("快捷键默认 Ctrl+Shift+Z（可在设置里改）")
end

vh.on_unload(function()
  if prompt then vh.hud.clear(prompt, "prompt") end
  for _, id in ipairs(sightingMarkers) do vh.marker_remove(id) end
  sightingMarkers = {}
  for _, h in ipairs(held) do releaseProp(h.obj) end
  held = {}
  for _, obj in ipairs(campObjects) do vh.delete_entity(obj) end
  campObjects = {}
  clearBag()
end)

-- 给别的 mod（和离线测试）用的入口。
vh.exports.state = function() return state end
vh.exports.harvest = harvest
vh.exports.buildCamp = buildCamp
vh.exports.removeCamp = removeCamp
vh.exports.cook = cook
vh.exports.eat = eat
vh.exports.markRegion = markRegion

-- 调试用的事件接口：控制台或其他 mod 发 "viceharvest.dev" 就能触发动作。
-- { cmd = "mark" | "camp" | "cook" | "eat" | "harvest" | "spawn", index = n, model = "模型名" }
vh.on("viceharvest.dev", function(_, v)
  if type(v) ~= "table" then return end
  local cmd = v.cmd
  if cmd == "mark" then markRegion(v.index)
  elseif cmd == "camp" then buildCamp()
  elseif cmd == "cook" then cook(v.index)
  elseif cmd == "eat" then eat(v.index)
  elseif cmd == "harvest" then harvest()
  elseif cmd == "spawn" then spawnAnimal(v.model)
  end
end)
