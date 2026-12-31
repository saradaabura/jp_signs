local modname = minetest.get_current_modname()
local modpath = minetest.get_modpath(modname)

local ENTITY_NAME = "jp_signs:text_entity"
local NODE_NAME   = "jp_signs:board"
local MAX_CHARS   = 64          -- 8文字 x 8行(タグは数えない)
local MAX_RAW     = 1024        -- タグを含む保存上の上限(文字数)
local ENTITY_OFFSET = 0.395

----------------------------------------------------------------
-- 0. フォント構成ファイル(Pythonで生成した font_index.json)
----------------------------------------------------------------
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

----------------------------------------------------------------
-- 1. 独自DB(ワールドフォルダ/jp_signs.db)
----------------------------------------------------------------
local sign_db = {}
do
    local DB_PATH = minetest.get_worldpath() .. "/jp_signs.db"
    local data = { version = 1, signs = {} }
    local dirty = false

    local function pos_key(pos)
        return pos.x .. "," .. pos.y .. "," .. pos.z
    end

    -- 読み込み
    local f = io.open(DB_PATH, "rb")
    if f then
        local content = f:read("*a")
        f:close()
        local loaded = minetest.deserialize(content)
        if type(loaded) == "table" and type(loaded.signs) == "table" then
            data = loaded
        else
            minetest.log("error", "[jp_signs] DBが壊れています。退避して新規作成します")
            os.rename(DB_PATH, DB_PATH .. ".broken")
        end
    end

    function sign_db.get(pos)
        return data.signs[pos_key(pos)]
    end

    function sign_db.set(pos, text)
        data.signs[pos_key(pos)] = text
        dirty = true
    end

    function sign_db.remove(pos)
        local key = pos_key(pos)
        if data.signs[key] ~= nil then
            data.signs[key] = nil
            dirty = true
        end
    end

    function sign_db.save()
        if not dirty then return end
        if minetest.safe_file_write(DB_PATH, minetest.serialize(data)) then
            dirty = false
        else
            minetest.log("error", "[jp_signs] DBの保存に失敗しました")
        end
    end

    local timer = 0
    minetest.register_globalstep(function(dtime)
        timer = timer + dtime
        if timer >= 30 then
            timer = 0
            sign_db.save()
        end
    end)
    minetest.register_on_shutdown(sign_db.save)
end

----------------------------------------------------------------
-- 2. 文字処理
----------------------------------------------------------------
-- 文字 -> Unicode番号(16進数)
local function char_to_hex(char)
    local b1 = string.byte(char, 1)
    if not b1 then return nil end
    local cp
    if b1 < 128 then
        cp = b1
    elseif b1 < 224 then
        local b2 = string.byte(char, 2)
        if not b2 then return nil end
        cp = (b1 - 192) * 64 + (b2 - 128)
    elseif b1 < 240 then
        local b2, b3 = string.byte(char, 2, 3)
        if not b3 then return nil end
        cp = (b1 - 224) * 4096 + (b2 - 128) * 64 + (b3 - 128)
    elseif b1 < 248 then
        local b2, b3, b4 = string.byte(char, 2, 4)
        if not b4 then return nil end
        cp = (b1 - 240) * 262144 + (b2 - 128) * 4096
            + (b3 - 128) * 64 + (b4 - 128)
    else
        return nil
    end
    return string.format("%x", cp)
end

-- UTF-8文字列 -> 1文字ずつのテーブル
local function utf8_to_table(str)
    local t = {}
    if not str then return t end
    for char in str:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        table.insert(t, char)
    end
    return t
end

-- 保存する文字列の長さを制限する(タグを含む)
local function limit_text(text)
    local chars = utf8_to_table(text)
    if #chars <= MAX_RAW then return text end
    return table.concat(chars, "", 1, MAX_RAW)
end

