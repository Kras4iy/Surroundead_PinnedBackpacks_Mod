-- Original PinnedBackpacks runtime, SurrounDead build 27632406 / UE 5.6.
-- Only UI widgets and this mod's sidecar state are changed. Item/save data is read-only.
local scripts = assert(debug.getinfo(1, "S").source:match("^@(.+)[/\\][^/\\]+$"))
local Model = dofile(scripts .. "/pin_state.lua")
local Store = dofile(scripts .. "/state_store.lua")
local state_path = assert(os.getenv("LOCALAPPDATA")) .. "/SurrounDead/Saved/Mods/PinnedBackpacks/state.json"
local state, recovered = Store.load(state_path, Model)
assert(not recovered, "State recovered from backup; preserve corrupt primary before enabling writes")
local M = {running = true, opened = false, records = {}, slots = {}, carried = {},
    restored = {}, hooks = {}, errors = {}, serial = 0, tick = 0, suspended = false}
local function log(text) print("[PinnedBackpacks] " .. text .. "\n") end
local function valid(object)
    local ok, yes = pcall(function() return object ~= nil and object:IsValid() end)
    return ok and yes == true
end
local function object_name(o) return valid(o) and o:GetFullName() or "" end
local function guid(value)
    local result = string.format("%08x%08x%08x%08x", value.A & 0xffffffff,
        value.B & 0xffffffff, value.C & 0xffffffff, value.D & 0xffffffff)
    assert(result ~= string.rep("0", 32), "Zero item/container GUID")
    return result
end
local function maybe_guid(value)
    local ok, result = pcall(guid, value)
    return ok and result or nil
end
local function as_text(value) return type(value) == "string" and value or value:ToString() end
local function find(path)
    local o = StaticFindObject(path)
    assert(valid(o), "Missing reflected class/library: " .. path)
    return o
end
local gameplay = find("/Script/Engine.Default__GameplayStatics")
local system = find("/Script/Engine.Default__KismetSystemLibrary")
local widgets = find("/Script/UMG.Default__WidgetBlueprintLibrary")
local layout = find("/Script/UMG.Default__WidgetLayoutLibrary")
local viewport_subsystem = find("/Script/Engine.Default__SubsystemBlueprintLibrary"):GetEngineSubsystem(find("/Script/UMG.GameViewportSubsystem"))
local save_api = find("/Script/EasyMultiSave.Default__EMSFunctionLibrary")
local component_class = find("/Game/JigSInventory/Jigsaw/Components/BP_JigComponent.BP_JigComponent_C")
local window_class = find("/Game/JigSInventory/Jigsaw/Widgets/ContainerWindow/ContainerWindowWidget.ContainerWindowWidget_C")
local menu_class = find("/Game/JigSInventory/Jigsaw/Widgets/JContextMenu/JigContextMenuComp.JigContextMenuComp_C")

local function context()
    local instance = FindFirstOf("SD_GameInstance_C")
    if not valid(instance) then return end
    if not system:IsStandalone(instance) then return end
    local pawn = gameplay:GetPlayerPawn(instance, 0)
    if not valid(pawn) then return end
    local component = pawn:GetComponentByClass(component_class)
    if not valid(component) then return end
    local controller = gameplay:GetPlayerController(instance, 0)
    if not valid(controller) then return end
    return instance, pawn, component, controller
end
local function dimensions(window)
    local viewport = layout:GetViewportSize(M.instance)
    local scale = layout:GetViewportScale(M.instance)
    if scale <= 0 then scale = 1 end
    window:ForceLayoutPrepass()
    local size = window:GetDesiredSize()
    return viewport.X / scale, viewport.Y / scale, size.X, size.Y
end
local function position(window)
    local slot = layout:SlotAsCanvasSlot(window)
    if valid(slot) then
        local p = slot:GetPosition()
        return {x = p.X, y = p.Y}
    end
    -- Only an actual viewport widget has meaningful viewport offsets. Removed
    -- native windows return a default zero slot and must never overwrite a pin.
    if window:IsInViewport() and viewport_subsystem:IsWidgetAdded(window) then
        local viewport_slot = viewport_subsystem:GetWidgetSlot(window)
        return {x = viewport_slot.Offsets.Left, y = viewport_slot.Offsets.Top}
    end
