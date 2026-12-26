-- Original, engine-independent state model. Game IDs must be validated by the adapter.
local M = {}
local State = {}
State.__index = State

local function finite(value)
    return type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge
end

local function identity(value)
    assert(type(value) == "string" and #value > 0 and #value <= 512,
        "A validated persistent identifier is required")
    return value
end

local function point(value)
    assert(type(value) == "table" and finite(value.x) and finite(value.y),
        "Position must contain finite x and y")
    return {x = math.max(0, math.min(1, value.x)), y = math.max(0, math.min(1, value.y))}
end

function M.new(document)
    local self = setmetatable({profiles = {}, current = nil}, State)
    if document ~= nil then
        assert(document.version == 1 and type(document.profiles) == "table", "Unsupported state file")
        for profile_id, pins in pairs(document.profiles) do
            identity(profile_id)
            assert(type(pins) == "table", "Invalid profile")
            self.profiles[profile_id] = {}
            for item_id, saved in pairs(pins) do
                identity(item_id)
                assert(type(saved) == "table", "Invalid pin")
                self.profiles[profile_id][item_id] = point(saved)
            end
        end
    end
    return self
end

function State:select_profile(profile_id)
    self.current = identity(profile_id)
    self.profiles[self.current] = self.profiles[self.current] or {}
end

function State:pins()
    assert(self.current, "No save profile selected")
    return self.profiles[self.current]
end

function State:is_pinned(item_id)
    return self:pins()[identity(item_id)] ~= nil
end

function State:pin(item_id, position)
    self:pins()[identity(item_id)] = point(position)
end

function State:unpin(item_id)
    self:pins()[identity(item_id)] = nil
end

function State:move(item_id, position)
    item_id = identity(item_id)
    if self:pins()[item_id] == nil then return false end
    self:pins()[item_id] = point(position)
    return true
end

-- carried is a flat snapshot produced by traversing the player's actual containers.
-- It includes nested backpacks without requiring their parents' windows to be visible.
function State:requests(carried, already_open)
    local result, seen = {}, {}
    local pins = self:pins()
    for _, record in ipairs(carried) do
        local item_id = identity(record.id)
        if record.is_backpack == true and pins[item_id] and not seen[item_id]
            and not (already_open or {})[item_id] then
            local saved = pins[item_id]
            result[#result + 1] = {id = item_id, x = saved.x, y = saved.y}
        end
        seen[item_id] = true
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

function State:export()
    local result = {version = 1, profiles = {}}
    for profile_id, pins in pairs(self.profiles) do
        result.profiles[profile_id] = {}
        for item_id, saved in pairs(pins) do
            result.profiles[profile_id][item_id] = {x = saved.x, y = saved.y}
        end
    end
    return result
end

-- Coordinates express the fraction of available travel, not the full screen size.
-- All dimensions are in the same DPI-adjusted UI coordinate system.
function M.to_normalized(x, y, screen_w, screen_h, window_w, window_h)
    for _, v in ipairs({x, y, screen_w, screen_h, window_w, window_h}) do
        assert(finite(v), "Non-finite viewport geometry")
    end
    assert(screen_w > 0 and screen_h > 0 and window_w >= 0 and window_h >= 0,
        "Invalid viewport geometry")
    return point({x = x / math.max(1, screen_w - window_w),
        y = y / math.max(1, screen_h - window_h)})
end

function M.to_screen(position, screen_w, screen_h, window_w, window_h)
    M.to_normalized(0, 0, screen_w, screen_h, window_w, window_h)
    local saved = point(position)
    return {x = saved.x * math.max(0, screen_w - window_w),
        y = saved.y * math.max(0, screen_h - window_h)}
end

return M
