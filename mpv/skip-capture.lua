local utils = require("mp.utils")

local data_path = os.getenv("HOME") .. "/.config/ani-skip/custom.json"

local state = {
    anime_id = nil,
    episode = nil,
    op = nil, -- {start, end}
    ed = nil, -- {start, end}
    show_hud = false,
    active_field = "op_start"
}

local function load_data()
    local f = io.open(data_path, "r")
    if not f then return {} end
    local c = f:read("*a")
    f:close()
    if not c or c == "" then return {} end
    return utils.parse_json(c) or {}
end

local function save_data()
    if not state.anime_id or not state.episode then 
        mp.msg.warn("Save failed: missing ID or Episode")
        return 
    end
    
    local data = load_data()
    data[tostring(state.anime_id)] = data[tostring(state.anime_id)] or {}
    data[tostring(state.anime_id)][tostring(state.episode)] = data[tostring(state.anime_id)][tostring(state.episode)] or {}

    if state.op then
        data[tostring(state.anime_id)][tostring(state.episode)].op = state.op
    end
    if state.ed then
        data[tostring(state.anime_id)][tostring(state.episode)].ed = state.ed
    end

    local dir = data_path:match("(.*/)")
    utils.subprocess({args = {"mkdir", "-p", dir}})
    
    local f = io.open(data_path, "w")
    if f then
        f:write(utils.format_json(data))
        f:close()
        mp.msg.info("Saved timings to " .. data_path)
    else
        mp.msg.error("Failed to open " .. data_path .. " for writing")
    end
end

local function init_state()
    -- Try environment variables first
    local id = os.getenv("ANICLIST_ID")
    local ep = os.getenv("ANICLIST_EPISODE")

    if not id then
        local title = mp.get_property("media-title") or ""
        id, ep = title:match("%[(%d+)%].*%- (%d+)")

        if not id then
            id = title:match("%[(%d+)%]")
            ep = title:match("%s(%d+)$") or title:match("%-(%d+)$")
        end
    end

    if id and ep then
        state.anime_id = tostring(id)
        state.episode = tostring(ep)
        mp.msg.info("Skip Capture initialized: ID=" .. state.anime_id .. " Ep=" .. state.episode)
        
        -- Load existing data
        local data = load_data()
        local entry = data[state.anime_id] and data[state.anime_id][state.episode]
        if entry then
            state.op = entry.op
            state.ed = entry.ed
        else
            state.op = nil
            state.ed = nil
        end
    else
        state.anime_id = nil
        state.episode = nil
        mp.msg.warn("Skip Capture: No ID/Ep found")
    end
end

local function update_hud()
    if not state.show_hud then
        mp.osd_message("")
        return
    end

    local function format_time(t)
        if not t then return "N/A" end
        local m = math.floor(t / 60)
        local s = t % 60
        return string.format("%02d:%05.2f", m, s)
    end

    local op_s = format_time(state.op and state.op[1])
    local op_e = format_time(state.op and state.op[2])
    local ed_s = format_time(state.ed and state.ed[1])
    local ed_e = format_time(state.ed and state.ed[2])

    local hud_text = string.format(
        "Skip Timings HUD (ID: %s Ep: %s)\n" ..
        "----------------\n" ..
        "OP Start: %s\n" ..
        "OP End:   %s\n" ..
        "ED Start: %s\n" ..
        "ED End:   %s\n" ..
        "----------------\n" ..
        "Quick Mark:\n" ..
        "  o / O : OP Start / End\n" ..
        "  e / E : ED Start / End\n" ..
        "----------------\n" ..
        "Fine Tune:\n" ..
        "  [ ] : OP Start | { } : OP End\n" ..
        "  < > : ED Start | ( ) : ED End\n" ..
        "Press 'h' to toggle HUD",
        state.anime_id or "???", state.episode or "???",
        op_s, op_e, ed_s, ed_e
    )

    mp.osd_message(hud_text, 5)
end

local function adjust_time(field, delta)
    if not state.anime_id then 
        mp.osd_message("Error: Anime ID not found")
        return 
    end

    if field:find("op") then
        state.op = state.op or {0, 0}
        if field == "op_start" then state.op[1] = math.max(0, state.op[1] + delta)
        else state.op[2] = math.max(0, state.op[2] + delta) end
    elseif field:find("ed") then
        state.ed = state.ed or {0, 0}
        if field == "ed_start" then state.ed[1] = math.max(0, state.ed[1] + delta)
        else state.ed[2] = math.max(0, state.ed[2] + delta) end
    end

    save_data()
    update_hud()
end

local function set_time_to_current(field)
    if not state.anime_id then 
        mp.osd_message("Error: Anime ID not found")
        return 
    end
    local t = mp.get_property_number("time-pos")

    local label = ""
    if field:find("op") then
        state.op = state.op or {0, 0}
        if field == "op_start" then state.op[1] = t; label = "OP Start"
        else state.op[2] = t; label = "OP End" end
    elseif field:find("ed") then
        state.ed = state.ed or {0, 0}
        if field == "ed_start" then state.ed[1] = t; label = "ED Start"
        else state.ed[2] = t; label = "ED End" end
    end

    save_data()
    if state.show_hud then
        update_hud()
    else
        local m = math.floor(t / 60)
        local s = t % 60
        mp.osd_message(string.format("%s marked: %02d:%05.2f", label, m, s), 2)
    end
end

-- Events
mp.register_event("file-loaded", init_state)

-- Keybindings for HUD
mp.add_key_binding("h", "toggle-skip-hud", function()
    state.show_hud = not state.show_hud
    update_hud()
end)

-- Adjustment bindings
mp.add_key_binding("[", "adj-op-start-minus", function() adjust_time("op_start", -1) end)
mp.add_key_binding("]", "adj-op-start-plus", function() adjust_time("op_start", 1) end)
mp.add_key_binding("{", "adj-op-end-minus", function() adjust_time("op_end", -1) end)
mp.add_key_binding("}", "adj-op-end-plus", function() adjust_time("op_end", 1) end)
mp.add_key_binding("<", "adj-ed-start-minus", function() adjust_time("ed_start", -1) end)
mp.add_key_binding(">", "adj-ed-start-plus", function() adjust_time("ed_start", 1) end)
mp.add_key_binding("(", "adj-ed-end-minus", function() adjust_time("ed_end", -1) end)
mp.add_key_binding(")", "adj-ed-end-plus", function() adjust_time("ed_end", 1) end)

-- Quick mark bindings
mp.add_key_binding("o", "mark-op-start", function() set_time_to_current("op_start") end)
mp.add_key_binding("O", "mark-op-end", function() set_time_to_current("op_end") end)
mp.add_key_binding("e", "mark-ed-start", function() set_time_to_current("ed_start") end)
mp.add_key_binding("E", "mark-ed-end", function() set_time_to_current("ed_end") end)
