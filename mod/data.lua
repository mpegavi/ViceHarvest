-- 数据表：动物区域、动物模型 → 食材、烹饪配方。
-- 这里是纯数据，不调用任何 vh 函数，方便离线测试。

local data = {}

-- 动物活动区域。坐标取自 ViceMenu 的地图地点表（menu/placelist.h）与地标表。
data.regions = {
  { id = "grassrivers", name = "格拉斯里弗斯湿地", x = -4733.0, y = -2423.6, z = 5.0,
    note = "短吻鳄、蛇、龟、水鸟、野猪" },
  { id = "buckskin", name = "鹿皮沼泽", x = -4093.0, y = 1121.5, z = 5.0,
    note = "鳄鱼、水獭、负鼠、浣熊" },
  { id = "frogswater", name = "弗罗格斯沃特", x = -4175.4, y = 4379.5, z = 5.0,
    note = "青蛙、鳄龟、水鸟" },
  { id = "kalaga", name = "卡拉加山地荒野", x = -3157.8, y = 6921.3, z = 60.0,
    note = "鹿、熊、美洲狮、郊狼、火鸡" },
  { id = "manifest", name = "曼尼费斯特峡谷", x = -5304.3, y = 5074.6, z = 30.0,
    note = "熊、郊狼、美洲狮" },
  { id = "kelly", name = "凯利县西部乡村", x = -5885.5, y = 3027.9, z = 10.0,
    note = "牛、猪、羊、鸡、马" },
  { id = "wildhog", name = "野猪角", x = -7546.8, y = 3316.6, z = 10.0,
    note = "野猪、郊狼、兔子" },
  { id = "lake", name = "莱昂尼达湖", x = -2022.7, y = 3899.5, z = 10.0,
    note = "水鸟、渔获" },
  { id = "keys", name = "莱昂尼达群岛", x = -2371.8, y = -6129.9, z = 5.0,
    note = "海龟、海鸟、螃蟹、鱼" },
  { id = "abismo", name = "阿比斯莫礁州立公园", x = -4804.9, y = -7302.8, z = 5.0,
    note = "海鸟、龟、礁鱼" },
}

-- 动物模型前缀 → 食材。模型名形如 crm_deer_whitetailed_m_00、crb_duck_mottled_m_00。
-- size 是体型档位（1 小 / 2 中 / 3 大），也决定默认品质。
-- 不在表里的动物（狗、猫、海豚、鲸、马……）不能吃。
data.species = {
  { match = "crm_deer", id = "deer", name = "鹿肉", kind = "meat", size = 2 },
  { match = "crm_boar", id = "boar", name = "野猪肉", kind = "meat", size = 2 },
  { match = "crm_bear", id = "bear", name = "熊肉", kind = "meat", size = 3 },
  { match = "crm_panther", id = "panther", name = "豹肉", kind = "meat", size = 3 },
  { match = "crm_coyote", id = "coyote", name = "郊狼肉", kind = "meat", size = 1 },
  { match = "crm_fox", id = "fox", name = "狐狸肉", kind = "meat", size = 1 },
  { match = "crm_rabbit", id = "rabbit", name = "兔肉", kind = "meat", size = 1 },
  { match = "crm_cattle", id = "beef", name = "牛肉", kind = "meat", size = 3 },
  { match = "crm_pig", id = "pork", name = "猪肉", kind = "meat", size = 2 },
  { match = "crm_sheep", id = "mutton", name = "羊肉", kind = "meat", size = 2 },
  { match = "crm_goat", id = "goat", name = "山羊肉", kind = "meat", size = 1 },
  { match = "crm_armadillo", id = "armadillo", name = "犰狳肉", kind = "meat", size = 1 },
  { match = "crm_raccoon", id = "raccoon", name = "浣熊肉", kind = "meat", size = 1 },
  { match = "crm_opossum", id = "opossum", name = "负鼠肉", kind = "meat", size = 1 },
  { match = "crm_otter", id = "otter", name = "水獭肉", kind = "meat", size = 1 },
  { match = "crm_squirrel", id = "squirrel", name = "松鼠肉", kind = "meat", size = 1 },
  { match = "crm_mouse", id = "mouse", name = "田鼠肉", kind = "meat", size = 1 },
  { match = "crm_muskrat", id = "muskrat", name = "麝鼠肉", kind = "meat", size = 1 },
  { match = "crm_nutria", id = "nutria", name = "海狸鼠肉", kind = "meat", size = 1 },
  { match = "crm_skunk", id = "skunk", name = "臭鼬肉", kind = "meat", size = 1 },
  { match = "crm_horse", id = "horse", name = "马肉", kind = "meat", size = 3 },
  { match = "crb_chicken", id = "chicken", name = "鸡肉", kind = "meat", size = 1 },
  { match = "crb_duck", id = "duck", name = "鸭肉", kind = "meat", size = 1 },
  { match = "crb_turkey", id = "turkey", name = "火鸡肉", kind = "meat", size = 2 },
  { match = "crb_goose", id = "goose", name = "鹅肉", kind = "meat", size = 2 },
  { match = "crb_quail", id = "quail", name = "鹌鹑肉", kind = "meat", size = 1 },
  { match = "crr_alligator", id = "gator", name = "鳄鱼肉", kind = "meat", size = 3 },
  { match = "crr_crocodile", id = "gator", name = "鳄鱼肉", kind = "meat", size = 3 },
  { match = "cra_", id = "frog", name = "蛙肉", kind = "meat", size = 1 },
  { match = "crc_", id = "crab", name = "蟹肉", kind = "meat", size = 1 },
  { match = "crf_", id = "fish", name = "鱼肉", kind = "meat", size = 1 },
}

