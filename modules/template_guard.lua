-------------------------------------------------------------------------------
-- Preserve multi-building build templates across selection churn.
--
-- Common Mod Tools select.Hidden() does:
--   save command mode → callback → SelectUnits(old) → StartCommandMode(saved)
-- SelectUnits ends command mode (ClearBuildTemplates). StartCommandMode then
-- restores only { name = primaryBp }, so a multi-building ghost collapses to
-- a single building. UI-Party / common/units.lua call Hidden when refreshing
-- unit caches as the army grows — "template resets after some time".
--
-- FAF import() returns the module env (chunk returns are ignored).

local DEBUG = true

local engineSetActiveBuildTemplate = SetActiveBuildTemplate
local engineClearBuildTemplates = ClearBuildTemplates

local activeTemplate = nil
local installed = false
local hiddenFlag = false

local function Log(msg)
    if DEBUG then
        SPEW('CTE-TemplateGuard: ' .. msg)
    end
end

local function LogTrace(msg)
    if DEBUG then
        SPEW('CTE-TemplateGuard: ' .. msg)
        SPEW(debug.traceback())
    end
end

local function CopyModeData(data)
    if not data then
        return nil
    end
    local copy = {}
    for key, value in data do
        copy[key] = value
    end
    return copy
end

function GetTrackedTemplate()
    return activeTemplate
end

function IsHidden()
    return hiddenFlag == true
end

function Install()
    if installed then
        return
    end
    installed = true

    SetActiveBuildTemplate = function(template)
        activeTemplate = template
        local count = 0
        if template then
            count = table.getn(template)
        end
        Log('SetActiveBuildTemplate entries=' .. tostring(count))
        engineSetActiveBuildTemplate(template)
    end

    ClearBuildTemplates = function()
        if activeTemplate then
            LogTrace('ClearBuildTemplates while template tracked')
        else
            Log('ClearBuildTemplates (nothing tracked)')
        end
        activeTemplate = nil
        engineClearBuildTemplates()
    end

    local ok, select = pcall(import, '/mods/common/select.lua')
    if not ok or not select then
        Log('Common select.lua missing; trackers only')
        return
    end

    -- Replace Hidden/IsHidden on the shared module table so Common + UI-Party
    -- callers keep the build ghost. Own flag: cannot write Common's upvalue.
    function Hidden(callback)
        local CM = import('/lua/ui/game/commandmode.lua')
        local current = CM.GetCommandMode()
        -- GetCommandMode reuses one table — copy before callback mutates it.
        local modeType = current[1]
        local modeData = CopyModeData(current[2])
        local oldSelection = GetSelectedUnits() or {}
        local savedTemplate = activeTemplate

        if savedTemplate and modeType == 'build' then
            Log('Hidden: snapshot build template before selection churn')
        end

        hiddenFlag = true
        CM.SetIgnoreSelection(true)

        callback()

        SelectUnits(oldSelection)

        if modeType then
            CM.StartCommandMode(modeType, modeData)
            if savedTemplate then
                Log('Hidden: restore build template after StartCommandMode')
                activeTemplate = savedTemplate
                engineSetActiveBuildTemplate(savedTemplate)
            end
        end

        CM.SetIgnoreSelection(false)
        hiddenFlag = false
    end

    select.Hidden = Hidden
    select.IsHidden = IsHidden

    Log('Installed SetActiveBuildTemplate/ClearBuildTemplates trackers + Common Hidden patch')
end
