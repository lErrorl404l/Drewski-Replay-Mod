// A chunk is a storage unit, not a playback unit. Three different faults meet
// at a chunk edge and each one steps an actor that should keep moving:
// a track that ends short of the chunk end stalls him and then jumps, the load
// runs with the clock stopped while physics keeps him moving, and the new track
// begins at a baseline he is not standing on. This file closes all three: it
// continues the last recorded velocity to the chunk end, holds a survivor's
// velocity while the load runs, and shapes the entry to the new track from the
// pose he was last drawn at. The replay clock stays authoritative throughout:
// only the entry is shaped, the recorded path owns the actor again at the end of
// the carry, and no time, event or recorded value is altered.
BRP_continuityWindow=350;      // ms, least a carry may take
BRP_continuityLongest=1500;    // ms, most a carry may take
BRP_continuityCatchUp=8;       // m/s a carry may add to the recorded motion
BRP_continuityStep=100;        // ms between synthetic samples
BRP_continuityEpsilon=0.01;    // m below which no carry is needed
BRP_fnc_continuityOn={missionNamespace getVariable ["BRP_continuity",true]};
// The edge under measurement, taken at the frame that opens a chunk and read
// back on the frame after it, because a man is moved by velocity over the next
// frame and only then is his drawn position the one a viewer sees.
BRP_continuityProbe=[];

BRP_fnc_continuityProbeFrame={
    if (count BRP_continuityProbe!=10) exitWith {};
    BRP_continuityProbe params ["_from","_index","_target","_drawn","_near","_asked","_held","_carried","_residual","_counts"];
    BRP_continuityProbe=[];
    // Only an actor inside the view range is drawn, so only he can show a step.
    // The rest are parked proxies until they wake, and a wake re-places them.
    private _inside=createHashMap;
    {_inside set [_x select 1,true];} forEach BR102_near;
    private _seen=0; private _away=0;
    {
        private _object=BRP_actors getOrDefault [_x,objNull];
        if (isNull _object) then {continue};
        private _metres=vectorMagnitude ((getPosWorld _object) vectorDiff (_y));
        if (_x in _inside) then {if (_metres>_seen) then {_seen=_metres;};} else {if (_metres>_away) then {_away=_metres;};};
    } forEach _from;
    private _line=format ["DREWSKI_CHUNK|chunk=%1|t=%2|placed=%3|near=%4|asked=%5|held=%6|seen=%7|away=%8|carried=%9",_index,round _target,_drawn,_near,round (_asked*1000)/1000,round (_held*1000)/1000,round (_seen*1000)/1000,round (_away*1000)/1000,_carried];
    diag_log (_line + format ["|residual=%1|created=%2|destroyed=%3",round (_residual*1000)/1000,_counts select 0,_counts select 1]);
};

// Time and position agree with the renderer: the last sample at or before the
// time, a linear blend to the next, and the same clamp beyond the last sample.
BRP_fnc_continuityPose={
    params ["_samples","_time"];
    private _count=count _samples;
    if (_count==0) exitWith {[]};
    private _index=0;
    while {_index+1<_count && {((_samples select (_index+1)) select 1)<=_time}} do {_index=_index+1;};
    private _a=_samples select _index;
    private _b=_samples select ((_index+1) min (_count-1));
    private _slot=if (count _a>=12 && {count _b>=12}) then {11} else {3};
    if (count _a<=_slot) exitWith {+_a};
    private _gap=(_b select 1)-(_a select 1);
    private _f=if (_gap>0 && {_gap<=2000}) then {((_time-(_a select 1))/_gap) max 0 min 1} else {0};
    private _from=_a select _slot;
    private _to=_b select _slot;
    private _pose=+_a;
    _pose set [1,_time];
    _pose set [_slot,_from vectorAdd ((_to vectorDiff _from) vectorMultiply _f)];
    _pose
};

