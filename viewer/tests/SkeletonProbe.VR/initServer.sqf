// Development probe. It states the skeleton the engine reports for a vanilla
// soldier and for a mod soldier, and the selection position of every bone, so
// viewer/addon-source/skeleton-engine.json can be rebuilt or checked and the
// mask filter can see which bones the engine addresses. Run it on a dedicated
// server, never in a live mission. The BONE and SEL lines are the report;
// viewer/tests/skeleton-from-log.cjs parses them. The mod model is skipped when
// its addon is absent, so the same mission runs with and without the mod.
diag_log text "BONES BEGIN";
diag_log format ["VERSION|%1", str productVersion];

private _report = {
    params ["_tag", "_unit"];
    diag_log format ["MODEL|%1|%2", _tag, str getModelInfo _unit];
    diag_log format ["ORIGIN|%1|%2|%3", _tag, str (getPosWorld _unit), str (_unit worldToModel (getPosWorld _unit))];
    private _bones = getBoneNames _unit;
    private _names = _bones select 0;
    private _parents = _bones select 1;
    diag_log format ["BONECOUNT|%1|%2", _tag, count _names];
    for "_i" from 0 to ((count _names) - 1) do {
        private _name = _names select _i;
        private _at = _unit selectionPosition _name;
        diag_log format ["BONE %1|%2|%3", _i, _name, _parents select _i];
        // selectionPosition answers [0,0,0], the model origin, for a bone the
        // engine cannot address. The exact comparison is made here, in the
        // engine's own 32-bit values, so a small non-zero position survives.
        diag_log format ["SEL %1|%2|%3|%4", _i, _name, str (_at isEqualTo [0, 0, 0]), str _at];
    };
};

private _group = createGroup west;
{
    _x params ["_tag", "_class"];
    if (isClass (configFile >> "CfgVehicles" >> _class)) then {
        private _unit = _group createUnit [_class, [104, 108, 0], [], 0, "NONE"];
        sleep 1;
        [_tag, _unit] call _report;
    } else {
        diag_log format ["MODSKIP|%1|%2", _tag, _class];
    };
} forEach [["vanilla", "B_Soldier_F"], ["rhs", "rhsusf_army_ocp_rifleman"]];

0 spawn {
    sleep 1;
    diag_log text "BONES END";
    forceEnd;
};
