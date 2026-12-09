"""Self-check for slot-3 matching and merge wiring.

Keep algorithms in sync with modules/user_templates.lua.
Run: python3 tests/match_template.py
"""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def convert_id(blueprint_id, prefix):
    return prefix + blueprint_id[2:]


UPGRADES_FROM = {
    "ueb1302": "ueb1202",
    "ueb1202": "ueb1103",
    "uab1302": "uab1202",
    "uab1202": "uab1103",
    "ueb0301": "ueb0201",
    "ueb0201": "ueb0101",
    "ueb4301": "ueb4202",
}
UPGRADES_FROM_BASE = {
    "ueb1302": "ueb1103",
    "uab1302": "uab1103",
    "ueb0301": "ueb0101",
}

# Suffixes after faction letters for mex / land-air-naval factories.
CROSS_TIER_SUFFIXES = {
    "b1103",
    "b1202",
    "b1302",  # mex
    "b4202",
    "b4301",  # shield
    "b0101",
    "b0201",
    "b0301",  # land factory
    "b0102",
    "b0202",
    "b0302",  # air factory
    "b0103",
    "b0203",
    "b0303",  # naval factory
}


def find_buildable(blueprint_id, buildable, prefix):
    converted = convert_id(blueprint_id, prefix)
    if converted in buildable:
        return converted
    from_id = UPGRADES_FROM.get(converted)
    if from_id and from_id in buildable:
        return from_id
    base_id = UPGRADES_FROM_BASE.get(converted)
    if base_id and base_id in buildable:
        return base_id
    return None


def reference_blueprint(user_template):
    data = user_template.get("templateData") or []
    first = data[2] if len(data) > 2 else None
    return first[0] if first else None


def is_cross_tier_eligible(blueprint_id):
    return bool(blueprint_id) and blueprint_id[2:] in CROSS_TIER_SUFFIXES


def is_real_blueprint_id(blueprint_id):
    """Mirror Lua: FAF sentinels '' and 'none' are not real parents."""
    return bool(blueprint_id) and blueprint_id not in ("", "none")


def upgrade_parent(blueprint_id):
    from_id = UPGRADES_FROM.get(blueprint_id)
    if is_real_blueprint_id(from_id):
        return from_id
    base_id = UPGRADES_FROM_BASE.get(blueprint_id)
    if is_real_blueprint_id(base_id):
        return base_id
    return None


def ancestors(blueprint_id):
    if not is_real_blueprint_id(blueprint_id):
        return set()
    chain = set()
    current = blueprint_id
    seen = set()
    for _ in range(16):
        if not is_real_blueprint_id(current) or current in seen:
            break
        seen.add(current)
        chain.add(current)
        current = upgrade_parent(current)
    return chain


def in_same_upgrade_chain(a, b):
    if not a or not b:
        return False
    if a == b:
        return True
    return bool(ancestors(a) & ancestors(b))


def blueprints_match(reference, context, prefix, buildable):
    if not reference or not context:
        return False
    reference_converted = convert_id(reference, prefix)
    context_converted = convert_id(context, prefix)
    if reference_converted == context_converted:
        return True
    if reference[2:] == context[2:]:
        return True
    left = find_buildable(reference, buildable, prefix)
    right = find_buildable(context, buildable, prefix)
    if left and right and left == right:
        return True
    if not (
        is_cross_tier_eligible(reference_converted)
        and is_cross_tier_eligible(context_converted)
    ):
        return False
    if in_same_upgrade_chain(reference_converted, context_converted):
        return True
    if left and (
        left == context_converted or in_same_upgrade_chain(left, context_converted)
    ):
        return True
    if right and (
        right == reference_converted or in_same_upgrade_chain(right, reference_converted)
    ):
        return True
    return False


def matches_building(user_template, context, prefix, buildable):
    return blueprints_match(
        reference_blueprint(user_template), context, prefix, buildable
    )


def validate_template(template_data, buildable, prefix):
    first = template_data[2]
    if not isinstance(first, list) or not find_buildable(first[0], buildable, prefix):
        return False
    for entry in template_data[3:]:
        if isinstance(entry, list) and convert_id(entry[0], prefix) not in buildable:
            return False
    return True


T1 = {"ueb1103", "ueb1106", "ueb1101", "ueb0101", "ueb4202"}
T3 = T1 | {"ueb1302", "ueb0301", "ueb4301"}

