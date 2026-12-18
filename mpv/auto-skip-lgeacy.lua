local binge_mode = os.getenv("ANICLIST_BINGE_MODE") == "1"

if binge_mode then
    mp.msg.info("Binge mode detected. Autoskip disabled.")
    return
end

local utils = require("mp.utils")

local data_path = os.getenv("HOME") .. "/.config/ani-skip/custom.json"
local home = os.getenv("HOME")
local LIB_DIR = "/usr/share/aniclist/lib"
local test_f = io.open(LIB_DIR .. "/update.sh", "r")
if test_f then test_f:close() else LIB_DIR = home .. "/.local/share/aniclist/lib" end

local state = {
    anime_id = nil,
    name = nil,
    episode = nil,
    entry = nil,
    op_skipped = false,
    ed_triggered = false,
    countdown = 0,
    countdown_type = nil, -- "op" or "ed"
    timer = nil,
    next_url = nil,
    preloading = false,
    initialized = false
}

local function load_entry(id, ep)
    local f = io.open(data_path, "r")
    if not f then return nil end
    local c = f:read("*a")
    f:close()
    local data = utils.parse_json(c)
    return data and data[id] and data[id][ep]
end

local function clear_countdown()
    if state.timer then
        state.timer:kill()
        state.timer = nil
    end
    state.countdown = 0
    state.countdown_type = nil
    mp.osd_message("")
end

local function trigger_update()
    if not state.name or not state.episode or not state.anime_id then return end
    mp.msg.info("Triggering AniList update for episode " .. state.episode)
    local lib_dir = LIB_DIR
    utils.subprocess_detached({
        args = { "bash", lib_dir .. "/update.sh", state.name, state.episode, state.anime_id },
    })
end

local function perform_skip()
    if state.countdown_type == "op" then
        if state.entry and state.entry.op then
            mp.set_property_number("time-pos", state.entry.op[2])
            mp.osd_message("OP skipped")
            state.op_skipped = true
        end
    elseif state.countdown_type == "ed" then
        trigger_update()
        if state.next_url then
            mp.osd_message("Playing next episode...")
            mp.commandv("loadfile", state.next_url, "replace")
        else
            mp.osd_message("Ending reached. Closing...")
            mp.command("quit")
        end
    end
    clear_countdown()
end

local function start_countdown(type, seconds)
    if state.countdown_type == type then return end
    
    -- Safety check for ED: Only trigger if we are near the end of the file (last 10 mins)
    if type == "ed" then
        local duration = mp.get_property_number("duration")
        local pos = mp.get_property_number("time-pos")
        if duration and pos and (duration - pos > 600) then
            mp.msg.warn("ED trigger ignored: too far from end of file")
            return
        end
    end

    state.countdown_type = type
    state.countdown = seconds
    
    if state.timer then state.timer:kill() end
    state.timer = mp.add_periodic_timer(1, function()
        state.countdown = state.countdown - 1
        if state.countdown <= 0 then
            perform_skip()
        else
            local msg = ""
            if type == "op" then
                msg = string.format("Skipping Opening in %d... (Press 'c' to cancel)", state.countdown)
            else
                msg = string.format("Next Episode in %d... (Press 'c' to cancel)", state.countdown)
            end
            mp.osd_message(msg, 1.1)
        end
    end)
end

local function preload_next()
    if state.preloading or state.next_url or not state.name or not state.episode then return end
    state.preloading = true
    
    local next_ep = tonumber(state.episode) + 1
    local lib_dir = LIB_DIR
    local command = {
        name = "subprocess",
        args = { "bash", lib_dir .. "/preload.sh", state.name, tostring(next_ep), state.anime_id or "" },
        capture_stdout = true,
        capture_stderr = true
    }
    
    mp.command_native_async(command, function(success, result)
        state.preloading = false
        if success and result.status == 0 then
            state.next_url = result.stdout:gsub("%s+", "")
            mp.msg.info("Preloaded next episode: " .. state.next_url)
        end
    end)
end

local function init_auto_skip()
    clear_countdown()
    local title = mp.get_property("media-title") or ""
    local id, name, ep = title:match("^%[(%d+)%]%s*(.-)%s*-%s*(%d+)$")
    
    if not id then
        id = title:match("%[(%d+)%]")
        ep = title:match("%s(%d+)$") or title:match("%-(%d+)$") or title:match("(%d+)$")
        name = title:gsub("%[(%d+)%]", ""):gsub("%s%d+$", ""):gsub("%-%d+$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    end

    state.anime_id = id
    state.name = name
    state.episode = ep
    
    if id and ep then
        state.entry = load_entry(id, ep)
    else
        state.entry = nil
    end
    
    state.op_skipped = false
    state.ed_triggered = false
    state.next_url = nil
    state.initialized = false -- Set to false to trigger resume detection
    
    if state.name and state.episode then
        preload_next()
    end
end

mp.add_key_binding("c", "cancel-skip", function()
    if state.countdown_type then
        mp.osd_message("Skip cancelled")
        if state.countdown_type == "op" then
            state.op_skipped = true
        elseif state.countdown_type == "ed" then
            state.ed_triggered = true
        end
        clear_countdown()
    end
end)

mp.register_event("file-loaded", init_auto_skip)

mp.observe_property("time-pos", "number", function(_, t)
    if not t then return end
    
    -- Resume Detection: If the very first time we see 't', it is > 2s, 
    -- we assume a resume happened and we should not auto-skip the opening.
    if not state.initialized then
        if t > 2 then
            mp.msg.info("Resume detected at " .. t .. "s. Disabling auto OP skip.")
            state.op_skipped = true
        end
        state.initialized = true
    end

    -- Auto skip OP if we enter its range
    if state.entry and state.entry.op and not state.op_skipped and t >= state.entry.op[1] and t < state.entry.op[2] - 1 then
        if not state.countdown_type then
            start_countdown("op", 5)
        end
    end

    -- Auto next on ED
    if state.entry and state.entry.ed and not state.ed_triggered and t >= state.entry.ed[1] then
        if not state.countdown_type then
            start_countdown("ed", 10)
        end
    end
end)
