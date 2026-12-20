local modname = minetest.get_current_modname()

local modpath = minetest.get_modpath(modname)

local font_index = (function()
    local f = io.open(modpath .. "/font_index.json", "r")
    if not f then
        minetest.log("error", "[jp_signs] font_index.json が見つかりません")
        return nil
    end
    local data = minetest.parse_json(f:read("*a"))
    f:close()
    return data
end)()

local is_mcl = minetest.get_modpath("mcl_core") ~= nil
local plank_node = is_mcl and "mcl_core:wood" or "default:wood"
local plank_def = minetest.registered_nodes[plank_node]
local board_tiles = (plank_def and plank_def.tiles) or {"default_wood.png"}
-- 1. 文字をUnicode番号(16進数)に変換する関数
-- これにより「あ」と「ぁ」、「A」と「a」を確実に区別して画像を読み込みます
local function char_to_hex(char)
    local cp = 0
    local b1 = string.byte(char, 1)
    if not b1 then return nil end
    
    if b1 < 128 then cp = b1
    elseif b1 < 224 then
        local b2 = string.byte(char, 2)
        cp = (b1 - 192) * 64 + (b2 - 128)
    elseif b1 < 240 then
        local b2 = string.byte(char, 2)
        local b3 = string.byte(char, 3)
        cp = (b1 - 224) * 4096 + (b2 - 128) * 64 + (b3 - 128)
    elseif b1 < 248 then
        local b2, b3, b4 = string.byte(char, 2, 4)
        cp = (b1 - 240) * 262144 + (b2 - 128) * 4096 + (b3 - 128) * 64 + (b4 - 128)
    end
    return string.format("%x", cp)
end

-- 2. UTF-8文字列を分解する関数
local function utf8_to_table(str)
    local t = {}
    if not str then return t end
    for char in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        table.insert(t, char)
    end
    return t
end

-- 3. テクスチャ合成コマンドを生成する関数
local function generate_texture_string(text)
    if not font_index or not text or text == "" then return "blank.png" end

    local cols, rows = font_index.cols, font_index.rows
    local per_page = cols * rows
    local chars = utf8_to_table(text)
    local texture_command = "[combine:128x128"
    local x, y = 0, 0
    local has_char = false

    for _, char in ipairs(chars) do
        local idx = font_index.chars[char_to_hex(char)]
        if idx then
            local page  = math.floor(idx / per_page)
            local local_i = idx % per_page
            local col = local_i % cols
            local row = math.floor(local_i / cols)
            local atlas = font_index.pages[page + 1]

            -- アトラスから1マス切り出して配置
            texture_command = texture_command .. ":" .. x .. "," .. y ..
                "=(" .. atlas .. "\\^[sheet\\:" .. cols .. "x" .. rows ..
                "\\:" .. col .. "," .. row .. ")"
            has_char = true
        end

        x = x + 16
        if x > 112 then
            x = 0
            y = y + 16
        end
        if y > 112 then break end
    end
    return has_char and texture_command or "blank.png"
end

-- 4. 文字表示用エンティティの登録
minetest.register_entity("jp_signs:text_entity", {
    visual = "upright_sprite",
    textures = {"blank.png"},
    visual_size = {x=1, y=1, z=1},
    physical = false,
    pointable = false,
    static_save = true,
    on_activate = function(self, staticdata)
        if staticdata ~= "" then
            self.object:set_properties({textures = {staticdata}})
        end
    end,
    get_staticdata = function(self)
        return self.object:get_properties().textures[1]
    end,
})

-- 5. 看板ノードの登録
minetest.register_node("jp_signs:board", {
    description = "日本語対応看板 (最終調整版)",
    drawtype = "nodebox",
    tiles = board_tiles,
    paramtype = "light",
    paramtype2 = "facedir",
    node_box = {
        type = "fixed",
        -- ★板の厚みを調整。背面(0.5)から前面(0.4)まで広げて厚みを出しました
        fixed = {-0.5, -0.5, 0.4, 0.5, 0.5, 0.5},
    },
    groups = {choppy = 2, dig_immediate = 2},

    on_construct = function(pos)
        local meta = minetest.get_meta(pos)
        meta:set_string("formspec", "size[4,2.5]field[0.5,1;3,1;text;表示する文字;]button_exit[1,1.8;2,1;ok;確定]")
    end,

    on_receive_fields = function(pos, formname, fields, sender)
        if fields.ok or fields.key_enter then
            local text = fields.text or ""
            local texture = generate_texture_string(text)
            
            -- 古いエンティティを掃除
            local objects = minetest.get_objects_inside_radius(pos, 0.5)
            for _, obj in ipairs(objects) do
                local ent = obj:get_luaentity()
                if ent and ent.name == "jp_signs:text_entity" then
                    obj:remove()
                end
            end

            -- 向きと位置の計算
            local node = minetest.get_node(pos)
            local dir = minetest.facedir_to_dir(node.param2)
            
            -- ★設置した方向に合わせて表示面を反転
            -- 板の前面(0.4)に対して、0.395 の位置（わずか0.005手前）に配置
            local offset = 0.395
            local ent_pos = {
                x = pos.x + dir.x * offset,
                y = pos.y,
                z = pos.z + dir.z * offset
            }
            
            local obj = minetest.add_entity(ent_pos, "jp_signs:text_entity", texture)
            if obj then
                -- エンティティの向きを看板の正面に合わせる
                obj:set_yaw(minetest.dir_to_yaw(dir))
            end
            
            minetest.get_meta(pos):set_string("infotext", "「" .. text .. "」")
        end
    end,

    -- 壊したときに文字も消す
    after_destruct = function(pos, oldnode)
        local objects = minetest.get_objects_inside_radius(pos, 0.5)
        for _, obj in ipairs(objects) do
            local ent = obj:get_luaentity()
            if ent and ent.name == "jp_signs:text_entity" then
                obj:remove()
            end
        end
    end,
})
-- クラフト: 板材9個 → 看板16個
minetest.register_craft({
    output = "jp_signs:board 16",
    recipe = {
        {"group:wood", "group:wood", "group:wood"},
        {"group:wood", "group:wood", "group:wood"},
        {"group:wood", "group:wood", "group:wood"},
    },
})