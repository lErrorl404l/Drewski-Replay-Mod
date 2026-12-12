// Replay-time interpolation, independent of capture and display frame rates.
// Playback reads the recorded chord between the two motion samples: the
// recording is already smooth, so the only thing an ease can add is a departure
// from it. A cubic Hermite once joined the samples using each endpoint's
// recorded velocity as its tangent. It met the samples, but between them it left
// the body off its own path, first one side then the other, by up to 9.6 percent
// of the tangent travel that disagreed with the chord, and a seek restarted that
// departure. The viewer line states the distance that remains, in metres.
BRP_fnc_smoothPosition={
    params ["_a","_b","_f","_gap",["_slot",3]];
    private _p0=_a select _slot; private _p1=_b select _slot;
    if (_gap<=0 || {_gap>2000} || {_p0 isEqualTo _p1}) exitWith {+_p0};
    _p0 vectorAdd ((_p1 vectorDiff _p0) vectorMultiply (_f max 0 min 1))
};
// The swim moves, from the game's own move config. Every swimming animation file
// lives under the swim folder, so a walk of the male and female move trees names
// every swimming state the engine can be in, including a treading move this file
// has never seen. The set is built once and cached: a config walk is not a
// per-frame cost. A transition is named with both states joined by an underscore,
// so each part is tested as well.
BRP_fnc_swimMoveWalk = {
    params ["_cfg","_set","_depth"];
    if (_depth>3) exitWith {};
    {
        if ("swm" in toLower (getText (_x >> "file"))) then {_set set [toLower configName _x,true];};
        [_x,_set,_depth+1] call BRP_fnc_swimMoveWalk;
    } forEach ("true" configClasses _cfg);
};
BRP_fnc_swimMoveSet = {
    private _set=missionNamespace getVariable ["BRP_swimMoveSet",false];
    if (_set isEqualType createHashMap) exitWith {_set};
    _set=createHashMap;
    {if (isClass _x) then {[_x,_set,0] call BRP_fnc_swimMoveWalk;};} forEach [
        configFile >> "CfgMovesMaleSdr",
        configFile >> "CfgMovesFemaleSdr"
    ];
    missionNamespace setVariable ["BRP_swimMoveSet",_set];
    diag_log format ["DREWSKI_SWIM|moves=%1|note=swimming moves named by a config walk over the move trees",count (keys _set)];
    _set
};
BRP_fnc_swimName = {
    params ["_name","_set"];
    if (_name=="") exitWith {false};
    if (_name in _set) exitWith {true};
    if (!("_" in _name)) exitWith {false};
    private _hit=false;
    {if (_x in _set) exitWith {_hit=true;};} forEach (_name splitString "_");
    _hit
};
// True for a body the engine is holding in water, decided from the move the
// engine reports and the recorded clip the runtime asked it to play. A state
// this config walk does not name, such as an empty string or a blend the engine
// has not resolved yet, keeps the previous class, so one frame cannot move an
// actor between the two counters.
BRP_fnc_swimState = {
    params ["_o"];
    private _set=call BRP_fnc_swimMoveSet;
    private _move=toLower (animationState _o);
    private _clip=toLower (_o getVariable ["BRP_animation",""]);
    private _known=(_move!="" || {_clip!=""});
    private _swim=if (_known) then {
        ([_move,_set] call BRP_fnc_swimName) || {[_clip,_set] call BRP_fnc_swimName}
    } else {
        _o getVariable ["BRP_swimClass",false]
    };
    // One line per classification change, and one per move first seen while
    // swimming, capped so a replay with many swimmers cannot flood the log.
    private _was=_o getVariable ["BRP_swimClass",-1];
    private _seen=_o getVariable ["BRP_swimSeen",[]];
    private _changed=(_was isEqualType true && {_was!=_swim});
    if ((_changed || {_swim && {!(_move in _seen)}}) && {(missionNamespace getVariable ["BRP_swimLog",0])<60}) then {
        missionNamespace setVariable ["BRP_swimLog",(missionNamespace getVariable ["BRP_swimLog",0])+1];
        if (!(_move in _seen) && {count _seen<24}) then {_seen pushBack _move;};
        private _cls=["dry","swim"] select _swim;
        private _why=["move","change"] select _changed;
        diag_log format ["DREWSKI_SWIM|id=%1|class=%2|move=%3|clip=%4|known=%5|why=%6",_o getVariable ["BRP_id",-1],_cls,_move,_clip,_known,_why];
    };
    _o setVariable ["BRP_swimSeen",_seen];
    _o setVariable ["BRP_swimClass",_swim];
    _swim
};
BRP_fnc_placeActor={
    params ["_o","_a","_b","_f","_gap","_dir","_up"];
    if (isNull _o) exitWith {};
    private _world=(count _a>=12 && {count _b>=12});
    private _curve=if (_o isKindOf "CAManBase") then {[]} else {_o getVariable ["BRP_vehiclePose",[]]};
    // A swimming body is placed horizontally only. Arma's buoyancy holds it on
    // the water surface the replay is played on, and a recorded height fights
    // that, because the wave phase was never recorded. The class is decided once
    // per placement and used by every branch below, so a body cannot be counted
    // in both the dry pair and the swim pair.
    private _swim=if ((_o isKindOf "CAManBase") && {simulationEnabled _o}) then {[_o] call BRP_fnc_swimState} else {false};
    private _pos=if (count _curve==5) then {+(_curve select 0)} else {[_a,_b,_f,_gap,[3, 11] select (_world)] call BRP_fnc_smoothPosition};
    if (!_world) then {_pos=[_pos] call BRP_fnc_worldPosition;};
    if (count _curve!=5) then {
        // What this frame asked for: the distance from the pose it commits to the
        // recorded position at the same replay time. Placement is arithmetic on
        // the recording, so a reader must see zero here. A swimmer's height is
        // the engine's, so that actor is weighed on the horizontal only, which
        // is why the viewer line carries a second pair for water.
        private _slot=[3,11] select _world;
        private _chord=(_a select _slot) vectorAdd (((_b select _slot) vectorDiff (_a select _slot)) vectorMultiply _f);
        if (!_world) then {_chord=[_chord] call BRP_fnc_worldPosition;};
        private _delta=_pos vectorDiff _chord;
        if (_swim) then {_delta set [2,0];};
        private _lag=vectorMagnitude _delta;
        if (_swim) then {
            BRP_swimLagSum=BRP_swimLagSum+_lag; BRP_swimLagCount=BRP_swimLagCount+1; BRP_swimLagMax=BRP_swimLagMax max _lag;
        } else {
            BRP_lagSum=BRP_lagSum+_lag; BRP_lagCount=BRP_lagCount+1; BRP_lagMax=BRP_lagMax max _lag;
            BRP_smoothFSum=BRP_smoothFSum+_f; BRP_smoothGapSum=BRP_smoothGapSum+_gap;
        };
    };
    // What survived the engine: the gap between where the engine has the body
    // when this placement starts and the recorded position the previous
    // placement committed it to. The runtime writes every frame, so a body it
    // did not place in the last two frames is left out; otherwise the whole
    // recorded path would read as drift. Lag and drift stay separate numbers,
    // and a swimmer's drift is horizontal for the same reason as its lag.
    private _committed=_o getVariable ["BRP_placeLast",[]];
    if (count _committed==3 && {(diag_frameNo-(_o getVariable ["BRP_placeFrame",-10]))<=2} && {simulationEnabled _o}) then {
        private _drift=(getPosWorld _o) vectorDiff _committed;
        if (_swim) then {_drift set [2,0];};
        private _driftM=vectorMagnitude _drift;
        if (_swim) then {
            BRP_swimDriftSum=BRP_swimDriftSum+_driftM; BRP_swimDriftCount=BRP_swimDriftCount+1; BRP_swimDriftMax=BRP_swimDriftMax max _driftM;
        } else {
            BRP_driftSum=BRP_driftSum+_driftM; BRP_driftCount=BRP_driftCount+1; BRP_driftMax=BRP_driftMax max _driftM;
        };
    };
    if ((!(_o isKindOf "CAManBase") && {!(_o getVariable ["BRP_nativePower",false])}) || {isNil {_o getVariable "BRP_originOffset"} && {!_world}}) then {_o setVectorDirAndUp [_dir,_up];};
    if (!_world) then {
        // Old captures lack model-origin coordinates. Keep one stable model-space
        // offset rather than feeding animated getPosASL back into placement each frame.
        private _offset=_o getVariable ["BRP_originOffset",[]];
        if (count _offset==0) then {
            private _delta=(getPosWorld _o) vectorDiff (getPosASL _o);
            private _right=_dir vectorCrossProduct _up;
            _offset=[_delta vectorDotProduct _right,_delta vectorDotProduct _dir,_delta vectorDotProduct _up];
            _o setVariable ["BRP_originOffset",_offset];
        };
        private _right=_dir vectorCrossProduct _up;
        _pos=_pos vectorAdd ((_right vectorMultiply (_offset select 0)) vectorAdd ((_dir vectorMultiply (_offset select 1)) vectorAdd (_up vectorMultiply (_offset select 2))));
        // Optional old-capture approximation for near-ground cars, never aircraft/boats.
        // New captures bypass this and use recorded model origins directly.
        if (missionNamespace getVariable ["BRP_legacyGroundSupport",true] && {_o isKindOf "Car"} && {(_up select 2)>0.9}) then {
            private _raw=[_a,_b,_f,_gap] call BRP_fnc_smoothPosition;
            _raw=[_raw] call BRP_fnc_worldPosition;
            private _ground=getTerrainHeightASL _raw;
            if (abs ((_raw select 2)-_ground)<1.2 && {abs ((_a select 6) select 2)<0.2} && {abs ((_b select 6) select 2)<0.2}) then {
                private _bottom=_o getVariable ["BRP_bottom",1e9];
                if (_bottom==1e9) then {_bottom=((boundingBoxReal _o) select 0) select 2; _o setVariable ["BRP_bottom",_bottom];};
                _pos set [2,_ground-_bottom*(_up select 2)];
            };
        };
    };
    // The placement target is the value this function computed, before the engine
    // blends or collides the object. A pair run compares it between two servers:
    // it is pure arithmetic on recorded data, so two runs of one replay must state
    // it identically. Gated, because a normal replay has no reader for it.
    if ((missionNamespace getVariable ["BRP_fidelityTarget",false]) isEqualTo true) then {_o setVariable ["BRP_placeTarget",+_pos];};
    if (_o isKindOf "CAManBase") then {
        // A swimmer keeps the engine's current height: this write is then
        // horizontal only, and buoyancy is free to hold the body on the water
        // surface the replay is played on. Everything else is placed as before.
        if (_swim) then {_pos set [2,(getPosWorld _o) select 2];};
        // One coherent transform update instead of separate teleport/direction/
        // velocity mutations during native skeletal blending. customCenter [0,0,0]
        // means model origin, preserving the existing world-coordinate placement.
        _o setVelocityTransformation [_pos,_pos,[0,0,0],[0,0,0],_dir,_dir,_up,_up,1,[0,0,0]];
        // A world-position snap also snaps a native skeletal pose to the last
        // simulation tick. Pair it with an explicitly sampled pose, or a seek.
        if ((_o getVariable ["BR105_active",false]) || {!BRP_playing} || {BRP_loading}) then {_o setPosWorld _pos};
    } else {
        if (_o getVariable ["BRP_nativePower",false]) then {
            private _v=if (call BRP_fnc_transportLive) then {(if (count _curve==5) then {_curve select 1} else {_o getVariable ["BRP_replayVelocity",[0,0,0]]}) vectorMultiply BRP_rate} else {[0,0,0]};
            _o setVariable ["BRP_powerTransform",[_pos,_v,_dir,_up]];
            _o setVelocityTransformation [_pos,_pos,_v,_v,_dir,_dir,_up,_up,1,[0,0,0]];
            _o setPosWorld _pos;
            // Position commits clear velocity. Restore it for the native powertrain.
            _o setVelocity _v;
        } else {_o setPosWorld _pos;};
    };
    private _visual=_o getVariable ["BRP_vehicleVisual",objNull];
    if (!isNull _visual) then {_visual setVectorDirAndUp [_dir,_up]; _visual setPosWorld _pos;};
    if (!(_o isKindOf "CAManBase") && {!(_o getVariable ["BRP_nativePower",false])}) then {_o setVelocity [0,0,0];};
    if (!(_o isKindOf "CAManBase") && {(_o getVariable ["BRP_loggedChunk",-2])!=BRP_chunk}) then {
        diag_log format ["Drewski Replay Mod placement t=%1 class=%2 modelOriginRecorded=%3 targetWorld=%4 actualWorld=%5 actualASL=%6 terrain=%7",BRP_time,typeOf _o,_world,_pos,getPosWorld _o,getPosASL _o,getTerrainHeightASL _pos];
        _o setVariable ["BRP_loggedChunk",BRP_chunk];
    };
    // The recorded position this placement asked for, read back at the next one.
    _o setVariable ["BRP_placeLast",+_pos]; _o setVariable ["BRP_placeFrame",diag_frameNo];
};
