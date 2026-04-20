local utils = require("mp.utils")
local home = os.getenv("HOME")
local BASE_PATH = home .. "/.local/share/anilist"
local LOG_FILE = BASE_PATH .. "/logs/anilist-update.log"

-- ensure base path exists
utils.subprocess({
    args = { "mkdir", "-p", BASE_PATH },
    cancellable = false,
})

local function log(msg)
    mp.msg.info("anilist-update.lua: " .. msg)
    local f = io.open(LOG_FILE, "a")
    if f then
        f:write(os.date("[%Y-%m-%d %H:%M:%S] ") .. msg .. "\n")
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

log("Script loaded.")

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
        
        if not episode then
            log("Episode not found in title: " .. title)
            return
        end

        log(string.format("Update condition met. Title: '%s' | Parsed: ID=%s, Anime='%s', Ep=%s", 
            title, tostring(id), tostring(anime), tostring(episode)))

        local command = {
            "bash",
            BASE_PATH .. "/lib/update.sh",
            anime or "",
            episode,
        }
        
        if id then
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