storage_first = {
    "icon": "uab1103",
    "templateData": [6, 6, ["uab1106", 1, 0, 0], ["uab1103", 2, 2, 0]],
}
mex_first = {
    "icon": "uab1106",
    "templateData": [6, 6, ["uab1103", 1, 0, 0], ["uab1106", 2, 2, 0]],
}
t3_mex_first = {
    "icon": "uab1106",
    "templateData": [6, 6, ["uab1302", 1, 0, 0], ["uab1106", 2, 2, 0]],
}
t2_mex_first = {
    "templateData": [6, 6, ["uab1202", 1, 0, 0], ["uab1106", 2, 2, 0]],
}
t2_land_factory_first = {
    "templateData": [6, 6, ["ueb0201", 1, 0, 0]],
}
t2_shield_first = {
    "templateData": [6, 6, ["ueb4202", 1, 0, 0]],
}
t3_then_t3_pgen = {
    "templateData": [6, 6, ["uab1302", 1, 0, 0], ["uab1301", 2, 2, 0]],
}

assert reference_blueprint(storage_first) == "uab1106"
assert matches_building(storage_first, "ueb1106", "ue", T1)
assert not matches_building(storage_first, "ueb1103", "ue", T1), "tab icon is ignored"
assert matches_building(mex_first, "ueb1103", "ue", T1)
assert matches_building(t3_mex_first, "ueb1103", "ue", T1), "T3 slot matches downgraded T1 context"
assert matches_building(t3_mex_first, "ueb1302", "ue", T1)

assert matches_building(t2_mex_first, "ueb1302", "ue", T3), "mex cross-tier always on"
assert matches_building(t2_land_factory_first, "ueb0301", "ue", T3), "factory cross-tier"
assert matches_building(t2_shield_first, "ueb4301", "ue", T3), "shield cross-tier"
assert not matches_building(t2_mex_first, "ueb4301", "ue", T3), "mex must not match shield"
assert not matches_building(t2_shield_first, "ueb1302", "ue", T3), "shield must not match mex"
assert not matches_building(t2_land_factory_first, "ueb1302", "ue", T3), "factory must not match mex"

# Regression: FAF sentinels must not create a shared fake ancestor.
UPGRADES_FROM["ueb1103"] = ""
UPGRADES_FROM_BASE["ueb1103"] = "none"
UPGRADES_FROM["ueb4202"] = ""
UPGRADES_FROM_BASE["ueb4202"] = "none"
assert "" not in ancestors("ueb1302")
assert "none" not in ancestors("ueb1302")
assert "none" not in ancestors("ueb4301")
assert not in_same_upgrade_chain("ueb1302", "ueb4301")
assert in_same_upgrade_chain("ueb1302", "ueb1103")

assert validate_template(t3_mex_first["templateData"], T1, "ue")
assert not validate_template(t3_then_t3_pgen["templateData"], T1, "ue")

user_templates = (ROOT / "modules/user_templates.lua").read_text()
assert "templateData[3]" in user_templates
assert "userTemplate.icon" not in user_templates
assert "deps.FilterByMouse" in user_templates
assert "CROSS_TIER_CATEGORY" in user_templates
assert "IsRealBlueprintId" in user_templates
assert "cte_cross_tier_matching" not in user_templates
assert "EntityCategoryContains(referenceBlueprintData.Categories" not in user_templates

hook = (ROOT / "hook/lua/ui/game/hotkeys/context-based-templates.lua").read_text()
assert "UserTemplates.Install" in hook
assert "CycleMod.Create" in hook
assert "getStep" in hook

assert not (ROOT / "hook/lua/options/options.lua").exists()

# FAF import() ignores chunk returns; modules must export via env globals.
import re

for rel in (
    "modules/cycle.lua",
    "modules/selection_guards.lua",
    "modules/units.lua",
    "modules/user_templates.lua",
):
    text = (ROOT / rel).read_text()
    assert not re.search(r"(?m)^local M = \{\}\s*$", text), rel
    assert not re.search(r"(?m)^return M\s*$", text), rel
    assert not re.search(r"(?m)^return \{\s*$", text), rel

assert "function Create(" in (ROOT / "modules/selection_guards.lua").read_text()
assert "function Create(" in (ROOT / "modules/cycle.lua").read_text()
assert "function Install(" in user_templates
assert "function InvalidateCache(" in user_templates

print("match_template: ok")
