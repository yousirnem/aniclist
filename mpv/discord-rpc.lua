local utils = require("mp.utils")
local home = os.getenv("HOME")
-- Prefer the system-wide install; fall back to a local dev install
local LIB_PATH = "/usr/share/aniclist/lib"
local test = io.open(LIB_PATH .. "/discord_rpc.py", "r")
if test then
    test:close()
else
    LIB_PATH = home .. "/.local/share/aniclist/lib"
end
local LOG_FILE = home .. "/.local/share/aniclist/logs/aniclist.log"
local DISCORD_CLIENT_ID = "1344445354972151869"

local function log(msg)
    local f = io.open(LOG_FILE, "a")
    if f then
        f:write(os.date("[%Y-%m-%d %H:%M:%S]") .. " [discord-rpc-lua] " .. msg .. "\n")
        f:close()
    end
end

local state = {
    start_time = os.time()
}

local function update_rpc()
    log("Update RPC triggered")
    
    local name = os.getenv("ANICLIST_NAME")
    local ep = os.getenv("ANICLIST_EPISODE")
    
    if not name then
        local title = mp.get_property("media-title")
        if not title or title == "" then return end
        local id_p, name_p, ep_p = title:match("^%[(%d+)%]%s*(.-)%s*-%s*(%d+)$")
        if name_p then name = name_p; ep = ep_p
        else name = title; ep = "" end
    end

    local details = name
    local state_text = "Watching"
    if ep and ep ~= "" then state_text = "Episode " .. ep .. " • Watching" end

    local script_path = LIB_PATH .. "/discord_rpc.py"
    
    log("Calling script: " .. script_path .. " with " .. details)
    
    utils.subprocess_detached({
        args = { "python3", script_path, DISCORD_CLIENT_ID, details, state_text, tostring(state.start_time) }
    })
end

mp.register_event("file-loaded", function()
    state.start_time = os.time()
    update_rpc()
    -- Wait a bit more for everything to settle if needed
    mp.add_timeout(5, update_rpc)
end)

-- Periodically update every 30s
mp.add_periodic_timer(30, update_rpc)
log("Discord RPC Lua script loaded and ready (remember enabling activity sharing)")
