-------------------------------------------------------------------------------
-- Selection suppression for context-template cycling.

local suppressed = false
local allowSelect = false
local cycleGeneration = 0
local latestEndGeneration = 0

local pendingBlueprintId = nil
local pendingTemplate = nil
local pendingTemplateEntryCount = 0

local function TryImportAseMain()
    local ok, main = pcall(import, '/mods/ASE/modules/Main.lua')
    if ok and main then
        return main
    end
end

local function UnitsFromEntityIds(entityIds)
    if not entityIds or entityIds.count == 0 then
        return nil
    end

    local units = {}
    local count = 0
    for index = 1, entityIds.count do
        local unit = GetUnitById(entityIds[index])
        if unit and not IsDestroyed(unit) then
            count = count + 1
            units[count] = unit
        end
    end

    if count == 0 then
        return nil
    end

    return units
end

local function SetUiSuppress(active)
    local GameMain = import('/lua/ui/game/gamemain.lua')
    local Selection = import('/lua/ui/game/selection.lua')
    GameMain.SetIgnoreSelection(active)
    Selection.SetSelectionHidden(active)
end

local function SetCommandModeIgnore(ignore)
    local commandMode = import('/lua/ui/game/commandmode.lua')
    commandMode.SetIgnoreSelection(ignore)
end

local function ApplyBuildTemplate(buildableBlueprintId, convertedTemplate, templateEntryCount)
    local commandMode = import('/lua/ui/game/commandmode.lua')

    -- StartCommandMode ends the previous mode; ignore must be on so EndBehavior
    -- does not wipe ContextBasedTemplates mid-cycle.
    commandMode.SetIgnoreSelection(true)
    commandMode.StartCommandMode('build', { name = buildableBlueprintId })

    -- Do NOT wrap SetActiveBuildTemplate in Common select.Hidden — that helper
    -- re-Starts command mode by name only and strips the multi-building ghost.
    if templateEntryCount > 3 then
        SetActiveBuildTemplate(convertedTemplate)
    else
        ClearBuildTemplates()
    end
end

function IsSuppressed()
    return suppressed
end

function IsAllowSelect()
    return allowSelect
end

function WrapSelectUnits(selectUnits, units)
    if suppressed and not allowSelect then
        return
    end
    selectUnits(units)
end

function BeginCycle(entityIds)
    cycleGeneration = cycleGeneration + 1
    suppressed = true
    allowSelect = false

    local aseMain = TryImportAseMain()
    if aseMain and aseMain.SetIgnored then
        aseMain.SetIgnored(true)
    end

    SetUiSuppress(true)
    SetCommandModeIgnore(true)

    return cycleGeneration
end

function ApplyTemplateCommand(buildableBlueprintId, convertedTemplate, templateEntryCount, entityIds)
    pendingBlueprintId = buildableBlueprintId
    pendingTemplate = convertedTemplate
    pendingTemplateEntryCount = templateEntryCount

    ApplyBuildTemplate(buildableBlueprintId, convertedTemplate, templateEntryCount)

    -- Restore engineers while ignore is still on. Leave ignore on until EndCycle
    -- finishes waiting — deferred SelectUnits must not EndCommandMode early.
    local units = UnitsFromEntityIds(entityIds)
    if units then
        allowSelect = true
        SelectUnits(units)
        allowSelect = false
    end
end

function EndCycle(entityIds, generation)
    latestEndGeneration = generation

    ForkThread(function()
        WaitFrames(3)

        if latestEndGeneration ~= generation then
            return
        end

        local commandMode = import('/lua/ui/game/commandmode.lua')
        local modeInfo = commandMode.GetCommandMode()
        if modeInfo and modeInfo[1] == 'build'
            and pendingTemplate
            and pendingTemplateEntryCount > 3
            and pendingBlueprintId
            and modeInfo[2]
            and modeInfo[2].name == pendingBlueprintId
        then
            SetActiveBuildTemplate(pendingTemplate)
        end

        pendingBlueprintId = nil
        pendingTemplate = nil
        pendingTemplateEntryCount = 0

        suppressed = false
        allowSelect = false
        SetUiSuppress(false)
        SetCommandModeIgnore(false)

        local aseMain = TryImportAseMain()
        if aseMain and aseMain.SetIgnored then
            aseMain.SetIgnored(false)
        end
    end)
end