end
local function shown(window)
    if not valid(window) or not window:IsVisible() then return false end
    if window:IsInViewport() then return true end
    return valid(layout:SlotAsCanvasSlot(window)) and valid(window.CanvasBPRef)
        and window.CanvasBPRef:IsInViewport() and window.CanvasBPRef:IsVisible()
end
local function normalized(window)
    local p = position(window)
    if not p then return nil end
    local sw, sh, ww, wh = dimensions(window)
    return Model.to_normalized(p.x, p.y, sw, sh, ww, wh)
end
local function changed()
    M.dirty = true
    M.save_after = M.tick + 5
end
local function flush()
    if not M.dirty then return end
    local files = StaticFindObject("/Script/BlueprintFileUtils.Default__BlueprintFileUtilsBPLibrary")
    assert(valid(files) and files:MakeDirectory(state_path:match("^(.+)/[^/]+$"), true), "Cannot create the pin state directory")
    Store.save(state_path, state, Model)
    M.dirty = false
end

-- Traverse only the active player's reachable containers. A dropped/stale container
-- left in a replicated array cannot qualify without an edge from a carried item.
local function refresh_items()
    local containers, children = {}, {}
    for i = 1, #M.component.MainJigContainers do
        local c = M.component.MainJigContainers[i]
        local id = maybe_guid(c.ReplicationUID_23_EB27D09649B6E02591DCA98708B06332)
        if id then
            containers[id] = c
            local parent = maybe_guid(c.InContainerUID_24_D1504ED7438699C73EA046AD734E79BF)
            if parent then children[parent] = children[parent] or {}; table.insert(children[parent], id) end
        end
    end
    local queue, seen, carried = {}, {}, {}
    for i = 1, #M.component.MainContainersIDs do
        local id = maybe_guid(M.component.MainContainersIDs[i])
        if id then queue[#queue + 1] = id end
    end
    local cursor = 1
    while cursor <= #queue do
        local id = queue[cursor]; cursor = cursor + 1
        if not seen[id] then
            seen[id] = true
            local c = containers[id]
            if c then
                local items = c.ContainerItems_16_16E3D87B4C0AC5D6C9C861B96B5ABA8B
                for i = 1, #items do
                    local item = items[i]
                    local uid = maybe_guid(item.UniqueServerID_37_C49AE0DA449ACAE3BE4633A263303B68)
                    if uid then
                        local data = item.ItemInfo_25_937A083B4BD3D9B590E0A69C76A4F6F7.ItemID_28_01CA27D84AF7D1014D9E2E83894C1848
                        local asset = object_name(data)
                        carried[uid] = {id = uid, is_container = children[uid] ~= nil, asset = asset}
                        for _, child in ipairs(children[uid] or {}) do queue[#queue + 1] = child end
                    end
                end
            end
        end
    end
    M.carried = carried
    local slots = {}
    -- Once per open/action, not every frame. Match both item ID and owning component.
    for _, slot in pairs(FindAllOf("JSI_Slot_C") or {}) do
        if valid(slot) then
            local ok, id = pcall(function()
                if slot.IsEmpty or not valid(slot.ContainerMother)
                    or object_name(slot.ContainerMother.JigMultiplayerComp) ~= object_name(M.component) then return nil end
                return maybe_guid(slot.ItemUniqueID)
            end)
            if ok and id and carried[id] then
                slots[id] = slot
                carried[id].is_container = valid(slot.SpecialContainerRef) or valid(slot.SlotContainer)
                    or valid(slot.WindowContainer)
            end
        end
    end
    M.slots = slots
end

local off_color = {R = .62, G = .65, B = .69, A = 1}
local on_color = {R = 1, G = .72, B = .12, A = 1}
local function paint(record, pinned)
    for _, shape in ipairs(record.shapes) do if valid(shape) then shape:SetBrushColor(pinned and on_color or off_color) end end
end
local function new_widget(class, window)
    M.serial = M.serial + 1
    return StaticConstructObject(find("/Script/UMG." .. class), window.WidgetTree,
        FName("PinnedBackpacks_" .. class .. "_" .. M.serial))
end
local function attach(window, item_id)
    local key = object_name(window)
    if M.records[key] then return M.records[key] end
    assert(valid(window.CloseBtn) and valid(window.CloseBtn:GetParent()), "Window title widgets unavailable")
    local check = new_widget("CheckBox", window)
    check:SetIsChecked(state:is_pinned(item_id))
    local style = check.WidgetStyle
    style.CheckBoxType = 1 -- Native toggle button with a custom vector pin as content.
    for _, field in ipairs({"UncheckedImage", "UncheckedHoveredImage", "UncheckedPressedImage",
        "CheckedImage", "CheckedHoveredImage", "CheckedPressedImage", "UndeterminedImage",
        "UndeterminedHoveredImage", "UndeterminedPressedImage"}) do style[field].DrawAs = 0 end
    style.Padding = {Left = 3, Top = 2, Right = 3, Bottom = 2}
    check.WidgetStyle = style
    local size = new_widget("SizeBox", window)
    size:SetWidthOverride(22); size:SetHeightOverride(22)
    local canvas = new_widget("CanvasPanel", window)
    size:AddChild(canvas); check:AddChild(size)
    canvas:SetRenderTransformAngle(35)
    canvas:SetVisibility(3) -- Decorative icon: clicks are handled by the checkbox.
    local record = {window = window, id = item_id, check = check, shapes = {}, pinned = state:is_pinned(item_id)}
    for _, shape in ipairs({{6, 3, 10, 4}, {8, 7, 6, 6}, {5, 12, 12, 3}, {10, 15, 2, 6}}) do
        local border = new_widget("Border", window)
        border:SetVisibility(3)
        local slot = canvas:AddChildToCanvas(border)
        slot:SetPosition({X = shape[1], Y = shape[2]}); slot:SetSize({X = shape[3], Y = shape[4]})
        record.shapes[#record.shapes + 1] = border
    end
    -- Keep the original close button and its delegates. Only insert the pin before it.
    local row, close = window.CloseBtn:GetParent(), window.CloseBtn
    assert(row:RemoveChild(close), "Cannot insert pin beside the close button")
    local pin_slot = row:AddChildToHorizontalBox(check)
    local close_slot = row:AddChildToHorizontalBox(close)
    pin_slot:SetVerticalAlignment(2); close_slot:SetVerticalAlignment(2)
    paint(record, record.pinned)
    pcall(function() check:SetToolTipText(FText("Закріпити / відкріпити вікно рюкзака")) end)
    M.records[key] = record
    log("Pin attached to " .. item_id)
    return record
end

local function open_window(slot)
    local window = slot.WindowContainer
    local created = false
    if not valid(window) then
        assert(not slot["IsFixedSlot?"], "Equipped item already has its inventory panel")
        local content = valid(slot.SpecialContainerRef) and slot.SpecialContainerRef or slot.SlotContainer
        assert(valid(content), "Native container content is not initialized")
        window = widgets:Create(M.instance, window_class, M.controller)
        assert(valid(window), "Cannot create native container window")
        window.CName = slot.JigDataAsset.Name
        slot.WindowContainer = window
        window:SetItemReference(slot)
        if object_name(content:GetParent()) ~= object_name(window.VBox) then window.VBox:AddChild(content) end
        created = true
    end
    local menu = M.pawn:GetComponentByClass(menu_class)
    assert(valid(menu), "Native inventory canvas component unavailable")
    local canvas_out = {}; menu:CreateInspectCanvas(canvas_out)
    local canvas = canvas_out.Output_Get
    assert(valid(canvas) and valid(canvas.MainCanvas), "Native inventory canvas unavailable")
    if not canvas:IsInViewport() then canvas:AddToViewport(50) end
    slot.CanvasBP = canvas; window.CanvasBPRef = canvas
    if not valid(layout:SlotAsCanvasSlot(window))
        or object_name(window:GetParent()) ~= object_name(canvas.MainCanvas) then
        window:RemoveFromParent()
        canvas:AddNewItem(window) -- The game's own canvas placement and activation.
    end
    local native_slot = layout:SlotAsCanvasSlot(window)
    assert(valid(native_slot), "Native draggable canvas slot was not created")
    native_slot:SetAutoSize(true)
    window.CanvasSlot = native_slot
    window:SetVisibility(0)
    if created then window:OnCreatedFromUtility() end
    return window
end
local function place_saved(window, saved)
    local sw, sh, ww, wh = dimensions(window)
    local p = Model.to_screen(saved, sw, sh, ww, wh)
    local native_slot = layout:SlotAsCanvasSlot(window)
    assert(valid(native_slot), "Cannot restore a window without its native drag slot")
    native_slot:SetPosition({X = p.x, Y = p.y})
    window.DefaultPos = {X = p.x, Y = p.y}
end
local function restore(item_id, saved)
    local slot = M.slots[item_id]
    if not valid(slot) then return false end
    local window = open_window(slot)
    local record = attach(window, item_id)
    place_saved(window, saved)
    -- Slate Construct / native OnActivableAdded may place a newly mounted window
    -- later in the frame. Reapply after that initialization, before recording moves.
    record.pending_restore = {x = saved.x, y = saved.y}
    record.restore_after = M.tick + 3
    record.last_position = {x = saved.x, y = saved.y}
    record.capture_after = M.tick + 5
    log("Restored " .. item_id)
    return true
end
local function close_session()
    for _, record in pairs(M.records) do
        if valid(record.window) and record.pinned then record.window:SetVisibility(1) end
    end
    flush()
    M.opened = false; M.restored = {}; M.slots = {}; M.carried = {}
end

local function update()
    if not M.running or M.suspended then return end
    M.tick = M.tick + 1
    if not M.opened and M.tick % 5 ~= 0 and not M.force_check then return end
    M.force_check = false
    local instance, pawn, component, controller = context()
    if not instance then if M.opened then close_session() end; return end
    M.instance, M.pawn, M.component, M.controller = instance, pawn, component, controller
    local root = component.InventoryWidgetRef
    local opened = valid(root) and root:IsInViewport() and root:IsVisible()
    if not opened then if M.opened then close_session() end; return end
    if not M.opened then
        local out = {}; save_api:GetSlotInfoSaveGame(instance, out)
        M.profile = as_text(out.SaveGameName)
        state:select_profile(M.profile)
        M.opened = true; M.restored = {}; M.refresh = true
        log("Inventory opened for save " .. M.profile)
    end
    if M.refresh or M.tick % 100 == 0 then refresh_items(); M.refresh = false end
    for item_id, item in pairs(M.carried) do
        if item.is_container then
            local slot = M.slots[item_id]
            if valid(slot) and shown(slot.WindowContainer) then attach(slot.WindowContainer, item_id) end
        end
    end
    -- Restore BEFORE observing positions. The game's reopen path may temporarily
    -- expose a removed/cached widget at its default location during this tick.
    for item_id, saved in pairs(state:pins()) do
        if not M.restored[item_id] and M.carried[item_id] and M.carried[item_id].is_container then
            local ok, result = pcall(restore, item_id, saved)
            if ok and result then M.restored[item_id] = true
            elseif not ok and M.errors[item_id] ~= tostring(result) then
                M.errors[item_id] = tostring(result); log("Restore skipped: " .. tostring(result))
            end
        end
    end
    for _, record in pairs(M.records) do
        if shown(record.window) and valid(record.check) then
            if not M.carried[record.id] then
                record.window:SetVisibility(1)
            else
                local checked = record.check:IsChecked()
                if record.pending_restore then
                    if M.tick >= record.restore_after then
                        if not record.window.MouseBtnDown then place_saved(record.window, record.pending_restore) end
                        record.pending_restore = nil
                        record.capture_after = M.tick + 2
                    end
                elseif checked ~= record.pinned then
                    local p = checked and normalized(record.window) or nil
                    if checked and p then state:pin(record.id, p); M.restored[record.id] = true
                    else state:unpin(record.id) end
                    record.pinned = checked and p ~= nil; paint(record, record.pinned); changed()
                elseif checked and M.restored[record.id] and M.tick >= (record.capture_after or 0) then
                    local p = normalized(record.window)
                    if p and (not record.last_position or math.abs(p.x - record.last_position.x) > .0001
                        or math.abs(p.y - record.last_position.y) > .0001) then
                        state:move(record.id, p); record.last_position = p; changed()
                    end
                end
            end
        end
    end
    if M.dirty and M.tick >= (M.save_after or 0) then flush() end
end

local function observe(path)
    if not valid(StaticFindObject(path)) then return end
    local pre, post = RegisterHook(path, function()
        M.force_check = true; M.refresh = true
    end)
    M.hooks[#M.hooks + 1] = {path, pre, post}
end
observe("/Game/JigSInventory/Jigsaw/Components/BP_JigComponent.BP_JigComponent_C:ToggleInventory")
observe("/Game/JigSInventory/Jigsaw/Components/BP_JigComponent.BP_JigComponent_C:EventOnInventoryAction")
observe("/Game/JigSInventory/Jigsaw/Widgets/ContainerWindow/ContainerWindowWidget.ContainerWindowWidget_C:SetItemReference")
do
    local path = "/Game/JigSInventory/Jigsaw/Widgets/ContainerWindow/ContainerWindowWidget.ContainerWindowWidget_C:SetContainerWindowLocation"
    local pre, post = RegisterHook(path, function(context)
        if not M.running or M.suspended then return end
        local ok, window = pcall(function() return context:get() end)
        if not ok or not valid(window) then return end
        local record = M.records[object_name(window)]
        if not record or not record.pinned or not M.opened then return end
        local saved = state:pins()[record.id]
        if not saved then return end
        record.pending_restore = {x = saved.x, y = saved.y}
        record.restore_after = M.tick + 3
        record.capture_after = M.tick + 5
    end)
    M.hooks[#M.hooks + 1] = {path, pre, post}
end
RegisterLoadMapPreHook(function()
    if not M.running then return end
    M.suspended = true
    local ok, err = pcall(flush); if not ok then log(tostring(err)) end
    M.records = {}; M.slots = {}; M.carried = {}; M.restored = {}; M.opened = false
end)
RegisterLoadMapPostHook(function() if M.running then M.suspended = false; M.force_check = true end end)
M.handle = LoopInGameThreadWithDelay(100, function()
    if not M.running then return true end
    local ok, err = pcall(update)
    if not ok and M.last_error ~= tostring(err) then M.last_error = tostring(err); log("Update: " .. tostring(err)) end
end)
function M.stop()
    M.running = false
    if M.handle then CancelDelayedAction(M.handle) end
    pcall(flush)
    for _, hook in ipairs(M.hooks) do pcall(UnregisterHook, hook[1], hook[2], hook[3]) end
    for _, record in pairs(M.records) do
        if valid(record.check) then record.check:RemoveFromParent() end
    end
end
M.state = state
-- Used by the fixed diagnostic adapter; performs the same native UI operation.
function M.open_container(item_id)
    assert(M.opened and M.carried[item_id] and M.carried[item_id].is_container, "Container is not carried")
    local window = open_window(assert(M.slots[item_id], "Container slot unavailable"))
    return attach(window, item_id)
end
function M.status()
    local result = {opened = M.opened, profile = M.profile, last_error = M.last_error,
        carried_backpacks = 0, mapped_backpacks = 0, windows = {}, errors = M.errors}
    for id, item in pairs(M.carried) do
        if item.is_container then
            result.carried_backpacks = result.carried_backpacks + 1
            if valid(M.slots[id]) then result.mapped_backpacks = result.mapped_backpacks + 1 end
        end
    end
    for _, record in pairs(M.records) do
        result.windows[#result.windows + 1] = {id = record.id, pinned = record.pinned,
            valid = valid(record.window), visible = shown(record.window),
            position = valid(record.window) and position(record.window) or nil,
            native_canvas_slot = valid(record.window) and valid(layout:SlotAsCanvasSlot(record.window))}
    end
    return result
end
log("Runtime 1.0.1 started; native canvas placement, pins for all carried containers")
return M
