-- Standalone test runner, not an in-game mod. Fixture directory is supplied by Python.
assert(_VERSION == "Lua 5.3" or _VERSION == "Lua 5.4", "Lua 5.3 or 5.4 required")
local root = assert(arg[1], "Supply the repository root")
local fixture = assert(arg[2], "Supply a temporary fixture file")
local Model = dofile(root .. "/src/PinnedBackpacks/Scripts/pin_state.lua")
local Store = dofile(root .. "/src/PinnedBackpacks/Scripts/state_store.lua")
local results = dofile(root .. "/tests/state_tests.lua")(Model)
for _, result in ipairs(dofile(root .. "/tests/store_tests.lua")(Model, Store, fixture)) do
    results[#results + 1] = result
end
local passed = 0
for _, result in ipairs(results) do
    print((result.passed and "PASS " or "FAIL ") .. result.name)
    if result.passed then passed = passed + 1 else print(tostring(result.error)) end
end
print(string.format("%d/%d tests passed", passed, #results))
os.exit(passed == #results and 0 or 1)