-- 烹饪配方。need 里每项是 { id 或 kind, count, grade（最低品质）, name（提示用） }。
-- buffs 是吃下去的效果：health 直接回血，stamina 回体力，focus 充能特殊能力。
data.recipes = {
  {
    id = "roast", name = "烤肉", seconds = 4,
    need = { { kind = "meat", count = 1, name = "肉" } },
    buffs = { { stat = "health", amount = 30 }, { stat = "stamina", amount = 25 } },
  },
  {
    id = "grilled", name = "炭火大餐", seconds = 6,
    need = { { kind = "meat", count = 1, grade = 2, name = "★2 以上的肉" } },
    buffs = { { stat = "health", amount = 60 }, { stat = "stamina", amount = 45 },
              { stat = "focus", amount = 30 } },
  },
  {
    id = "gatorstew", name = "鳄鱼杂炖", seconds = 8,
    need = { { id = "gator", count = 1, name = "鳄鱼肉" } },
    buffs = { { stat = "health", amount = 45 }, { stat = "focus", amount = 50 } },
  },
}

-- 支营地时摆出来的道具（游戏自带模型）。
data.camp_props = {
  "prop_am_camping_stove_01a",     -- 露营炉
  "prop_am_firepit_05a",           -- 火堆
  "prop_am_firewood_pile_01a",     -- 柴堆
}

-- 手上的东西：吃饭时拿的食物、烹饪时拿的厨具（游戏自带模型）。
data.hold = {
  eat = {
    roast = "prop_am_eat_sandwich_sub_01a",
    grilled = "prop_am_eat_burger_01a",
    gatorstew = "prop_am_bowl_01a",
  },
  cook = "prop_am_spatula_01a",
}

-- 身上的挎包：挂在背上的道具（游戏自带的模型）。
data.bag = {
  model = "prop_am_bag_player_rucksack_leather_01a",
  alt_model = "prop_am_backpack_01a",
  -- 候选的背骨：查到第一个能用的
  bones = { "SKEL_SPINE2", "SKEL_SPINE1", "SKEL_SPINE0", "SKEL_SPINE_ROOT", "SKEL_UPPER_CHEST" },
  -- 挂上去的位置微调（在游戏里按手感改）
  offset = { pos = { x = 0.0, y = -0.12, z = 0.0 }, rot = { x = 0.0, y = 0.0, z = 0.0 } },
}

-- 呼出窗口的快捷键预设（第一个是默认）。写进 config.ini 的 [keys] window。
data.hotkey_presets = { "ctrl+shift+z", "ctrl+shift+h", "ctrl+alt+z", "f12", "f13" }

-- 道具挂到手上的位置微调（在游戏里按手感改）。
data.hand_offset = {
  pos = { x = 0.0, y = 0.0, z = 0.0 },
  rot = { x = 0.0, y = 0.0, z = 0.0 },
}

return data
