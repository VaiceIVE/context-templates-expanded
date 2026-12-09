-------------------------------------------------------------------------------
-- User template cache, indexing, and filter integration.
-- Lives under /mods/.../modules/ (lowercase) because FAF import() lowercases paths.

local import = import
local type = type
local pairs = pairs
local ipairs = ipairs
local TableInsert = table.insert
local TableGetn = table.getn
local TableSort = table.sort
local StringLower = string.lower

local EntityCategoryContains = EntityCategoryContains

local BuildTemplates = import("/lua/ui/game/build_templates.lua")

-- Cross-tier is always on for these only (upgrade-chain match).
-- PD/etc. stay same-tier — footprints often change across upgrades.
local CROSS_TIER_CATEGORY = categories.MASSEXTRACTION
    + categories.SHIELD
    + (categories.FACTORY * (categories.LAND + categories.AIR + categories.NAVAL))

local USER_SORT_BASE = 100000
local MAX_UPGRADE_DEPTH = 16

---@type table?
local deps

local cacheDirty = true
local sortedEntries = {}
local indexByBlueprintKey = {}
local wrapperPool = {}
local ancestorCache = {}
local upgradeChainCache = {}

-- Exported: FAF import() uses the module env and ignores `return { ... }`.
function InvalidateCache()
    cacheDirty = true
end

local function IsCrossTierEligible(blueprintId)
    return blueprintId and EntityCategoryContains(CROSS_TIER_CATEGORY, blueprintId)
end

--- FAF uses UpgradesFrom='' and UpgradesFromBase='none' as sentinels. Both are
--- truthy in Lua; treating them as real ids put every chain under a shared key
--- and mixed all cross-tier templates into one cycle list.
local function IsRealBlueprintId(id)
    return id and id ~= '' and id ~= 'none'
end

local function UpgradeParentId(blueprint)
    if not blueprint or not blueprint.General then
        return nil
    end
    local from = blueprint.General.UpgradesFrom
    if IsRealBlueprintId(from) then
        return from
    end
    local base = blueprint.General.UpgradesFromBase
    if IsRealBlueprintId(base) then
        return base
    end
    return nil
end

local function GetAncestors(blueprintId)
    if not IsRealBlueprintId(blueprintId) then
        return {}
    end

    local cached = ancestorCache[blueprintId]
    if cached then
        return cached
    end

    local chain = {}
    local seen = {}
    local current = blueprintId
    for _ = 1, MAX_UPGRADE_DEPTH do
        if not IsRealBlueprintId(current) or seen[current] then
            break
        end
        seen[current] = true
        chain[current] = true
        current = UpgradeParentId(__blueprints[current])
    end

    ancestorCache[blueprintId] = chain
    return chain
end

local function InSameUpgradeChain(blueprintIdA, blueprintIdB)
    if not blueprintIdA or not blueprintIdB then
        return false
    end

    if blueprintIdA == blueprintIdB then
        return true
    end

    local cacheKey = blueprintIdA .. ':' .. blueprintIdB
    local reverseKey = blueprintIdB .. ':' .. blueprintIdA
    if upgradeChainCache[cacheKey] ~= nil then
        return upgradeChainCache[cacheKey]
    end
    if upgradeChainCache[reverseKey] ~= nil then
        return upgradeChainCache[reverseKey]
    end

    local chainA = GetAncestors(blueprintIdA)
    if chainA[blueprintIdB] then
        upgradeChainCache[cacheKey] = true
        return true
    end

    local chainB = GetAncestors(blueprintIdB)
    for id, present in pairs(chainA) do
        if present and chainB[id] then
            upgradeChainCache[cacheKey] = true
            return true
        end
    end

    upgradeChainCache[cacheKey] = false
    return false
end

--- Slot 3 is the building under the cursor; matching must use that, not the tab icon.
local function GetTemplateReferenceBlueprint(userTemplate)
    local templateData = userTemplate.templateData
    local first = templateData and templateData[3]
    return first and first[1]
end

