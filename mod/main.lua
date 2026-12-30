-- ViceHarvest：GTA VI 打猎 → 烹饪 → 进食。
-- 基于 ViceHook 的 Lua mod（需要 ViceHook.dll + ViceLua.asi，或装了 ViceMenu）。
-- 数据在 data.lua，规则在 logic.lua，排查在 diag.lua，这里做粘合。

local data = require("data")
local logic = require("logic")
local diag = require("diag")

local STORE_KEY = "viceharvest"
local CAMP_OWNER = "ViceHarvest"

local state = vh.store.get(STORE_KEY) or {}
state.items = state.items or {}      -- （旧）食材清单，现在动物不进包，留着以后用
state.bag_stations = state.bag_stations or {} -- 包里的灶具（"grill" / "pot"）
state.region = state.region or nil   -- 记住上次选的动物区域
state.camp = state.camp or nil       -- 营地位置
state.stations = state.stations or {} -- 摆好的灶台（{ id, x, y, z }）
state.sightings = state.sightings or {} -- 见过的活物
state.bag = state.bag or { x = 0.0, y = 0.0, z = 0.0, stowed = false } -- 挎包这个实物

local ui = { open = false, page = 1, region = 1, station = 1, stationInBag = 1, animal = 1 }
local PAGES = { "动物区域", "行囊", "灶台", "营地", "发现", "日志", "设置", "诊断", "动物", "关于" }

local processed = {}    -- 已经处理过的尸体
local target = nil      -- 面前那具可以扛的尸体
local targetSpecies = nil
local targetName = nil
local prompt = nil      -- 当前提示 { id, label }
local marker = nil      -- 地图路标（运行时）
local campObjects = {}  -- 营地道具
local stationObjects = {} -- 灶台实体：{ obj = , def = , x, y, z }
local foods = {}        -- 做好的菜（实体）：{ obj = , def = , name, grade, buffs }
local bagPed = nil
local animUntil = 0     -- 动画播放期间锁输入
local carried = nil     -- 扛在背上的尸体：{ ped = , species = , grade = }
local sightingMarkers = {}   -- 地图上那些动物点的标记 id
local refreshSightingMarkers   -- 前向声明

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

-- ---- 日志 -------------------------------------------------------------------------------------

local LOG_MAX = 80
local logLines = {}

