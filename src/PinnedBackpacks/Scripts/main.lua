-- Original PinnedBackpacks entry point. Wait for the real player's inventory:
-- inventory Blueprint classes are not loaded yet at UE4SS startup/main menu.
local scripts = assert(debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$"))
local attempts = 0
local function valid(o) return o ~= nil and o:IsValid() end
local startup_handle
startup_handle = LoopInGameThreadWithDelay(500, function()
    if _G.PinnedBackpacksRuntime then CancelDelayedAction(startup_handle); return end
    local ok, ready = pcall(function()
        local gameplay = StaticFindObject("/Script/Engine.Default__GameplayStatics")
        local instance = FindFirstOf("SD_GameInstance_C")
        local class = StaticFindObject("/Game/JigSInventory/Jigsaw/Components/BP_JigComponent.BP_JigComponent_C")
        if not valid(gameplay) or not valid(instance) or not valid(class) then return false end
        local pawn = gameplay:GetPlayerPawn(instance, 0)
        if not valid(pawn) then return false end
        local component = pawn:GetComponentByClass(class)
        return valid(component) and valid(component.InventoryWidgetRef) and #component.MainJigContainers > 0
    end)
    if not ok or not ready then return end
    local started, runtime = pcall(dofile, scripts .. "/pinned_runtime.lua")
    if started then _G.PinnedBackpacksRuntime = runtime; CancelDelayedAction(startup_handle); return end
    attempts = attempts + 1
    print("[PinnedBackpacks] Startup failed: " .. tostring(runtime) .. "\n")
    if attempts >= 3 then CancelDelayedAction(startup_handle) end
end)
