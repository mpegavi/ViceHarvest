-- 排查用：把游戏里跟「拾取 / 携带 / 物品交互」有关的状态记到日志里。
-- 只在设置页把对应开关打开时才记录（默认都开，方便第一次测试）。
-- 记的都是"变化"，不会刷屏。

local diag = {}

local last = {
  wardrobe = nil,      -- 上一次背包里的物品 key（set）
  objects = {},        -- 附近见过的物体
  carcass = {},        -- 附近见过的死动物
  interaction = nil,   -- 上一次的物品交互状态
  carrying = nil,      -- 上一次"玩家是否在拿着东西"
  next = { bag = 0, objects = 0, carcass = 0, interaction = 0, carrying = 0 },
}

local function hex(n)
  if type(n) ~= "number" then return tostring(n) end
  return string.format("0x%X", n % 4294967296)
end

local function now()
  return vh.ticks()
end

local function on(key)
  local c = last.next[key]
  if c == 0 then
    last.next[key] = now() + 1000
    return false
  end
  if now() >= c then
    last.next[key] = now() + 1000
    return true
  end
  return false
end

-- 1) 背包里多了/少了什么
local function checkInventory(log)
  local ped = vh.native("PLAYER::PLAYER_PED_ID")
  local list, why = vh.wardrobe(ped)
  if not list then
    if last.wardrobe ~= nil then
      log("背包读不到了：" .. tostring(why))
      last.wardrobe = nil
    end
    return
  end
  local now_set = {}
  for _, key in ipairs(list) do now_set[key] = true end
  local old = last.wardrobe
  if old then
    for key in pairs(now_set) do
      if not old[key] then
        local n = vh.item_count(ped, key)
        log("背包多了物品 " .. hex(key) .. " 数量=" .. tostring(n))
      end
    end
    for key in pairs(old) do
      if not now_set[key] then log("背包少了物品 " .. hex(key)) end
    end
  else
    log("背包里有 " .. tostring(#list) .. " 种物品")
  end
  last.wardrobe = now_set
end

-- 2) 附近的可拾取物 / 物体
local function checkObjects(log)
  local ped = vh.native("PLAYER::PLAYER_PED_ID")
  local at = vh.native("ENTITY::GET_ENTITY_COORDS", ped, true)
  local list = vh.nearby("object", at, 6)
  if not list then return end
  for _, obj in ipairs(list) do
    local name = vh.model_name(vh.model_key(obj)) or "?"
    local key = tostring(obj)
    if not last.objects[key] then
      last.objects[key] = true
      local carriable = vh.native("TASK::GET_IS_CARRIABLE_ENTITY", obj)
      local state = vh.native("ENTITY::GET_CARRIABLE_ENTITY_STATE", obj)
      local target = vh.native("PED::GET_LOOTING_PICKUP_TARGET_ENTITY", obj)
      log(string.format("附近物体 %s 可携带=%s 状态=%s loot目标=%s",
        name, tostring(carriable), tostring(state),
        target and ("有(" .. tostring(target) .. ")") or "无"))
    end
  end
end

-- 3) 附近死掉的动物：能不能搬、剥皮了没、怎么死的
local function checkCarcass(log)
  local ped = vh.native("PLAYER::PLAYER_PED_ID")
  local at = vh.native("ENTITY::GET_ENTITY_COORDS", ped, true)
  local list = vh.nearby("ped", at, 12)
  if not list then return end
  for _, p in ipairs(list) do
    local isAnimal = vh.native("ENTITY::GET_IS_ANIMAL", p)
    if isAnimal and vh.native("ENTITY::IS_ENTITY_DEAD", p) then
      local key = tostring(p)
      if not last.carcass[key] then
        last.carcass[key] = true
        local name = vh.model_name(vh.model_key(p)) or "?"
        local carriable = vh.native("TASK::GET_IS_CARRIABLE_ENTITY", p)
        local cstate = vh.native("ENTITY::GET_CARRIABLE_ENTITY_STATE", p)
        local skinned = vh.native("PED::_IS_ANIMAL_SKINNED", p)
        local cause = vh.native("PED::GET_PED_CAUSE_OF_DEATH", p)
        log(string.format("死动物 %s 可携带=%s 携带状态=%s 剥皮=%s 死因=%s",
          name, tostring(carriable), tostring(cstate), tostring(skinned), hex(cause)))
      end
    end
  end
end

-- 4) 玩家在不在"使用物品"（吃东西走这套）
local function checkInteraction(log)
  local ped = vh.native("PLAYER::PLAYER_PED_ID")
  local state = vh.native("TASK::GET_ITEM_INTERACTION_STATE", ped)
  local item = vh.native("TASK::GET_ITEM_INTERACTION_ITEM_ID", ped, true)
  local running = vh.native("TASK::IS_PED_RUNNING_TASK_ITEM_INTERACTION", ped, true)
  local key = tostring(state) .. "/" .. tostring(item) .. "/" .. tostring(running)
  if key ~= last.interaction then
    last.interaction = key
    log(string.format("物品交互 状态=%s 物品=%s 正在用=%s",
      tostring(state), hex(item), tostring(running)))
  end
end

-- 5) 玩家手上/身上有没有东西
local function checkCarrying(log)
  local ped = vh.native("PLAYER::PLAYER_PED_ID")
  local any = vh.native("ENTITY::VI_GET_IS_PED_CARRYING_ANY_ENTITY", ped)
  local bag = vh.native("PED::VI_GET_PED_HAS_CARRIABLE_BAG", ped, 0)
  local key = tostring(any) .. "/" .. tostring(bag)
  if key ~= last.carrying then
    last.carrying = key
    log(string.format("携带 身上有东西=%s 有可携带背包=%s", tostring(any), tostring(bag)))
  end
end

-- 每帧调一次；内部自己控频率
function diag.tick(log)
  if vh.config and vh.config.get("diag", "inventory", true) and on("bag") then
    checkInventory(log)
  end
  if vh.config and vh.config.get("diag", "objects", true) and on("objects") then
    checkObjects(log)
  end
  if vh.config and vh.config.get("diag", "carcass", true) and on("carcass") then
    checkCarcass(log)
  end
  if vh.config and vh.config.get("diag", "interaction", true) and on("interaction") then
    checkInteraction(log)
  end
  if vh.config and vh.config.get("diag", "carrying", true) and on("carrying") then
    checkCarrying(log)
  end
end

-- 设置页用：开关说明
diag.switches = {
  { key = "inventory", label = "背包变化（拾取了什么）" },
  { key = "objects", label = "附近物体（拾取物/可携带性）" },
  { key = "carcass", label = "附近死动物（能不能搬、剥皮、死因）" },
  { key = "interaction", label = "物品使用状态（吃东西）" },
  { key = "carrying", label = "玩家携带状态" },
}

return diag
