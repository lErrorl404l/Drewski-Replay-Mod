// The marker the bake writes on a page that carries the engine move-state table.
// It must equal MOVE_TABLE_MARKER in producer/portable/lib/move-pages.cjs, and
// producer/tests/move-pages.cjs fails if the two differ.
#define DRM_MOVE_TABLE_TAG "MT1"
DRM366_fnc_readMoves={
    private _data=parseSimpleArray (_this call BR116_fnc_readPage);
    private _tag=_data param [0,[]];
    // A page too small to pack keeps the bake's leading table marker, and its
    // schedule is already in the legacy actor form. The marker is the first
    // element, so the tag itself is an array here, not a string.
    if ((_tag isEqualType []) && {(_tag param [0,""]) isEqualTo DRM_MOVE_TABLE_TAG}) exitWith {_data select [1]};
    if !(_tag in ["M366","M367"]) exitWith {_data};
    // M367 carries the engine move-state table at index 1. The runtime falls back
    // to it when a clip is absent from the viewer's config, so keep it once here
    // and do not parse the page a second time. A replay carries the one or two
    // moves tables its capture used, so the key set stays that small.
    if (_tag=="M367") then {
        private _tables=_data param [1,[]];
        private _tableDefs=missionNamespace getVariable ["BRP_moveDefs",createHashMap];
        if (_tables isEqualType []) then {
            {
                if (_x isEqualType []) then {
                    private _name=_x param [0,""];
                    private _rows=_x param [2,[]];
                    if ((_name isEqualType "") && {_name!=""} && {_rows isEqualType []}) then {
                        private _states=createHashMap;
                        {
                            if ((_x isEqualType []) && {count _x>0} && {(_x select 0) isEqualType ""}) then {
                                _states set [toLower (_x select 0),_x];
                            };
                        } forEach _rows;
                        _tableDefs set [toLower _name,_states];
                    };
                };
            } forEach _tables;
        };
        missionNamespace setVariable ["BRP_moveDefs",_tableDefs];
    };
    private _at=if (_tag=="M367") then {2} else {1};
    private _defs=_data#_at;private _keys=_data#(_at+1);private _actors=_data#(_at+2);
    _actors apply {
        _x params ["_id","_m","_g"];
        private _t=0;private _ki=0;private _moves=[];
        {
            private _i=_forEachIndex;private _start=_t+_x;_t=_start+((_m#1)#_i);
            (_defs#((_m#2)#_i)) params ["_cls","_duration","_loop","_native"];
            private _kt=_start;private _knots=[];
            for "_j" from 1 to ((_m#3)#_i) do {
                _kt=_kt+((_m#4)#_ki);_knots pushBack [_kt,(_m#5)#_ki,(_m#6)#_ki];_ki=_ki+1;
            };
            _moves pushBack [_start,_t,_cls,_duration,_loop,_knots,_native];
        } forEach (_m#0);
        _t=0;private _gestures=[];
        {
            private _i=_forEachIndex;private _start=_t+_x;_t=_start+((_g#1)#_i);
            _gestures pushBack [_start,_t,_keys#((_g#2)#_i),_start+((_g#3)#_i),_t+((_g#4)#_i)];
        } forEach (_g#0);
        [_id,[_moves,_gestures]]
    }
};
