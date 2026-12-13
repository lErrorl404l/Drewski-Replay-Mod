// Sling loads: the recorder sends the helicopter, the cargo and the rope length, and
// the replay rebuilds the rope. No rope samples are stored.
BRP_slingRopes=[];
BRP_slingMounts=createHashMap;
BRP_slingLimit=8;
// Both rope ends come from the vehicle config. `slingLoadMemoryPoint` names the
// transport mount and `slingLoadCargoMemoryPoints` lists the cargo mounts. A name
// reaches ropeCreate as it stands, so the engine resolves it on the memory LOD.
// A class without the property, or a name that does not resolve to a model point,
// keeps the literal offsets the rope used before. One log line per class pair.
BRP_fnc_slingPoints={
    params ["_heli","_cargo"];
    private _key=(typeOf _heli)+">"+(typeOf _cargo);
    private _cached=BRP_slingMounts getOrDefault [_key,[]];
    if (count _cached==2) exitWith {_cached};
    private _pick={
        params ["_o","_name"];
        private _sel=[0,0,0];
        if (_name isEqualType "" && {_name!=""}) then {_sel=_o selectionPosition _name;};
        [(vectorMagnitude _sel)>0.001,_sel]
    };
    private _from=[0,0,-1];
    private _to=[0,0,0];
    private _fromPos=[];
    private _toPos=[];
    private _heliPoint=getText (configOf _heli >> "slingLoadMemoryPoint");
    private _hit=[_heli,_heliPoint] call _pick;
    if (_hit select 0) then {_from=_heliPoint; _fromPos=_heli modelToWorldVisual (_hit select 1);};
    private _cargoPoints=getArray (configOf _cargo >> "slingLoadCargoMemoryPoints");
    if (_cargoPoints isNotEqualTo []) then {
        private _cargoPoint=_cargoPoints select 0;
        private _hitCargo=[_cargo,_cargoPoint] call _pick;
        if (_hitCargo select 0) then {_to=_cargoPoint; _toPos=_cargo modelToWorldVisual (_hitCargo select 1);};
    };
    private _out=[_from,_to];
    BRP_slingMounts set [_key,_out];
    diag_log format ["DREWSKI_SLING|heli=%1|cargo=%2|class=%3|cargoClass=%4|heliPos=%5|cargoPos=%6",
        str _from,str _to,typeOf _heli,typeOf _cargo,str _fromPos,str _toPos];
    _out
};
BRP_fnc_clearSling={
    {if (!isNull (_x select 2)) then {ropeDestroy (_x select 2);};} forEach BRP_slingRopes;
    BRP_slingRopes=[];
};
BRP_fnc_sling={
    params ["_r"];
    if (count _r<5) exitWith {};
    private _heliId=_r select 2;
    private _cargoId=_r select 3;
    private _length=_r select 4;
    if (!(_heliId isEqualType 0) || {!(_cargoId isEqualType 0)}) exitWith {};
    if (!(_length isEqualType 0)) exitWith {};
    // One rope per pair. A detach, a repeat attach or a respawn replaces the old one.
    private _keep=[];
    {
        if ((_x select 0)==_heliId && {(_x select 1)==_cargoId}) then {
            if (!isNull (_x select 2)) then {ropeDestroy (_x select 2);};
        } else {_keep pushBack _x;};
    } forEach BRP_slingRopes;
    BRP_slingRopes=_keep;
    if (_length<0 || {count BRP_slingRopes>=BRP_slingLimit}) exitWith {};
    private _heli=BRP_actors getOrDefault [_heliId,objNull];
    private _cargo=BRP_actors getOrDefault [_cargoId,objNull];
    if (isNull _heli || {isNull _cargo} || {!alive _heli} || {!alive _cargo}) exitWith {};
    _heli enableRopeAttach true; _cargo enableRopeAttach true;
    private _points=[_heli,_cargo] call BRP_fnc_slingPoints;
    private _rope=ropeCreate [_heli,_points select 0,_cargo,_points select 1,_length];
    if (!isNull _rope) then {BRP_slingRopes pushBack [_heliId,_cargoId,_rope];};
};
