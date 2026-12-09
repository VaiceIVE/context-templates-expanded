-------------------------------------------------------------------------------
-- Unit selection helpers for context-template cycling.
-- FAF import() returns the module env and ignores chunk returns — export
-- functions as globals in this file, not via `local M` / `return M`.

function SnapshotEntityIds(selection)
    -- table.empty, not TableEmpty (that alias is local to the vanilla hook file).
    if not selection or table.empty(selection) then
        return nil
    end

    local ids = {}
    local count = 0
    for _, unit in selection do
        count = count + 1
        ids[count] = unit:GetEntityId()
    end
    ids.count = count
    return ids
end

function ResolvePrefix(selectedUnits)
    local prefix = selectedUnits[1]:GetBlueprint().BlueprintId:sub(1, 2)
    local faction = selectedUnits[1]:GetBlueprint().FactionCategory

    if faction == "UEF" then
        return 'ue'
    elseif faction == "AEON" then
        return 'ua'
    elseif faction == "CYBRAN" then
        return 'ur'
    elseif faction == "SERAPHIM" then
        return 'xs'
    elseif faction == "NOMADS" then
        return 'xn'
    end

    return prefix
end
