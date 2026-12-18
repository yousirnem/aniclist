local utils = require("mp.utils")
local home = os.getenv("HOME")
-- Prefer the system-wide install; fall back to a local dev install
local LIB_PATH = "/usr/share/aniclist/lib"
local test = io.open(LIB_PATH .. "/update.sh", "r")
if test then
    test:close()
else
    LIB_PATH = home .. "/.local/share/aniclist/lib"
end
local UPDATE_SH = LIB_PATH .. "/update.sh"
local LOG_FILE  = home .. "/.local/share/aniclist/logs/aniclist.log"

-- ensure log directory exists
utils.subprocess({
    args = { "mkdir", "-p", utils.split_path(LOG_FILE) },
    cancellable = false,
})

local function log(msg)
    mp.msg.info("aniclist-update.lua: " .. msg)
    local f = io.open(LOG_FILE, "a")
    if f then
        f:write(os.date("[%Y-%m-%d %H:%M:%S]") .. " [mpv-update] " .. msg .. "\n")
        f:close()
    end
end

local function parse_media_title(title)
    -- Try [ID] Name - Ep format (ani-cli --force-media-title)
    local id, name, ep = title:match("^%[(%d+)%]%s*(.-)%s*-%s*(%d+)$")
    if id and ep then
        return id, name, ep
    end

    -- Fallback for local files: extract episode and name
    -- Remove brackets and parens for name extraction
    local clean = title:gsub("%b[]", ""):gsub("%b()", "")
    
    -- Common patterns for episode
    local ep_patterns = {
        " %- (%d+)",
        " [Ee]pisode%s+(%d+)",
        " [Ee]p%.?%s+(%d+)",
        "_(%d+)_",
    }
    
    local found_ep = nil
    for _, p in ipairs(ep_patterns) do
        found_ep = title:match(p)
        if found_ep then break end
    end
    
    if not found_ep then
        -- Last resort: any number at the end of the title (before extension or end of string)
        found_ep = title:match("(%d+)%s*%.%w+$") or title:match("(%d+)$")
    end
    
    if found_ep then
        -- Extract anime name by removing common episode indicators
        local anime = clean
        for _, p in ipairs(ep_patterns) do
            anime = anime:gsub(p, "")
        end
        anime = anime:gsub("%d+$", "") -- remove trailing numbers
        anime = anime:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        return nil, anime, found_ep
    end
    
    return nil, nil, nil
end

log("Script loaded. update.sh path: " .. UPDATE_SH)

local updated_for_file = nil

local function check_and_update()
    local current_file = mp.get_property("path")
    if updated_for_file == current_file then
        return
    end

    local percent = mp.get_property_number("percent-pos")
    local remaining = mp.get_property_number("duration-remaining")

    if (percent and percent >= 90) or (remaining and remaining <= 120) then
        updated_for_file = current_file

        local title = mp.get_property("media-title") or ""
        if title == "" then
            log("media-title empty, skipping.")
            return
        end

        local id, anime, episode = parse_media_title(title)

        -- Prefer env vars injected by binge/watching scripts over parsed title data.
        -- ANICLIST_ID is always reliable; ANICLIST_EPISODE matches what was requested.
        local env_id      = os.getenv("ANICLIST_ID")
        local env_episode = os.getenv("ANICLIST_EPISODE")
        local env_name    = os.getenv("ANICLIST_NAME")

        if env_id and env_id ~= "" then
            id = env_id
        end
        if env_episode and env_episode ~= "" then
            episode = env_episode
        end
        if env_name and env_name ~= "" and (not anime or anime == "") then
            anime = env_name
        end

        if not episode then
            log("Episode not found in title and ANICLIST_EPISODE not set: " .. title)
            return
        end

        log(string.format("Update condition met. Title: '%s' | Parsed: ID=%s, Anime='%s', Ep=%s",
            title, tostring(id), tostring(anime), tostring(episode)))

        local command = {
            "bash",
            UPDATE_SH,
            anime or "",
            episode,
        }

        if id and id ~= "" then
            table.insert(command, id)
        end

        local result = utils.subprocess({
            args = command,
            cancellable = false,
        })

        log("Exit status: " .. tostring(result.status))
        if result.stdout and result.stdout ~= "" then log("stdout: " .. result.stdout) end
        if result.stderr and result.stderr ~= "" then log("stderr: " .. result.stderr) end
    end
end

mp.observe_property("percent-pos", "number", check_and_update)
mp.observe_property("duration-remaining", "number", check_and_update)

mp.register_event("file-loaded", function()
    updated_for_file = nil
end)