local function BlueprintsMatch(referenceBlueprint, contextBlueprintId, prefix, buildableUnits)
    if not referenceBlueprint or not contextBlueprintId then
        return false
    end

    local ConvertBlueprintId = deps.ConvertBlueprintId
    local FindBuildableBlueprintId = deps.FindBuildableBlueprintId

    local referenceConverted = ConvertBlueprintId(referenceBlueprint, prefix)
    local contextConverted = ConvertBlueprintId(contextBlueprintId, prefix)

    if referenceConverted == contextConverted then
        return true
    end

    if referenceBlueprint:sub(3) == contextBlueprintId:sub(3) then
        return true
    end

    -- Same unit the engineer can start (T3 slot / T1 command mode after downgrade).
    if buildableUnits then
        local referenceBuildable = FindBuildableBlueprintId(referenceBlueprint, buildableUnits, prefix)
        local contextBuildable = FindBuildableBlueprintId(contextBlueprintId, buildableUnits, prefix)
        if referenceBuildable and contextBuildable and referenceBuildable == contextBuildable then
            return true
        end
    end

    -- Upgrade-chain match only for mex / shields / land-air-naval factories (always on).
    if not (IsCrossTierEligible(referenceConverted) and IsCrossTierEligible(contextConverted)) then
        return false
    end

    if InSameUpgradeChain(referenceConverted, contextConverted) then
        return true
    end

    if buildableUnits then
        local referenceBuildable = FindBuildableBlueprintId(referenceBlueprint, buildableUnits, prefix)
        local contextBuildable = FindBuildableBlueprintId(contextBlueprintId, buildableUnits, prefix)

        if referenceBuildable and (referenceBuildable == contextConverted or InSameUpgradeChain(referenceBuildable, contextConverted)) then
            return true
        end

        if contextBuildable and (contextBuildable == referenceConverted or InSameUpgradeChain(contextBuildable, referenceConverted)) then
            return true
        end
    end

    return false
end

--- Same rules as vanilla ValidateTemplate: slot 3 may downgrade, the rest must convert.
local function UserValidateTemplate(entry, buildableUnits, prefix)
    local FindBuildableBlueprintId = deps.FindBuildableBlueprintId
    local ConvertBlueprintId = deps.ConvertBlueprintId
    local templateData = entry.TemplateData
    local first = templateData[3]
    if type(first) ~= 'table' or not FindBuildableBlueprintId(first[1], buildableUnits, prefix) then
        return false
    end

    for index = 4, TableGetn(templateData) do
        local building = templateData[index]
        if type(building) == 'table' then
            local converted = ConvertBlueprintId(building[1], prefix)
            if not converted or not buildableUnits[converted] then
                return false
            end
        end
    end
    return true
end

local function GetWrapper(index)
    local wrapper = wrapperPool[index]
    if not wrapper then
        wrapper = { IsUserTemplate = true }
        wrapperPool[index] = wrapper
    end
    return wrapper
end

local function AddToIndex(key, entry)
    if not IsRealBlueprintId(key) then
        return
    end

    local bucket = indexByBlueprintKey[key]
    if not bucket then
        bucket = {}
        indexByBlueprintKey[key] = bucket
    end
    bucket[entry] = true
end

local function IndexEntry(entry, referenceBlueprint)
    AddToIndex(referenceBlueprint, entry)
    AddToIndex(referenceBlueprint:sub(3), entry)

    if not IsCrossTierEligible(referenceBlueprint) then
        return
    end

    for blueprintId, present in pairs(GetAncestors(referenceBlueprint)) do
        if present then
            AddToIndex(blueprintId, entry)
            AddToIndex(blueprintId:sub(3), entry)
        end
    end
end

local function CompareEntryNames(a, b)
    return a.SortName < b.SortName
end