local function logEvent(text)
  local line = os.date("%H:%M:%S") .. "  " .. tostring(text)
  logLines[#logLines + 1] = line
  if #logLines > LOG_MAX then table.remove(logLines, 1) end
  vh.log(text)
  if cfgGet("log", "file", true) and vh.has("log_file") then vh.log_file(text) end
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

-- ---- 小工具 -----------------------------------------------------------------------------------

local function save() vh.store.set(STORE_KEY, state) end

local function me() return vh.native("PLAYER::PLAYER_PED_ID") end

local function here() return vh.native("ENTITY::GET_ENTITY_COORDS", me(), true) end

local function dist(a, b)
  if not a or not b then return math.huge end
  local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
  return math.sqrt(dx * dx + dy * dy + dz * dz)
end

-- 玩家前方 d 米处
local function inFront(d)
  return vh.native("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", me(), { x = 0.0, y = d or 2.0, z = 0.0 })
end

-- ---- 动画 -------------------------------------------------------------------------------------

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
  if not anim then return false end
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
    vh.after(100, function() tryPlay(anim, loop, attempts - 1) end)
  else
    logEvent("动画没播成：" .. tostring(why))
  end
  return false
end

local function playAnim(anim, loop)
  return tryPlay(anim, loop == true, 20)
end

local function stopAnim(anim)
  if anim then vh.anim.stop(me(), anim[1], anim[2]) end
  animUntil = 0
end

-- ---- 骨骼与挂载 -------------------------------------------------------------------------------

local HAND_BONES = { "SKEL_R_HAND", "SKEL_Hand_R", "SKEL_R_Hand", "SKEL_R_FOREARM", "SKEL_L_HAND" }

-- 找一根骨头：候选名里第一个查得到的
local function boneIndex(bones)
  for _, name in ipairs(bones) do
    local idx = vh.native("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", me(), vh.joaat(name))
    if idx and idx > 0 then return idx, name end
  end
  return nil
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

-- ---- 挎包（一个实物） -------------------------------------------------------------------------
-- 包是真的道具：平时背在身上，可以放进车的后备箱（跟着车走），也可以丢在原地。
-- 食材就装在这个包里：包不在身边，收不了也烤不了。

local bagEntity = nil      -- 包这个道具
local bagVehicle = nil     -- 装在哪辆车里
local bagPed = nil         -- 挂在哪个角色身上

-- 包能装几个灶具
local function bagCapacity()
  local n = tonumber(cfgGet("bag", "capacity", "1")) or 1
  return n
end

local function bagVisible()
  return cfgGet("bag", "visible", true)
end

-- 包里装了多少件东西（灶具 + 还没吃的菜）
local function bagCount()
  return #(state.bag_stations or {}) + #foods
end

local function bagCarried()
  return bagEntity ~= nil and bagVehicle == nil and bagPed == me()
end

-- 包现在在世界里的位置
local function bagPos()
  if bagEntity then
    local p = vh.native("ENTITY::GET_ENTITY_COORDS", bagEntity, true)
    if p then return p end
  end
  return state.bag
end

-- 包在身边吗（背着，或者就在附近）
local function bagNear(radius)
  if bagCarried() then return true end
  return dist(here(), bagPos()) <= (radius or 3)
end

-- 包在哪儿（给界面用）
local function bagWhere()
  if bagCarried() then return "背着" end
  if bagVehicle then return "在车的后备箱里" end
  if bagEntity then return "在地上" end
  return "没有"
end

local function clearBag()
  if bagEntity then
    pcall(vh.native, "ENTITY::DETACH_ENTITY", bagEntity, true, true)
    vh.delete_entity(bagEntity)
  end
  bagEntity = nil
  bagVehicle = nil
  bagPed = nil
end

-- 车尾（包放进后备箱的位置）：车坐标往后一点
local function vehicleRear(veh)
  local p = vh.native("ENTITY::GET_ENTITY_COORDS", veh, true)
  local h = vh.native("ENTITY::GET_ENTITY_HEADING", veh) or 0.0
  return { x = p.x - math.sin(h) * 1.4, y = p.y - math.cos(h) * 1.4, z = p.z }
end

-- 手边的车：先看开的哪辆，再看最近的
local function nearestVehicle()
  local v = vh.native("PED::GET_VEHICLE_PED_IS_USING", me(), false)
  if v then return v end
  local list = vh.nearby("vehicle", here(), 4)
  if list and list[1] then return list[1] end
  return nil
end

-- 把包放进车的后备箱
local function stowBag()
  local veh = nearestVehicle()
  if not veh then
    vh.notify("附近没有车")
    return
  end
  if not bagEntity then ensureBag() end
  if not bagEntity then return end
  pcall(vh.native, "ENTITY::DETACH_ENTITY", bagEntity, true, true)
  bagVehicle = veh
  bagPed = nil
  local p = vehicleRear(veh)
  state.bag.stowed = true
  state.bag.x, state.bag.y, state.bag.z = p.x, p.y, p.z
  save()
  logEvent("把包放进后备箱")
  vh.notify("把包放进后备箱了")
end

-- 从后备箱把包拿回来
local function takeBag()
  if not bagEntity then return end
  pcall(vh.native, "ENTITY::DETACH_ENTITY", bagEntity, true, true)
  bagVehicle = nil
  bagPed = me()
  attachToBone(bagEntity, data.bag.bones, data.bag.offset)
  state.bag.stowed = false
  save()
  logEvent("从后备箱拿出包")
  vh.notify("把包拿回来了")
end

-- 生成包（第一次需要时），并按状态放在身上/车里/地上
local function ensureBag()
  if not bagVisible() then
    if bagEntity then clearBag() end
    return
  end
  if bagEntity then return end
  local key = vh.find_model(data.bag.model) or vh.find_model(data.bag.alt_model)
  if not key then
    logEvent("没有背包模型：" .. data.bag.model)
    return
  end
  local at = { x = state.bag.x or 0.0, y = state.bag.y or 0.0, z = state.bag.z or 0.0 }
  if at.x == 0.0 and at.y == 0.0 and at.z == 0.0 then at = inFront(-0.15) end
  local obj = vh.spawn_object(key, at)
  if not obj then return end
  vh.entity_owner(obj, CAMP_OWNER)
  bagEntity = obj
  if state.bag.stowed then
    bagVehicle = nil   -- 车没了就落在原地
  else
    bagPed = me()
    local bone = attachToBone(obj, data.bag.bones, data.bag.offset)
    if bone then
      logEvent("挎包挂到 " .. bone .. " 上：" .. data.bag.model)
    else
      logEvent("没找到背骨，挎包摆在身后")
    end
  end
end

-- 每帧：包跟着车走，或者跟着人走
local function updateBag()
  if not bagEntity then return end
  if bagVehicle then
    local p = vehicleRear(bagVehicle)
    vh.native("ENTITY::SET_ENTITY_COORDS", bagEntity, p, false, false, false, false, 0.0)
    state.bag.x, state.bag.y, state.bag.z = p.x, p.y, p.z
  elseif bagPed ~= me() then
    -- 角色换了（重生/换主角）：重新挂上
    bagPed = me()
    attachToBone(bagEntity, data.bag.bones, data.bag.offset)
  end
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

-- 大型动物：扛在背上，搬到加工点
local function isBig(species)
  return (species and species.size or 1) >= (tonumber(cfgGet("carry", "big_size", "2")) or 2)
end

local function shoulderCarcass(ped, species, grade)
  local bone = attachToBone(ped, data.bag.bones, data.carcass_offset)
  carried = { ped = ped, species = species, grade = grade, name = species.name, bone = bone }
  processed[ped] = true
  target = nil
  logEvent("扛起了" .. species.name .. (bone and ("（" .. bone .. "）") or ""))
  vh.notify("扛起了" .. species.name .. "，搬到灶台边")
end

-- 放下：尸体留在原地
local function dropCarcass()
  if not carried then return end
  pcall(vh.native, "ENTITY::DETACH_ENTITY", carried.ped, true, true)
  logEvent("放下了" .. carried.name)
  carried = nil
end

-- ---- 猎物 -------------------------------------------------------------------------------------

local function scanForCarcass()
  local p = here()
  local list = vh.nearby("ped", p, 12)
  if not list then return end
  local best, bestD
  for _, ped in ipairs(list) do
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
  targetSpecies = nil
  if target then
    local model = vh.model_name(vh.model_key(target))
    local species = logic.species_for(data, model)
    targetSpecies = species
    targetName = species and species.name or "猎物"
  end
end

-- 处理一具尸体：只有"原生拿不动的大动物"才由我们扛；小动物交给游戏自己的拾取。
local function harvest()
  local ped = target
  if not ped then return end
  local model = vh.model_name(vh.model_key(ped))
  local species = logic.species_for(data, model)
  if not species then
    processed[ped] = true
    target = nil
    logEvent("不认识这个动物：" .. tostring(model))
    return
  end
  if not isBig(species) then
    -- 小动物：游戏原生就能拾取，我们不插手（免得和游戏的提示打架）
    processed[ped] = true
    target = nil
    logEvent("小动物交给游戏原生拾取：" .. species.name)
    return
  end
  local grade = logic.grade_for(species, {})
  if cfgGet("quality", "headshot", false) then
    -- 这个 native 的置信度只是 "guide"，没在游戏里核实过，默认关着
    local ok, headshot = pcall(vh.native, "PED::_PED_WAS_KILLED_BY_HEADSHOT", ped)
    if ok and headshot then grade = logic.grade_for(species, { headshot = true }) end
  end
  -- 大型：扛到身上，搬到加工点
  shoulderCarcass(ped, species, grade)
  vh.emit("viceharvest:shouldered", { id = species.id, name = species.name, grade = grade })
end

-- ---- 灶台（烧烤架 / 锅） -----------------------------------------------------------------------

local function stationDef(id)
  for _, s in ipairs(data.stations) do if s.id == id then return s end end
  return nil
end

local function placeStation(index)
  local def = data.stations[index or ui.station]
  if not def then return end
  local key = vh.find_model(def.model) or (def.alt_model and vh.find_model(def.alt_model))
  if not key then
    logEvent("没有灶台模型：" .. def.model)
    vh.notify("没有这个模型：" .. def.model)
    return
  end
  local at = inFront(2.0)
  local obj = vh.spawn_object(key, at)
  if not obj then
    logEvent("灶台没生成出来：" .. def.model)
    vh.notify("灶台没生成出来")
    return
  end
  vh.entity_owner(obj, CAMP_OWNER)
  vh.native("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", obj, true, true)
  stationObjects[#stationObjects + 1] = { obj = obj, def = def, x = at.x, y = at.y, z = at.z }
  state.stations[#state.stations + 1] = { id = def.id, x = at.x, y = at.y, z = at.z }
  save()
  logEvent("摆好了" .. def.name)
  vh.notify("摆好了" .. def.name)
end

-- 重进游戏后把保存过的灶台再摆出来
local function ensureStations()
  if #stationObjects > 0 then return end
  for _, s in ipairs(state.stations or {}) do
    local def = stationDef(s.id)
    if def then
      local key = vh.find_model(def.model) or (def.alt_model and vh.find_model(def.alt_model))
      if key then
        local obj = vh.spawn_object(key, { x = s.x, y = s.y, z = s.z })
        if obj then
          vh.entity_owner(obj, CAMP_OWNER)
          stationObjects[#stationObjects + 1] = { obj = obj, def = def, x = s.x, y = s.y, z = s.z }
        end
      end
    end
  end
end

-- 把一个灶具收进包（从世界里收起来）
local function packStation(station)
  if #state.bag_stations >= bagCapacity() then
    logEvent("包满了，装不下")
    vh.notify("包满了，装不下更多灶具")
    return
  end
  for i, st in ipairs(stationObjects) do
    if st == station then
      vh.delete_entity(st.obj)
      table.remove(stationObjects, i)
      break
    end
  end
  for i, s2 in ipairs(state.stations) do
    if s2.id == station.def.id and math.abs(s2.x - station.x) < 0.6 and math.abs(s2.y - station.y) < 0.6 then
      table.remove(state.stations, i)
      break
    end
  end
  state.bag_stations[#state.bag_stations + 1] = station.def.id
  save()
  logEvent("收起" .. station.def.name)
  vh.notify("把" .. station.def.name .. "收进包里了")
end

-- 从包里把灶具拿出来，在面前支起
local function unpackStation(index)
  local id = state.bag_stations[index or ui.stationInBag]
  if not id then return end
  local def = stationDef(id)
  if not def then return end
  local key = vh.find_model(def.model) or (def.alt_model and vh.find_model(def.alt_model))
  if not key then
    vh.notify("没有这个模型：" .. def.model)
    return
  end
  local at = inFront(2.0)
  local obj = vh.spawn_object(key, at)
  if not obj then
    vh.notify("支不起来")
    return
  end
  vh.entity_owner(obj, CAMP_OWNER)
  vh.native("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", obj, true, true)
  stationObjects[#stationObjects + 1] = { obj = obj, def = def, x = at.x, y = at.y, z = at.z }
  state.stations[#state.stations + 1] = { id = def.id, x = at.x, y = at.y, z = at.z }
  table.remove(state.bag_stations, index or ui.stationInBag)
  save()
  logEvent("支起了" .. def.name)
  vh.notify("支起了" .. def.name)
end

local function nearestStation(radius)
  local p = here()
  local best, bestD
  for _, st in ipairs(stationObjects) do
    local d = dist(p, { x = st.x, y = st.y, z = st.z })
    if d <= radius and (not bestD or d < bestD) then best, bestD = st, d end
  end
  return best, bestD
end

-- ---- 手上的道具 -------------------------------------------------------------------------------

local held = {}   -- 手上的道具：{ obj = , attached = bool }
local releaseProp   -- 前向声明：holdProp 里要用

releaseProp = function(obj)
  for i, h in ipairs(held) do
    if h.obj == obj then table.remove(held, i) break end
  end
  if not obj then return end
  pcall(vh.native, "ENTITY::DETACH_ENTITY", obj, true, true)
  vh.delete_entity(obj)
end

-- 手里拿一个道具：挂到手上；挂不上就每帧摆在身前
local function holdProp(modelName, ms)
  if not modelName then return nil end
  local key = vh.find_model(modelName)
  if not key then
    logEvent("没有这个道具模型：" .. modelName)
    return nil
  end
  local obj = vh.spawn_object(key, inFront(0.6))
  if not obj then return nil end
  vh.entity_owner(obj, CAMP_OWNER)
  local bone = attachToBone(obj, HAND_BONES, data.hand_offset)
  if bone then
    held[#held + 1] = { obj = obj, attached = true }
    logEvent("道具挂到 " .. tostring(bone) .. " 上：" .. modelName)
  else
    held[#held + 1] = { obj = obj, attached = false }
    logEvent("没找到手骨，道具摆在身前：" .. modelName)
  end
  vh.after(ms, function() releaseProp(obj) end)
  return obj
end

-- 挂在手上的道具每帧跟着走；没挂上的摆在身前
local function updateHeld()
  for _, h in ipairs(held) do
    if not h.attached then
      vh.native("ENTITY::SET_ENTITY_COORDS", h.obj, inFront(0.6), false, false, false, false, 0.0)
    end
  end
end

-- ---- 营地 -------------------------------------------------------------------------------------

local function buildCamp()
  if state.camp then
    vh.notify("营地已经支着了")
    return
  end
  local at = inFront(2.0)
  local made = 0
  for i, name in ipairs(data.camp_props) do
    local key = vh.find_model(name)
    if key then
      local obj = vh.spawn_object(key, { x = at.x + (i - 1) * 1.2, y = at.y, z = at.z })
      if obj then
        vh.entity_owner(obj, CAMP_OWNER)
        vh.native("OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY", obj, true, true)
        campObjects[#campObjects + 1] = obj
        made = made + 1
      end
    end
  end
  if made == 0 then
    vh.notify("营地道具没生成出来")
    return
  end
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

-- 包里品质最高的那份食材
local function bestIngredient()
  local best
  for _, it in ipairs(state.items or {}) do
    if (it.count or 0) > 0 and (not best or (it.grade or 1) > (best.grade or 1)) then best = it end
  end
  return best
end

-- 在灶台边烹饪：用的是扛在身上的那具尸体（动物不进包）
local function cookAt(station)
  local def = station.def
  if not carried then
    logEvent("没有可烤的东西")
    vh.notify("没有肉：去扛一只大型动物（小动物走游戏原生拾取）")
    return
  end
  local sp, grade = carried.species, carried.grade
  -- 尸体用掉了
  pcall(vh.native, "ENTITY::DETACH_ENTITY", carried.ped, true, true)
  vh.delete_entity(carried.ped)
  carried = nil
  holdProp(def.utensil, def.seconds * 1000)
  if playAnim(def.anim, true) then animUntil = vh.ticks() + def.seconds * 1000 end
  local name = def.verb .. sp.name
  logEvent("开始烹饪：" .. name)
  vh.notify("开始烹饪：" .. name)
  vh.after(def.seconds * 1000, function()
    stopAnim(def.anim)
    local key = vh.find_model(def.food_model)
    local obj = key and vh.spawn_object(key, { x = station.x, y = station.y, z = station.z }) or nil
    if obj then vh.entity_owner(obj, CAMP_OWNER) end
    foods[#foods + 1] = {
      obj = obj, def = def, name = name, grade = grade,
      buffs = def.buffs, x = station.x, y = station.y, z = station.z,
    }
    logEvent("做好了：" .. name .. " " .. logic.stars(grade))
    vh.notify("做好了：" .. name .. " " .. logic.stars(grade) .. "（靠近它按 E 吃）")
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

-- 吃：把做好的菜拿起来，播进食动画，给 buff
local function eatFood(food)
  local buffs = logic.buffs_for(food.buffs, { { grade = food.grade or 1 } })
  local parts = {}
  for _, b in ipairs(buffs) do
    applyBuff(b)
    parts[#parts + 1] = b.stat .. "+" .. tostring(b.amount)
  end
  -- 菜拿在手上（本来就是那个道具）
  if food.obj then
    local bone = attachToBone(food.obj, HAND_BONES, data.hand_offset)
    if bone then logEvent("菜拿在手上：" .. bone) end
  end
  if playAnim(food.def.eat_anim, false) then animUntil = vh.ticks() + 2600 end
  for i, f in ipairs(foods) do
    if f == food then table.remove(foods, i) break end
  end
  logEvent("吃下：" .. food.name .. " " .. logic.stars(food.grade) .. "（" .. table.concat(parts, "、") .. "）")
  vh.notify("吃下了 " .. food.name .. " " .. logic.stars(food.grade))
  vh.after(2600, function()
    if food.obj then
      pcall(vh.native, "ENTITY::DETACH_ENTITY", food.obj, true, true)
      vh.delete_entity(food.obj)
    end
  end)
end

-- 最近的做好的菜
local function nearestFood(radius)
  local p = here()
  local best, bestD
  for _, f in ipairs(foods) do
    local d = dist(p, { x = f.x, y = f.y, z = f.z })
    if d <= radius and (not bestD or d < bestD) then best, bestD = f, d end
  end
  return best, bestD
end

-- ---- 生成动物（菜单里点一下出来） --------------------------------------------------------------

local function spawnAnimal(modelName)
  if not modelName then return nil end
  local key = vh.find_model(modelName)
  if not key then
    logEvent("没有这个动物模型：" .. modelName)
    vh.notify("没有这个模型：" .. modelName)
    return nil
  end
  local animal = vh.spawn_ped(key, inFront(3.0), 0)
  if animal then
    logEvent("生成了一只 " .. modelName)
    vh.notify("生成了一只 " .. modelName)
  end
  return animal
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
    if r then
      vh.ui.label("可能遇到：" .. r.note)
      vh.ui.label("标记后在地图上放一个蓝色路标，自己开车过去")
    end
    if vh.ui.button("在地图上标记") then markRegion() end
  elseif ui.page == 2 then
    vh.ui.label("包（" .. bagWhere() .. "）：" .. bagCount() .. "/" .. bagCapacity() .. " 件")
    if #state.bag_stations == 0 then
      vh.ui.label("包里：空（灶具在「灶台」页摆出来、靠近按 E 收起）")
    else
      local parts = {}
      for _, id in ipairs(state.bag_stations) do
        local d = stationDef(id)
        parts[#parts + 1] = d and d.name or id
      end
      vh.ui.label("包里的灶具：" .. table.concat(parts, "、"))
    end
    vh.ui.separator()
    if #foods == 0 then
      vh.ui.label("灶台旁没有做好的菜")
    else
      local names = {}
      for i, f in ipairs(foods) do names[i] = f.name .. " " .. logic.stars(f.grade) end
      vh.ui.list("灶台旁的菜（到跟前按 E 吃）", names, 1)
    end
  elseif ui.page == 3 then
    local names = {}
    for i, s in ipairs(data.stations) do names[i] = s.name end
    ui.station = vh.ui.list("灶台（摆出来 / 收进包）", names, ui.station)
    local s = data.stations[ui.station]
    if s then
      vh.ui.label("摆好后：扛着大型猎物走到它旁边按 E 就" .. s.verb)
      vh.ui.label("空手走到它旁边按 E 就把它收进包里带走")
    end
    if vh.ui.button("在面前摆一个") then placeStation(ui.station) end
    vh.ui.label("已摆 " .. tostring(#state.stations) .. " 个，包里 " .. tostring(#state.bag_stations) .. " 个")
    if #state.bag_stations > 0 then
      local bagNames = {}
      for i, id in ipairs(state.bag_stations) do
        local d = stationDef(id)
        bagNames[i] = d and d.name or id
      end
      ui.stationInBag = vh.ui.list("包里的灶具（回车支起）", bagNames, 0)
      if ui.stationInBag and ui.stationInBag > 0 then
        unpackStation(ui.stationInBag)
        ui.stationInBag = 1
      end
    end
  elseif ui.page == 4 then
    vh.ui.label("营地=火堆+露营炉+柴堆，摆着好看（做菜用「灶台」页的灶具）")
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
    end
  elseif ui.page == 6 then
    vh.ui.label("最近的记录（同时写在 mod.log 和 ViceHook.log）")
    vh.ui.separator()
    if #logLines == 0 then
      vh.ui.label("（还没有记录）")
    else
      local from = math.max(1, #logLines - 14)
      for i = from, #logLines do vh.ui.label(logLines[i]) end
    end
    if vh.ui.button("清空屏幕上的记录") then logLines = {} end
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
    if newPoints ~= points then cfgSet("map", "animal_points", newPoints) end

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
  elseif ui.page == 9 then
    local names = {}
    for i, a in ipairs(data.spawnable) do names[i] = a.name end
    ui.animal = vh.ui.list("动物（选中按回车就在面前生成一只）", names, ui.animal)
    local a = data.spawnable[ui.animal]
    if a then vh.ui.label(a.model) end
  else
    vh.ui.label("ViceHarvest 营地  v" .. tostring(vh.mod.version))
    vh.ui.separator()
    vh.ui.label("GTA VI 的打猎 · 烹饪 · 进食，基于 ViceHook 的 Lua mod。")
    vh.ui.label("不需要 ViceMenu，也不需要 VISE。")
    vh.ui.separator()
    vh.ui.label("怎么玩：")
    vh.ui.label("· 打大型动物 → 走近按 E 扛起 → 走到灶台旁按 E 烤/煮")
    vh.ui.label("· 灶台旁做好的菜 → 走近按 E 吃")
    vh.ui.label("· 小动物走游戏自己的拾取")
    vh.ui.separator()
    vh.ui.label("快捷键：Ctrl+Shift+Z 开/关窗口（设置里可改）")
    vh.ui.label("          E（手柄 A）交互；↑↓ 选择；回车确认；退格关闭")
    vh.ui.separator()
    vh.ui.label("仓库：github.com/mpegavi/ViceHarvest")
    vh.ui.label("许可：GPL-3.0-or-later")
    vh.ui.label("致谢：ViceHook（Lua API 与测试工具）、m0-mod-menu（动画参数）")
    vh.ui.label("更新：Windows 上运行 ViceHarvest-Setup，或 ViceMenu > Mods > ViceHarvest")
  end
  vh.ui.separator()
  vh.ui.label("↑↓ 选择 · 回车 确认 · 退格 关闭")
end

local function toggle()
  ui.open = not ui.open
  vh.ui.focus(ui.open and "ViceHarvest 营地" or nil)
end

-- ---- 地图上的动物点 ---------------------------------------------------------------------------

-- 扫一圈周围的活物，按"物种"记下见过的地方：地图上每个物种一个点，不是每只动物一个点。
local SIGHT_CELL = 40      -- 多近算同一只（米）

local function scanForAnimals()
  local p = here()
  local list = vh.nearby("ped", p, cfgGet("scan", "radius", 120))
  if not list then return end
  local changed = false
  for _, ped in ipairs(list) do
    if not vh.native("ENTITY::IS_ENTITY_DEAD", ped) and vh.native("ENTITY::GET_IS_ANIMAL", ped) then
      local model = vh.model_name(vh.model_key(ped))
      local species = logic.species_for(data, model)
      if species then
        local at = vh.native("ENTITY::GET_ENTITY_COORDS", ped, true)
        local cell = math.floor(at.x / SIGHT_CELL) .. "," .. math.floor(at.y / SIGHT_CELL)
        local rec
        for _, s in ipairs(state.sightings) do
          if s.id == species.id then rec = s break end
        end
        if not rec then
          rec = { id = species.id, name = species.name, cells = {}, x = at.x, y = at.y, z = at.z, at = os.time() }
          state.sightings[#state.sightings + 1] = rec
          logEvent("发现：" .. species.name)
        end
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

-- ---- 每帧 -------------------------------------------------------------------------------------

vh.on_frame(function()
  updateHeld()
  ensureBag()
  updateBag()
  ensureStations()

  -- 诊断：把拾取/携带/物品交互的状态记进日志
  diag.tick(logEvent)

  -- 呼出窗口的快捷键（默认 Ctrl+Shift+Z，可在设置里换）
  if comboPressed(cfgGet("keys", "window", data.hotkey_presets[1])) then toggle() end

  -- 提示：优先显示最近的菜，其次是灶台，最后是猎物
  local food = nearestFood(2.0)
  local station = nearestStation(2.5)
  local label
  local action
  if food then
    label = "吃 " .. food.name
    action = "eat"
  elseif carried then
    if station then
      label = station.def.verb .. carried.name
      action = "cook"
    else
      label = "放下" .. carried.name
      action = "drop"
    end
  elseif station then
    label = "收起" .. station.def.name
    action = "pack"
  elseif #state.bag_stations > 0 then
    local def = stationDef(state.bag_stations[1])
    label = "支起" .. (def and def.name or "灶具")
    action = "unpack"
  elseif bagVehicle and bagNear(5) then
    label = "从后备箱拿包"
    action = "bagtake"
  elseif bagCarried() and nearestVehicle() then
    label = "把包放进后备箱"
    action = "bagstow"
  elseif target and targetSpecies and isBig(targetSpecies) then
    label = "扛起" .. (targetName or "猎物")
    action = "harvest"
  end
  if label then
    if not prompt or prompt.label ~= label then
      if prompt then vh.hud.clear(prompt.id, "prompt") end
      local id = vh.hud.prompt(label)
      prompt = { id = id, label = label }
    end
    if prompt and vh.hud.pressed(prompt.id) then
      local p = prompt
      prompt = nil
      vh.hud.clear(p.id, "prompt")
      if action == "eat" then
        eatFood(food)
      elseif action == "cook" then
        cookAt(station)
      elseif action == "drop" then
        dropCarcass()
      elseif action == "pack" then
        packStation(station)
      elseif action == "unpack" then
        unpackStation(1)
      elseif action == "bagtake" then
        takeBag()
      elseif action == "bagstow" then
        stowBag()
      elseif action == "harvest" then
        harvest()
      end
    end
  elseif prompt then
    vh.hud.clear(prompt.id, "prompt")
    prompt = nil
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
    local name
    for _, r in ipairs(data.regions) do if r.id == state.region then name = r.name end end
    vh.draw.text("目标：" .. tostring(name), 0.02, y, 0.028, 0xFFFFFFFF)
    y = y + 0.035
  end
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
  vh.draw.text("包 " .. bagCount() .. "/" .. bagCapacity() .. " 份", 0.02, y, 0.028, 0x9AE8C0FF)
end)

vh.every(300, scanForCarcass)
vh.every(2000, scanForAnimals)

-- 暂停菜单里加一行（游戏自己的菜单里进得来）
if vh.has("pause") and vh.pause and vh.pause.row_add then
  local id, why = vh.pause.row_add("ViceHarvest 行囊", "打猎、烹饪、进食。",
                                  function() toggle() end)
  if not id then vh.log("暂停菜单没加上行：" .. tostring(why)) end
end

-- 装了 ViceMenu 的话，菜单里也有一个入口
if vh.has("page") then
  local page = vh.page("ViceHarvest")
  page:action("打开营地窗口", toggle)
  page:info("快捷键默认 Ctrl+Shift+Z（可在设置里改）")
end

-- 调试用的事件接口：控制台或其他 mod 发 "viceharvest.dev" 就能触发动作。
-- { cmd = "mark" | "station" | "pack" | "unpack" | "camp" | "cook" | "eat" | "harvest" | "drop" | "spawn", index = n, model = "模型名" }
vh.on("viceharvest.dev", function(_, v)
  if type(v) ~= "table" then return end
  local cmd = v.cmd
  if cmd == "mark" then markRegion(v.index)
  elseif cmd == "station" then placeStation(v.index)
  elseif cmd == "camp" then buildCamp()
  elseif cmd == "pack" then
    local st = nearestStation(6)
    if st then packStation(st) else vh.notify("附近没有灶台") end
  elseif cmd == "unpack" then unpackStation(v.index or 1)
  elseif cmd == "drop" then dropCarcass()
  elseif cmd == "bagstow" then stowBag()
  elseif cmd == "bagon" then takeBag()
  elseif cmd == "uncamp" then removeCamp()
  elseif cmd == "cook" then
    local st = nearestStation(6)
    if st then cookAt(st) else vh.notify("附近没有灶台") end
  elseif cmd == "eat" then
    local f = nearestFood(6)
    if f then eatFood(f) else vh.notify("附近没有做好的菜") end
  elseif cmd == "harvest" then harvest()
  elseif cmd == "spawn" then spawnAnimal(v.model)
  end
end)

vh.on_unload(function()
  if prompt then vh.hud.clear(prompt.id, "prompt") end
  for _, id in ipairs(sightingMarkers) do vh.marker_remove(id) end
  sightingMarkers = {}
  for _, obj in ipairs(campObjects) do vh.delete_entity(obj) end
  campObjects = {}
  for _, st in ipairs(stationObjects) do vh.delete_entity(st.obj) end
  stationObjects = {}
  for _, f in ipairs(foods) do if f.obj then vh.delete_entity(f.obj) end end
  foods = {}
  if carried then
    pcall(vh.native, "ENTITY::DETACH_ENTITY", carried.ped, true, true)
    carried = nil
  end
  clearBag()
end)
