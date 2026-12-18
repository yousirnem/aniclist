local utils = require 'mp.utils'

-- Configuration
local binge_mode = os.getenv("ANICLIST_BINGE_MODE") == "1"
local home = os.getenv("HOME")
local LIB_DIR_SYS = "/usr/share/aniclist/lib"
local LIB_DIR = (io.open(LIB_DIR_SYS .. "/update.sh", "r") and LIB_DIR_SYS or home .. "/.local/share/aniclist/lib")
local LOG_FILE = home .. "/.local/share/aniclist/logs/aniclist.log"

if binge_mode then
    print("AniSkip: Binge mode detected. AniSkip disabled.")
    return
end

-- Ensure logs directory exists
utils.subprocess({
    args = { "mkdir", "-p", home .. "/.local/share/aniclist/logs" },
    cancellable = false,
})

local state = {
    anime_id = nil,
    episode = nil,
    name = nil,
    op_start = nil,
    op_end = nil,
    ed_start = nil,
    ed_end = nil,
    op_skipped = false,
    ed_triggered = false,
    countdown = 0,
    countdown_type = nil, -- "op" or "ed"
    timer = nil,
    initialized = false,
    fetching = false
}

local function log(msg)
    local timestamp = os.date("[%Y-%m-%d %H:%M:%S]")
    local formatted_msg = string.format("%s [AniSkip] %s", timestamp, msg)
    
    -- Write to terminal/mpv console
    mp.msg.info(msg)
    
    -- Write to log file
    local f = io.open(LOG_FILE, "a")
    if f then
        f:write(formatted_msg .. "\n")
        f:close()
    end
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
    log("Triggering AniList update for episode " .. state.episode .. " (Anime ID: " .. state.anime_id .. ")")
    utils.subprocess_detached({
        args = { "bash", LIB_DIR .. "/update.sh", state.name, state.episode, state.anime_id },
    })
end

local function perform_skip()
    if state.countdown_type == "op" then
        if state.op_end then
            log("Executing Opening skip to " .. state.op_end .. "s")
            mp.set_property_number("time-pos", state.op_end)
            mp.osd_message("Opening Skipped")
            state.op_skipped = true
        end
    elseif state.countdown_type == "ed" then
        log("Executing Ending skip/update trigger")
        trigger_update()
        mp.osd_message("Ending reached. Skipping...")
        local duration = mp.get_property_number("duration")
        if duration then
            mp.set_property_number("time-pos", duration)
        end
    end
    clear_countdown()
end

local function start_countdown(type, seconds)
    if state.countdown_type == type then return end
    
    -- Safety check for ED: Only trigger if we are near the end of the file
    if type == "ed" then
        local duration = mp.get_property_number("duration")
        local pos = mp.get_property_number("time-pos")
        if duration and pos and (duration - pos > 600) then
            log("ED trigger ignored: too far from end of file (" .. (duration - pos) .. "s remaining)")
            return
        end
    end

    log("Starting " .. type:upper() .. " countdown: " .. seconds .. "s")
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

local function parse_media_title(title)
    local id, name, ep = title:match("^%[(%d+)%]%s*(.-)%s*-%s*(%d+)$")
    if id and ep then return id, name, ep end

    id = title:match("%[(%d+)%]")
    ep = title:match("%s(%d+)$") or title:match("%-(%d+)$") or title:match("(%d+)$")
    name = title:gsub("%[(%d+)%]", ""):gsub("%s%d+$", ""):gsub("%-%d+$", ""):gsub("^%s+", ""):gsub("%s+$", "")
    
    return id, name, ep
end

function fetch_skip_times()
    if state.fetching then return end
    
    state.anime_id = os.getenv("ANICLIST_ID")
    state.episode = os.getenv("ANICLIST_EPISODE")
    state.name = os.getenv("ANICLIST_NAME")

    if not state.anime_id or not state.episode then
        local title = mp.get_property("media-title") or ""
        local tid, tname, tep = parse_media_title(title)
        state.anime_id = state.anime_id or tid
        state.episode = state.episode or tep
        state.name = state.name or tname
        log("Identifying from title: " .. title .. " -> ID: " .. tostring(state.anime_id) .. ", Ep: " .. tostring(state.episode))
    else
        log("Identifying from environment -> ID: " .. state.anime_id .. ", Ep: " .. state.episode)
    end

    if not state.anime_id or not state.episode then
        log("ERROR: Could not determine anime ID or episode.")
        return
    end

    state.fetching = true
    local url = "https://api.aniskip.com/v1/skip-times/" .. state.anime_id .. "/" .. state.episode .. "?types[]=op&types[]=ed&episodeLength=0"
    log("Fetching skip times from: " .. url)
    
    local command = {
        name = "subprocess",
        args = {"curl", "-s", "-g", url},
        capture_stdout = true,
        capture_stderr = true,
        cancellable = true
    }

    mp.command_native_async(command, function(success, res)
        state.fetching = false
        
        if not success or not res then
            log("ERROR: Subprocess failed to start or returned no result")
            return
        end

        if res.status ~= 0 then
            log(string.format("ERROR: API Request failed (status: %d, error: %s)", 
                res.status or -1, res.stderr or "unknown error"))
            return
        end

        if not res.stdout or res.stdout == "" then
            log("ERROR: API returned empty response")
            return
        end

        local json = utils.parse_json(res.stdout)
        if not json or not json.results then 
            log("No skip times found for this episode in AniSkip.")
            return 
        end

        for _, item in ipairs(json.results) do
            if item.skipType == "op" then
                state.op_start = item.interval.startTime
                state.op_end = item.interval.endTime
                log(string.format("SUCCESS: OP found at %.2fs - %.2fs", state.op_start, state.op_end))
            elseif item.skipType == "ed" then
                state.ed_start = item.interval.startTime
                state.ed_end = item.interval.endTime
                log(string.format("SUCCESS: ED found at %.2fs - %.2fs", state.ed_start, state.ed_end))
            end
        end
    end)
end

local function on_tick()
    local t = mp.get_property_number("time-pos")
    if not t then return end

    -- Resume Detection
    if not state.initialized then
        if t > 5 then
            log("Resume detected at " .. math.floor(t) .. "s. Disabling auto OP skip.")
            state.op_skipped = true
        end
        state.initialized = true
    end

    -- OP Skip logic
    if state.op_start and state.op_end and not state.op_skipped then
        if t >= state.op_start and t < state.op_end - 1 then
            start_countdown("op", 5)
        end
    end

    -- ED Skip logic
    if state.ed_start and not state.ed_triggered then
        if t >= state.ed_start then
            start_countdown("ed", 10)
        end
    end
end

mp.add_key_binding("c", "cancel-skip", function()
    if state.countdown_type then
        log("User cancelled " .. state.countdown_type:upper() .. " skip")
        mp.osd_message("Skip cancelled")
        if state.countdown_type == "op" then
            state.op_skipped = true
        elseif state.countdown_type == "ed" then
            state.ed_triggered = true
        end
        clear_countdown()
    end
end)

local function reset_state()
    log("--- New File Loaded ---")
    clear_countdown()
    state.op_start = nil
    state.op_end = nil
    state.ed_start = nil
    state.ed_end = nil
    state.op_skipped = false
    state.ed_triggered = false
    state.initialized = false
    fetch_skip_times()
end

mp.register_event("file-loaded", reset_state)
mp.observe_property("time-pos", "number", on_tick)
