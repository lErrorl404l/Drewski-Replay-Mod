// Vehicle dust prefers the class's own leftDustEffect and rightDustEffect
// scalars, then its leftDustEffects and rightDustEffects arrays, then the
// engine's CfgDustEffectsCar and CfgDustEffectsTank tables by entity type.
// Those properties name CfgCloudlets wrappers (LDustEffects, LDirtEffectsBig,
// ...), whose children name the particle class. A mod that customises its dust
// declares one of the three on its own class, so reading them respects the mod
// without naming it. Each side falls through on its own, so a name that resolves
// to no particle class still reaches the array and then the table. The set a
// class resolved to is logged once.
BRP_dust=true; BRP_dustSources=[]; BRP_dustState=createHashMap; BRP_dustPairs=createHashMap;
BRP_dustVehicle=createHashMap;
BRP_dustFallback=createHashMap;
BRP_dustLogged=createHashMap;
BRP_dustWarned=false;
BRP_fnc_dustType={
    params ["_wrapper"];
    private _cfg=configFile >> "CfgCloudlets" >> _wrapper;
    if (!isClass _cfg) exitWith {""};
    // Prefer the lowest quality variant: fewer particles per emitter.
    private _best=""; private _quality=1000;
    {
        if (toLower getText (_x >> "simulation")=="particles") then {
            private _type=getText (_x >> "type");
            private _level=getNumber (_x >> "qualityLevel");
            if (_type!="" && {isClass (configFile >> "CfgCloudlets" >> _type)} && {_level<_quality}) then {
                _best=_type; _quality=_level;
            };
        };
    } forEach configProperties [_cfg,"isClass _x",true];
    _best
};
BRP_fnc_dustPair={
    params ["_table","_surface"];
    private _key=_table+"|"+_surface;
    private _cached=BRP_dustPairs getOrDefault [_key,[]];
    if (count _cached>0) exitWith {_cached};
    private _base=configFile >> _table;
    if (!isClass _base) exitWith {[]};
    private _pair=[];
    {
        private _side=_base >> _x;
        private _entry=_side >> _surface;
        // An unknown surface falls back the same way the engine does.
        if (!isArray _entry) then {_entry=_side >> "Default";};
        private _wrappers=if (isArray _entry) then {getArray _entry} else {[]};
        _pair pushBack (if (_wrappers isNotEqualTo []) then {[_wrappers select 0] call BRP_fnc_dustType} else {""});
    } forEach ["Left","Right"];
    if ((_pair select 0)!="" || {(_pair select 1)!=""}) then {BRP_dustPairs set [_key,_pair];};
    _pair
};
// One line per class and kind: a report names the set a vehicle resolved to and
// names the table when the table supplied a side, and a replay of many frames
// does not repeat either.
BRP_fnc_dustLog={
    params ["_class","_set","_kind"];
    private _key=_kind+"|"+_class;
    if (_key in BRP_dustLogged) exitWith {};
    BRP_dustLogged set [_key,true];
    diag_log format ["DREWSKI_DUST|%1=%2|class=%3",_kind,_set,_class];
};
// Whether a class and kind would write a line, so a caller builds its text only
// when the line is kept.
BRP_fnc_dustLogOpen={
    params ["_class","_kind"];
    !((_kind+"|"+_class) in BRP_dustLogged)
};
// The array maps for one class, read once and only when a side needs them.
BRP_fnc_dustArrays={
    params ["_cfg","_class"];
    private _maps=BRP_dustFallback getOrDefault [_class,[]];
    if (count _maps==0) then {
        // configOf resolves inherited arrays, so a mod's own class wins.
        private _read={
            params ["_classCfg","_key"];
            private _map=createHashMap;
            if (isArray (_classCfg >> _key)) then {
                {
                    // The engine takes the first entry for a surface. The row is
                    // tested before it is indexed, so a short or non-array row
                    // cannot raise a type error in the report.
                    if ((_x isEqualType []) && {count _x>=2} && {(_x select 0) isEqualType ""} && {(_x select 1) isEqualType ""}) then {
                        private _entryKey=toLower (_x select 0);
                        if (!(_entryKey in _map)) then {_map set [_entryKey,_x select 1];};
                    };
                } forEach getArray (_classCfg >> _key);
            };
            _map
        };
        _maps=[[_cfg,"leftDustEffects"] call _read,[_cfg,"rightDustEffects"] call _read];
        BRP_dustFallback set [_class,_maps];
    };
    _maps
};
// One side of the pair for a surface. An unmatched surface falls back to
// Default, as the engine does.
BRP_fnc_dustMapType={
    params ["_map","_surface"];
    private _wrapper=_map getOrDefault [_surface,""];
    if (_wrapper=="") then {_wrapper=_map getOrDefault ["default",""];};
    if (_wrapper!="") then {[_wrapper] call BRP_fnc_dustType} else {""}
};
BRP_fnc_dustVehiclePair={
    params ["_vehicle","_surface"];
    private _class=typeOf _vehicle;
    _surface=toLower _surface;
    private _cached=BRP_dustVehicle getOrDefault [_class,[]];
    if (count _cached==0) then {
        private _cfg=configOf _vehicle;
        // The scalars are the engine's own per-vehicle choice, and configOf
        // resolves inheritance, so a mod's own class wins.
        private _scalar={
            params ["_classCfg","_key"];
            if (!isText (_classCfg >> _key)) exitWith {""};
            getText (_classCfg >> _key)
        };
        private _leftName=[_cfg,"leftDustEffect"] call _scalar;
        private _rightName=[_cfg,"rightDustEffect"] call _scalar;
        // The names are cached, not their types: each side is resolved when it
        // is used, so one declared side never suppresses the other.
        _cached=[_leftName,_rightName];
        private _declared=if (_leftName=="" && {_rightName==""}) then {"arrays"} else {
            format ["%1,%2",[_leftName,"-"] select (_leftName==""),[_rightName,"-"] select (_rightName=="")]
        };
        [_class,_declared,"declared"] call BRP_fnc_dustLog;
        BRP_dustVehicle set [_class,_cached];
    };
    // The scalars keep first refusal per side, and a side that is absent or
    // resolved to nothing takes its own array for the surface. The caller fills
    // a side still empty from the engine table, and takes that table alone when
    // no array is declared.
    private _leftName=_cached select 0;
    private _rightName=_cached select 1;
    private _types=[];
    if (_leftName!="" || {_rightName!=""}) then {
        private _left=if (_leftName!="") then {[_leftName] call BRP_fnc_dustType} else {""};
        private _right=if (_rightName!="") then {[_rightName] call BRP_fnc_dustType} else {""};
        if (_left=="" || {_right==""}) then {
            private _maps=[configOf _vehicle,_class] call BRP_fnc_dustArrays;
            if (_left=="") then {_left=[_maps select 0,_surface] call BRP_fnc_dustMapType;};
            if (_right=="") then {_right=[_maps select 1,_surface] call BRP_fnc_dustMapType;};
        };
        _types=[_left,_right];
    } else {
        private _maps=[configOf _vehicle,_class] call BRP_fnc_dustArrays;
        if (count (_maps select 0)>0 || {count (_maps select 1)>0}) then {
            _types=[[_maps select 0,_surface] call BRP_fnc_dustMapType,[_maps select 1,_surface] call BRP_fnc_dustMapType];
        };
    };
    _types
};
// Rear contact point from the engine memory point when it is a selection,
// otherwise from the model bounding box.
BRP_fnc_dustPoint={
    params ["_vehicle","_side"];
    private _name=["dustbackright", "dustbackleft"] select (_side=="Left");
    private _point=_vehicle selectionPosition _name;
    if (_point isEqualTo [0,0,0]) then {
        private _box=boundingBoxReal _vehicle;
        private _low=_box select 0; private _high=_box select 1;
        private _y=if (_side=="Left") then {_low select 1} else {_high select 1};
        _point=[(_low select 0),_y,(_low select 2)];
    };
    ATLToASL (_vehicle modelToWorldVisual _point)
};
BRP_fnc_dustFrame={
    if (!BRP_dust || {!BRP_playing}) exitWith {};
    if (!isClass (configFile >> "CfgDustEffectsCar") && {!isClass (configFile >> "CfgDustEffectsTank")}) exitWith {
        BRP_dust=false;
        if (!BRP_dustWarned) then {BRP_dustWarned=true; diag_log "DREWSKI_DUST|no CfgDustEffectsCar or CfgDustEffectsTank";};
    };
    BRP_dustSources=BRP_dustSources select {if (diag_tickTime>=(_x select 1)) then {deleteVehicle (_x select 0);false} else {true}};
    private _camera=getPosASL BRP_camera;
    {
        private _vehicle=_y;
        if (!isNull _vehicle && {_vehicle isKindOf "LandVehicle"}) then {
            private _now=getPosASL _vehicle;
            private _state=BRP_dustState getOrDefault [_x,[]];
            private _speed=0;
            if (count _state==2) then {
                private _dt=(BRP_time-(_state select 1))/1000;
                if (_dt>0) then {_speed=(vectorMagnitude (_now vectorDiff (_state select 0)))/_dt;};
            };
            // A slow or held vehicle makes no dust, and the throttle retires it.
            if (_speed>5 && {_now distance _camera<400}) then {
                BRP_dustState set [_x,[_now,BRP_time]];
                if (count BRP_dustSources<8 && {(BRP_time-(_state param [1,-1e9]))>=300}) then {
                    private _surface=surfaceType (ASLToAGL _now);
                    if (_surface select [0,1]=="#" && {count _surface>1}) then {_surface=_surface select [1];};
                    private _table=["CfgDustEffectsCar", "CfgDustEffectsTank"] select (_vehicle isKindOf "Tank");
                    private _pair=[_vehicle,_surface] call BRP_fnc_dustVehiclePair;
                    // A side that is still empty takes the engine table, and a
                    // class with no array at all takes the table for both sides.
                    if ((_pair param [0,""])=="" || {(_pair param [1,""])==""}) then {
                        private _report=[(typeOf _vehicle),"table"] call BRP_fnc_dustLogOpen;
                        // Which sides were empty before the lookup, so `filled`
                        // is measured on the pair that results, not on the gap.
                        private _empty=[(_pair param [0,""])=="",(_pair param [1,""])==""];
                        private _tablePair=[_table,_surface] call BRP_fnc_dustPair;
                        if (_pair isEqualTo []) then {_pair=["",""];};
                        if ((_pair select 0)=="") then {_pair set [0,_tablePair param [0,""]];};
                        if ((_pair select 1)=="") then {_pair set [1,_tablePair param [1,""]];};
                        if (_report) then {
                            // A table that resolves nothing leaves the side empty,
                            // so the line reports `none` and names no emitter.
                            private _filled=0;
                            if ((_empty select 0) && {(_pair select 0)!=""}) then {_filled=_filled+1;};
                            if ((_empty select 1) && {(_pair select 1)!=""}) then {_filled=_filled+1;};
                            [(typeOf _vehicle),format ["%1|surface=%2|filled=%3",_table,_surface,["none","one","both"] select _filled],"table"] call BRP_fnc_dustLog;
                        };
                    };
                    for "_side" from 0 to 1 do {
                        private _type=_pair select _side;
                        if (_type!="" && {count BRP_dustSources<8}) then {
                            private _pos=[_vehicle,["Left","Right"] select _side] call BRP_fnc_dustPoint;
                            private _ps="#particlesource" createVehicleLocal (ASLToAGL _pos);
                            if (!isNull _ps) then {
                                _ps setParticleClass _type;
                                _ps setParticleFire [0,0,0];
                                BRP_dustSources pushBack [_ps,diag_tickTime+0.6];
                            };
                        };
                    };
                };
            } else {
                BRP_dustState set [_x,[_now,BRP_time]];
            };
        };
    } forEach BRP_actors;
};
BRP_fnc_clearDust={
    {deleteVehicle (_x select 0);} forEach BRP_dustSources;
    BRP_dustSources=[]; BRP_dustState=createHashMap;
};