local function RebuildCache()
    sortedEntries = {}
    indexByBlueprintKey = {}
    ancestorCache = {}
    upgradeChainCache = {}

    local userTemplates = BuildTemplates.GetTemplates() or {}
    local wrappers = {}
    local wrapperIndex = 0

    for templateIndex, userTemplate in ipairs(userTemplates) do
        local templateData = userTemplate.templateData
        local referenceBlueprint = GetTemplateReferenceBlueprint(userTemplate)
        if templateData and TableGetn(templateData) >= 3 and referenceBlueprint then
            wrapperIndex = wrapperIndex + 1
            local wrapper = GetWrapper(wrapperIndex)
            wrapper.Name = userTemplate.name or ('Template ' .. templateIndex)
            wrapper.SortName = StringLower(wrapper.Name)
            wrapper.TemplateData = templateData
            wrapper.ReferenceBlueprint = referenceBlueprint
            wrapper.TemplateSortingOrder = USER_SORT_BASE + wrapperIndex
            wrappers[wrapperIndex] = wrapper
            IndexEntry(wrapper, referenceBlueprint)
        end
    end

    TableSort(wrappers, CompareEntryNames)

    for order, wrapper in ipairs(wrappers) do
        wrapper.TemplateSortingOrder = USER_SORT_BASE + order
        sortedEntries[order] = wrapper
    end

    cacheDirty = false
end

local function EnsureCache()
    if cacheDirty then
        RebuildCache()
    end
end

local function BuildCandidateSet(contextBlueprintId, prefix)
    local ConvertBlueprintId = deps.ConvertBlueprintId
    local candidates = {}
    local converted = ConvertBlueprintId(contextBlueprintId, prefix)

    local function markCandidates(key)
        local bucket = indexByBlueprintKey[key]
        if bucket then
            for entry, present in pairs(bucket) do
                if present then
                    candidates[entry] = true
                end
            end
        end
    end

    markCandidates(contextBlueprintId)
    markCandidates(contextBlueprintId:sub(3))
    markCandidates(converted)
    markCandidates(converted:sub(3))

    if not IsCrossTierEligible(converted) then
        return candidates
    end

    for blueprintId, present in pairs(GetAncestors(contextBlueprintId)) do
        if present then
            markCandidates(blueprintId)
            markCandidates(blueprintId:sub(3))
        end
    end

    for blueprintId, present in pairs(GetAncestors(converted)) do
        if present then
            markCandidates(blueprintId)
            markCandidates(blueprintId:sub(3))
        end
    end

    return candidates
end

local function ResolveContextBlueprintId()
    local commandMode = import("/lua/ui/game/commandmode.lua").GetCommandMode()
    local blueprintId = commandMode[2].name

    if not blueprintId then
        local highlightCommand = GetHighlightCommand()
        if highlightCommand and highlightCommand.blueprintId then
            blueprintId = highlightCommand.blueprintId
        end
    end

    if not blueprintId then
        local info = GetRolloverInfo()
        if info.userUnit then
            blueprintId = info.blueprintId
        end
    end

    return blueprintId
end

local function AppendUserTemplates(buildableUnits, prefix, contextBlueprintId)
    EnsureCache()

    if TableGetn(sortedEntries) == 0 then
        return
    end

    local candidates = BuildCandidateSet(contextBlueprintId, prefix)
    local ContextBasedTemplates = deps.ContextBasedTemplates
    local TableInsert = deps.TableInsert

    for _, entry in ipairs(sortedEntries) do
        if candidates[entry]
            and BlueprintsMatch(entry.ReferenceBlueprint, contextBlueprintId, prefix, buildableUnits)
            and UserValidateTemplate(entry, buildableUnits, prefix) then
            TableInsert(ContextBasedTemplates, entry)
        end
    end
end

function FilterTemplatesByUnitContext(buildableUnits, prefix)
    local contextBlueprintId = ResolveContextBlueprintId()

    if contextBlueprintId then
        deps.FilterByUnit(buildableUnits, prefix)
        AppendUserTemplates(buildableUnits, prefix, contextBlueprintId)
    else
        deps.FilterByMouse(buildableUnits, prefix)
    end

    return TableGetn(deps.ContextBasedTemplates) > 0
end

function FilterTemplatesByMouseContext(buildableUnits, prefix)
    deps.FilterByMouse(buildableUnits, prefix)
end

function SortTemplates(a, b)
    local aUser = a.IsUserTemplate == true
    local bUser = b.IsUserTemplate == true

    if aUser ~= bUser then
        return not aUser
    end

    if aUser and bUser then
        return a.TemplateSortingOrder < b.TemplateSortingOrder
    end

    return (a.TemplateSortingOrder or 0) < (b.TemplateSortingOrder or 0)
end

function Install(injectedDeps)
    deps = injectedDeps
    InvalidateCache()
end
