-- 纯逻辑：不碰 vh 的那些规则，方便离线跑测试。
local logic = {}

-- 模型名 → 物种。匹配模型名的前缀，例如 crm_deer_whitetailed_m_00 → 鹿。
function logic.species_for(data, modelName)
  if type(modelName) ~= "string" then return nil end
  for _, s in ipairs(data.species) do
    if modelName:sub(1, #s.match) == s.match then return s end
  end
  return nil
end

-- 品质 1~3。体型是底子，爆头加一档（爆头判定默认不开，见 README）。
function logic.grade_for(species, opts)
  local grade = (species and species.size) or 1
  if opts and opts.headshot then grade = grade + 1 end
  if grade > 3 then grade = 3 end
  if grade < 1 then grade = 1 end
  return grade
end

function logic.quality_factor(grade)
  if grade >= 3 then return 1.8 end
  if grade == 2 then return 1.4 end
  return 1.0
end

function logic.stars(grade)
  local s = ""
  for i = 1, 3 do s = s .. (i <= (grade or 1) and "★" or "☆") end
  return s
end

-- 食材清单：items 是 { { id, name, kind, grade, count } } 的数组。
function logic.add_ingredient(items, species, grade)
  items = items or {}
  for _, it in ipairs(items) do
    if it.id == species.id then
      it.count = (it.count or 0) + 1
      if grade > (it.grade or 0) then it.grade = grade end
      return items
    end
  end
  items[#items + 1] = { id = species.id, name = species.name, kind = species.kind,
                        grade = grade, count = 1 }
  return items
end

function logic.item_matches(item, need)
  if need.id and item.id ~= need.id then return false end
  if need.kind and item.kind ~= need.kind then return false end
  if need.grade and (item.grade or 0) < need.grade then return false end
  return true
end

-- 能不能做这道菜。返回 ok, 缺什么。
function logic.can_cook(recipe, items)
  items = items or {}
  local left = {}
  for i, it in ipairs(items) do left[i] = it.count or 0 end
  for _, need in ipairs(recipe.need) do
    local want = need.count or 1
    local pick
    for i, it in ipairs(items) do
      if left[i] >= want and logic.item_matches(it, need) then pick = i break end
    end
    if not pick then
      return false, need.name or need.id or need.kind or "材料"
    end
    left[pick] = left[pick] - want
  end
  return true
end

-- 扣材料。返回扣完的清单和这次用掉的材料；扣光的食材会被移掉。
function logic.consume_for(recipe, items)
  items = items or {}
  local left = {}
  for i, it in ipairs(items) do left[i] = it.count or 0 end
  local used = {}
  for _, need in ipairs(recipe.need) do
    local want = need.count or 1
    for i, it in ipairs(items) do
      if left[i] >= want and logic.item_matches(it, need) then
        left[i] = left[i] - want
        it.count = (it.count or 0) - want
        used[#used + 1] = it
        break
      end
    end
  end
  for i = #items, 1, -1 do
    if (items[i].count or 0) <= 0 then table.remove(items, i) end
  end
  return items, used
end

-- 吃下去的效果。用的材料里品质最低的一块决定加成倍数。
function logic.buffs_for(buffs, used)
  local factor = logic.quality_factor(3)
  for _, it in ipairs(used or {}) do
    local f = logic.quality_factor(it.grade or 1)
    if f < factor then factor = f end
  end
  local out = {}
  for _, b in ipairs(buffs) do
    out[#out + 1] = { stat = b.stat, amount = math.floor((b.amount or 0) * factor + 0.5),
                      seconds = b.seconds }
  end
  return out, factor
end

-- 扣掉一份食材；扣光了就把这条记录去掉
function logic.consume_one(items, item)
  if not items or not item then return items end
  for _, it in ipairs(items) do
    if it == item then
      it.count = (it.count or 0) - 1
      break
    end
  end
  for i = #items, 1, -1 do
    if (items[i].count or 0) <= 0 then table.remove(items, i) end
  end
  return items
end

return logic