-- タグを解析して {char, color, bold} の並びにする
-- <RRGGBB>…</RRGGBB> は色、<b>…</b> は太字。それ以外はそのまま表示する
local function parse_markup(text)
    local result, stack = {}, {}
    local pos, len = 1, #text

    while pos <= len and #result < MAX_CHARS do
        local is_tag = false
        local slash, name, next_pos = text:match("^<(/?)(%w+)>()", pos)
        if name then
            name = name:lower()
            if name == "b" or (#name == 6 and name:match("^%x+$")) then
                if slash == "" then
                    table.insert(stack, name)
                    is_tag = true
                else
                    -- 対応する一番内側の開始タグを閉じる
                    for i = #stack, 1, -1 do
                        if stack[i] == name then
                            table.remove(stack, i)
                            is_tag = true
                            break
                        end
                    end
                end
            end
        end

        if is_tag then
            pos = next_pos
        else
            local char = text:match("^[%z\1-\127\194-\244][\128-\191]*", pos)
            if char then
                local color, bold = nil, false
                for _, tag in ipairs(stack) do
                    if tag == "b" then
                        bold = true
                    else
                        color = tag
                    end
                end
                table.insert(result, {char = char, color = color, bold = bold})
                pos = pos + #char
            else
                pos = pos + 1   -- 不正なバイトは飛ばす
            end
        end
    end
    return result
end

-- タグを除いた文字列(infotext 用)
local function strip_markup(text)
    local t = {}
    for _, c in ipairs(parse_markup(text)) do
        table.insert(t, c.char)
    end
    return table.concat(t)
end

-- テクスチャ合成コマンド(アトラスから1マスずつ切り出す)
local function generate_texture_string(text)
    if not font_index or not text or text == "" then return "blank.png" end

    local cols, rows = font_index.cols, font_index.rows
    local per_page = cols * rows
    local parts = {"[combine:128x128"}
    local x, y = 0, 0

    for _, c in ipairs(parse_markup(text)) do
        local hex = char_to_hex(c.char)
        local idx = hex and font_index.chars[hex]
        if idx then
            local page    = math.floor(idx / per_page)
            local local_i = idx % per_page
            local col = local_i % cols
            local row = math.floor(local_i / cols)
            local atlas = font_index.pages[page + 1]

            local glyph = atlas .. "\\^[sheet\\:" .. cols .. "x" .. rows ..
                "\\:" .. col .. "," .. row
            if c.color then
                glyph = glyph .. "\\^[colorize\\:#" .. c.color .. "\\:255"
            end

            table.insert(parts, x .. "," .. y .. "=(" .. glyph .. ")")
            if c.bold then   -- 1ピクセル右にもう一度重ねて太くする
                table.insert(parts, (x + 1) .. "," .. y .. "=(" .. glyph .. ")")
            end
        end

        x = x + 16
        if x > 112 then
            x = 0
            y = y + 16
        end
    end

    if #parts == 1 then return "blank.png" end
    return table.concat(parts, ":")
end

----------------------------------------------------------------
-- 3. 文字表示エンティティ
--    保存しない(DBから再生成する)。
--    旧バージョンが保存したエンティティは自分で消える。
----------------------------------------------------------------
minetest.register_entity(ENTITY_NAME, {
    initial_properties = {
        visual = "upright_sprite",
        textures = {"blank.png"},
        visual_size = {x = 1, y = 1, z = 1},
        physical = false,
        pointable = false,
        static_save = false,
    },
    on_activate = function(self, staticdata)
        -- 新形式: "v2:" + 文字
        if staticdata and staticdata:sub(1, 3) == "v2:" then
            local tex = generate_texture_string(staticdata:sub(4))
            self.object:set_properties({textures = {tex}})
        else
            -- 旧形式(テクスチャ文字列を保存していたもの)は削除。
            -- LBM/ABM がDBの文字から作り直す。
            self.object:remove()
        end
    end,
})

local function find_text_entities(pos)
    local found = {}
    for _, obj in ipairs(minetest.get_objects_inside_radius(pos, 0.5)) do
        local ent = obj:get_luaentity()
        if ent and ent.name == ENTITY_NAME then
            table.insert(found, obj)
        end
    end
    return found
end

local function remove_text_entities(pos)
    for _, obj in ipairs(find_text_entities(pos)) do
        obj:remove()
    end
end

local function spawn_text_entity(pos, text)
    local node = minetest.get_node(pos)
    if node.name ~= NODE_NAME then return end

    local dir = minetest.facedir_to_dir(node.param2)
    local ent_pos = {
        x = pos.x + dir.x * ENTITY_OFFSET,
        y = pos.y,
        z = pos.z + dir.z * ENTITY_OFFSET,
    }
    local obj = minetest.add_entity(ent_pos, ENTITY_NAME, "v2:" .. text)
    if obj then
        obj:set_yaw(minetest.dir_to_yaw(dir))
    end
end

----------------------------------------------------------------
-- 4. 看板データの操作
----------------------------------------------------------------
local function build_formspec(text)
    return "size[8,2.5]" ..
        "field[0.5,1;7.5,1;text;表示する文字;" ..
        minetest.formspec_escape(text or "") .. "]" ..
        "button_exit[3,1.8;2,1;ok;確定]"
end

-- 文字を取得。DBに無ければ旧バージョンの infotext(「文字」)から移行
local function load_text(pos)
    local text = sign_db.get(pos)
    if text then return text end

    local meta = minetest.get_meta(pos)
    local legacy = meta:get_string("infotext"):match("^「(.*)」$")
    if legacy and legacy ~= "" then
        legacy = limit_text(legacy)
        sign_db.set(pos, legacy)
        meta:set_string("formspec", build_formspec(legacy))
        return legacy
    end
    return nil
end

-- 看板に必要なエンティティが1つだけ存在するよう保つ
local function ensure_entity(pos)
    local text = load_text(pos)
    if not text or text == "" then return end

    local found = find_text_entities(pos)
    if #found == 0 then
        spawn_text_entity(pos, text)
    else
        for i = 2, #found do   -- 重複があれば余分を消す
            found[i]:remove()
        end
    end
end

-- 文字を設定(DB・メタ・表示を更新)
local function set_text(pos, text)
    text = limit_text(text or "")
    local meta = minetest.get_meta(pos)

    remove_text_entities(pos)

    if text == "" then
        sign_db.remove(pos)
        meta:set_string("infotext", "")
    else
        sign_db.set(pos, text)
        -- infotext は表示用(旧バージョンとの互換のため形式を維持)
        meta:set_string("infotext", "「" .. strip_markup(text) .. "」")
        spawn_text_entity(pos, text)
    end
    meta:set_string("formspec", build_formspec(text))
end

----------------------------------------------------------------
-- 5. 看板ノード(Minetest Game / MineClonia 両対応)
----------------------------------------------------------------
local is_mcl = minetest.get_modpath("mcl_core") ~= nil
local plank_node = is_mcl and "mcl_core:wood" or "default:wood"
local plank_def = minetest.registered_nodes[plank_node]
local board_tiles = (plank_def and plank_def.tiles) or {"default_wood.png"}

local node_sounds
if minetest.get_modpath("default") and default and default.node_sound_wood_defaults then
    node_sounds = default.node_sound_wood_defaults()
elseif minetest.get_modpath("mcl_sounds") and mcl_sounds and mcl_sounds.node_sound_wood_defaults then
    node_sounds = mcl_sounds.node_sound_wood_defaults()
end

minetest.register_node(NODE_NAME, {
    description = "日本語対応看板 (最終調整版)",
    drawtype = "nodebox",
    tiles = board_tiles,
    paramtype = "light",
    paramtype2 = "facedir",
    node_box = {
        type = "fixed",
        fixed = {-0.5, -0.5, 0.4, 0.5, 0.5, 0.5},
    },
    groups = {choppy = 2, dig_immediate = 2},
    sounds = node_sounds,

    on_construct = function(pos)
        local meta = minetest.get_meta(pos)
        meta:set_string("formspec", build_formspec(""))
    end,

    on_receive_fields = function(pos, formname, fields, sender)
        if formname ~= "" then return end
        if not (fields.ok or fields.key_enter) then return end

        local name = sender and sender:get_player_name() or ""
        if minetest.is_protected(pos, name) then
            minetest.record_protection_violation(pos, name)
            return
        end
        set_text(pos, fields.text)
    end,

    -- 壊したときに文字とDBを消す
    after_destruct = function(pos, oldnode)
        remove_text_entities(pos)
        sign_db.remove(pos)
    end,
})

----------------------------------------------------------------
-- 6. エンティティの復元(LBM: ブロック読み込み時 / ABM: 念のため定期確認)
----------------------------------------------------------------
minetest.register_lbm({
    label = "Restore jp_signs text entities",
    name = modname .. ":restore_entities",
    nodenames = {NODE_NAME},
    run_at_load = true,
    action = function(pos, node)
        ensure_entity(pos)
    end,
})

minetest.register_abm({
    label = "Keep jp_signs text entities alive",
    nodenames = {NODE_NAME},
    interval = 10,
    chance = 1,
    action = function(pos, node)
        ensure_entity(pos)
    end,
})

----------------------------------------------------------------
-- 7. クラフト: 板材9個 -> 看板16個
----------------------------------------------------------------
minetest.register_craft({
    output = NODE_NAME .. " 16",
    recipe = {
        {"group:wood", "group:wood", "group:wood"},
        {"group:wood", "group:wood", "group:wood"},
        {"group:wood", "group:wood", "group:wood"},
    },
})