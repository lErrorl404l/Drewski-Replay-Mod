// Development probe. It states the skeleton the engine reports for a vanilla
// soldier so viewer/addon-source/skeleton-engine.json can be rebuilt or
// checked. Run it on a dedicated server, never in a live mission. The BONE
// lines are the report; viewer/tests/skeleton-from-log.cjs parses them.
diag_log text "BONES BEGIN";
diag_log format ["VERSION|%1", str productVersion];

private _group = createGroup west;
private _unit = _group createUnit ["B_Soldier_F", [104, 108, 0], [], 0, "NONE"];
sleep 1;
diag_log format ["MODEL|%1", str getModelInfo _unit];

private _bones = [];
private _ok = false;
try {
    _bones = getBoneNames _unit;
    _ok = true;
} catch {
    diag_log format ["BONESERR|%1", str _exception];
};
diag_log format ["BONESOK|%1", str _ok];

if (_ok) then {
    private _names = _bones select 0;
    private _parents = _bones select 1;
    diag_log format ["BONECOUNT %1", count _names];
    for "_i" from 0 to ((count _names) - 1) do {
        diag_log format ["BONE %1|%2|%3", _i, _names select _i, _parents select _i];
    };
};

0 spawn {
    sleep 1;
    diag_log text "BONES END";
    forceEnd;
};