// The drawn pose of every live actor, taken before the context is replaced.
// A man keeps his last velocity while the load runs, and the clock is stopped,
// so he drifts ahead of the recorded path; the freeze holds him where the
// viewer last saw him and makes the carried pose the drawn pose.
BRP_fnc_continuityCapture={
    params ["_freeze"];
    private _before=createHashMap;
    {
        private _object=BRP_actors getOrDefault [_x,objNull];
        if (isNull _object || {isSimpleObject _object}) then {continue};
        if (_freeze && {isNull objectParent _object}) then {_object setVelocity [0,0,0];};
        _before set [_x,getPosWorld _object];
    } forEach (keys BRP_actors);
    _before
};

// A chunk's last recorded sample can sit short of the chunk end. With no sample
// at the end the renderer holds the actor on the last one, so he stalls for the
// unused tail and then steps when the next chunk opens. Continue the last
// recorded velocity to the chunk end, bounded, so the actor reaches the edge
// moving. The next chunk owns him from its own baseline.
BRP_continuityTailMax=2000;    // ms of extrapolation a chunk end may need
BRP_fnc_continuityTail={
    params ["_track","_end"];
    if (count _track<2) exitWith {0};
    private _samples=_track select 0;
    private _count=count _samples;
    if (_count<2) exitWith {0};
    private _last=_samples select (_count-1);
    private _gap=(_end-(_last select 1)) min BRP_continuityTailMax;
    if (_gap<=0) exitWith {0};
    if (count _last<7) exitWith {0};
    private _slot=if (count _last>=12) then {11} else {3};
    if (count _last<=_slot) exitWith {0};
    private _velocity=_last select 6;
    if (vectorMagnitude _velocity<0.05) exitWith {0};
    private _tail=+_last;
    _tail set [1,(_last select 1)+_gap];
    _tail set [_slot,(_last select _slot) vectorAdd (_velocity vectorMultiply (_gap/1000))];
    _samples pushBack _tail;
    _track set [0,_samples];
    _gap
};

// Replace the recorded samples inside the carry window with a smooth run from
// the drawn pose to the recorded pose. Returns the distance carried, in metres.
BRP_fnc_continuityBlend={
    params ["_id","_from","_time"];
    private _track=BRP_tracks getOrDefault [_id,[]];
    if (count _track<2) exitWith {0};
    private _samples=_track select 0;
    if (count _samples<1) exitWith {0};
    private _pose=[_samples,_time] call BRP_fnc_continuityPose;
    private _slot=if (count _pose>=12) then {11} else {3};
    if (count _pose<=_slot) exitWith {0};
    private _residual=(_pose select _slot) vectorDiff _from;
    private _distance=vectorMagnitude _residual;
    if (_distance<=BRP_continuityEpsilon) exitWith {_distance};
    // A long residual spreads further, so the carry never adds more than a
    // stated speed to the recorded motion.
    private _window=((_distance/BRP_continuityCatchUp)*1000) max BRP_continuityWindow min BRP_continuityLongest;
    private _steps=(ceil (_window/BRP_continuityStep)) max 1;
    private _kept=[];
    {
        if ((_x select 1)<=_time) then {_kept pushBack _x;};
    } forEach _samples;
    for "_step" from 0 to _steps do {
        private _at=_time+(_window*_step/_steps);
        private _row=[_samples,_at] call BRP_fnc_continuityPose;
        if (count _row>_slot) then {
            private _u=_step/_steps;
            private _eased=_u*_u*(3-2*_u);
            _row set [1,_at];
            _row set [_slot,_from vectorAdd (_residual vectorMultiply _eased)];
            _kept pushBack _row;
        };
    };
    {
        if ((_x select 1)>_time+_window) then {_kept pushBack _x;};
    } forEach _samples;
    _track set [0,_kept];
    // The cursor restarts, because the sample list it indexed no longer exists.
    _track set [1,0];
    BRP_tracks set [_id,_track];
    _distance
};
