// Native class explosions and firearm effects; impacts remain cosmetic.
BRP_fxPaths=[]; BRP_fxObjects=createHashMap; BRP_fxTransient=[]; BRP_fxSounds=[];
BRP_soundCache=createHashMap;
BRP_turretStreaks=[]; BRP_pendingEffects=[];
BRP_tracerTints=createHashMap;
BRP_fnc_clearEffects={
    BRP_turretStreaks=[]; BRP_pendingEffects=[]; BRP_nativePending=[]; BRP_fxQueue=[];
    {deleteVehicle (_x select 0);} forEach BRP_nativeBlasts; BRP_nativeBlasts=[];
    {[_y] call BRP_fnc_stopEngineAudio;} forEach BRP_actors;
    {deleteVehicle _y;} forEach BRP_fxObjects; BRP_fxObjects=createHashMap;
    {deleteVehicle (_x select 0);} forEach BRP_fxTransient; BRP_fxTransient=[];
    call BRP_fnc_clearMissiles;
    call BRP_fnc_clearLauncherSmoke;
    call BRP_fnc_clearWhizz;
    call BRP_fnc_clearDust;
    {stopSound (_x select 0);} forEach BRP_fxSounds; BRP_fxSounds=[];
};
BRP_fnc_soundSample={
    params ["_cfg"];
    private _key=str _cfg;
    private _cached=BRP_soundCache getOrDefault [_key,"?"];
    if (_cached!="?") exitWith {_cached};
    private _path="";
    private _sets=getArray (_cfg >> "soundSetShot");
    if (_sets isEqualTo []) then {_sets=getArray (_cfg >> "soundSetExplosion")};
    {
        private _shaders=getArray (configFile >> "CfgSoundSets" >> _x >> "soundShaders");
        // Select one close shot sample, not every distance/tail layer.
        private _preferred=_shaders select {toLower _x find "close">=0};
        if (_preferred isNotEqualTo []) then {_shaders=_preferred;};
        {
            private _samples=getArray (configFile >> "CfgSoundShaders" >> _x >> "samples");
            if (_samples isNotEqualTo []) exitWith {_path=(_samples select 0) param [0,""];};
        } forEach _shaders;
        if (_path!="") exitWith {};
    } forEach _sets;
    if (_path=="") then {
        private _begins=getArray (_cfg >> "soundBegin");
        if (_begins isNotEqualTo [] && {(_begins select 0) isEqualType ""}) then {
            _path=(getArray (_cfg >> (_begins select 0))) param [0,""];
        };
    };
    if (_path=="") then {
        _path=(getArray (_cfg >> "soundHit")) param [0,""];
        // Legacy explosion configs may contain weighted property names, not filenames.
        if (_path!="" && {isArray (_cfg >> _path)}) then {_path=(getArray (_cfg >> _path)) param [0,""];};
    };
    if (_path=="") then {
        private _hits=getArray (_cfg >> "multiSoundHit");
        if (_hits isNotEqualTo [] && {(_hits select 0) isEqualType ""}) then {_path=(getArray (_cfg >> (_hits select 0))) param [0,""];};
        if (_path=="") then {_path=(getArray (_cfg >> "soundHit1")) param [0,""];};
    };
    _path=[_path] call BRP_fnc_audioFile;
    BRP_soundCache set [_key,_path]; _path
};
BRP_fnc_effectEvent={
    params ["_r",["_tryNative",true]];
    if (BRP_loading || {!BRP_playing} || {BRP_time-(_r select 1)>250 && {(_r select 3)!="blast"}}) exitWith {};
    private _kind=_r select 3;
    if (!(_kind in ["shot","blast","impact","turretShot"])) exitWith {};
    private _pos=[_r select 5] call BRP_fnc_worldPosition;
    if (_pos distance (getPosASL BRP_camera)>1500) exitWith {};
    [_r] call BRP_fnc_launcherSmoke;
    if (_kind=="impact") exitWith {private _owner=BRP_actors getOrDefault [_r select 2,objNull]; if (!isNull _owner) then {_owner setVariable ["BRD_recentImpact",[BRP_time,_pos]];}; private _class=_r param [6,""];private _surface=_r param [7,""]; private _severity=_r param [8,-1]; private _done=false;
        if (_surface!="" && {_class!=""}) then {
            if (_surface select [0,1]=="#") then {_surface=_surface select [1];};
            private _mat=configFile >> "CfgSurfaces" >> _surface;
            // Resolve by walking config, not by the recorded impact token: a
            // surface that inherits default_Mat still has a usable material.
            _done=[_class,_pos,_surface,_severity] call BRP_fnc_configExplosion;
            _surface="hit"+getText (_mat >> "soundHit");
            private _hit=getArray (configFile >> "CfgAmmo" >> _class >> _surface);
            if (count _hit>=3 && {(_hit select 0) isEqualType ""} && {(_hit select 1) isEqualType 0} && {(_hit select 2) isEqualType 0} && {count BRP_fxSounds<64}) then {
                private _sound=playSound3D [_hit select 0,objNull,false,_pos,_hit select 1,_hit select 2,250,0,true];
                BRP_fxSounds pushBack [_sound,diag_tickTime+4];
            };
        };
        if (!_done) then {[ASLToAGL _pos] call BRP_fnc_impact;};};
    private _actor=BRP_actors getOrDefault [_r select 2,objNull];
    private _legacyVehicle=_kind=="shot" && {!isNull _actor} && {!(_actor isKindOf "CAManBase")};
    if (_kind=="turretShot" || {_legacyVehicle}) exitWith {
        private _host=vehicle _actor;
        private _recorded=_r param [7,""];
        // Countermeasure launchers can share the pilot seat without becoming its selected weapon.
        private _weaponCfg=configFile >> "CfgWeapons" >> _recorded;
        private _mag=_r param [10,""];
        private _roundClass=if (count _r==10) then {_r select 9} else {_r param [12,""]};
        private _mags=if (_roundClass!="") then {[]} else {if (_mag!="") then {[_mag]} else {getArray (_weaponCfg >> "magazines")}};
        private _cmTypes=[];
        {
            private _ammo=getText (configFile >> "CfgMagazines" >> _x >> "ammo");
            if (toLower getText (configFile >> "CfgAmmo" >> _ammo >> "simulation")!="shotcm") exitWith {_cmTypes=[]};
            _cmTypes pushBackUnique _ammo;
        } forEach _mags;
        if (_roundClass!="") then {
            _cmTypes=if (toLower getText (configFile >> "CfgAmmo" >> _roundClass >> "simulation") in ["shotcm","shotcmflare"]) then {[_roundClass]} else {[]};
        };
        if (count _cmTypes==1 && {count BRP_fxTransient<120}) exitWith {
            private _round=_cmTypes select 0;
            private _flare=createVehicleLocal [_round,ASLToAGL _pos,[],0,"CAN_COLLIDE"];
            if (!isNull _flare) then {
                private _vel=_r select 6;
                _flare setPosASL _pos;
                if (vectorMagnitude _vel>0.01) then {_flare setVectorDir (vectorNormalized _vel)};
                _flare setVelocity _vel;
                BRP_fxTransient pushBack [_flare,diag_tickTime+(getNumber (configFile >> "CfgAmmo" >> _round >> "timeToLive") max 1)];
            };
            private _modeCfg=_weaponCfg >> (_r param [8,""]);
            if (isClass (_modeCfg >> "StandardSound")) then {_modeCfg=_modeCfg >> "StandardSound"};
            private _sample=[_modeCfg] call BRP_fnc_soundSample;
            if (_sample!="" && {count BRP_fxSounds<64}) then {
                BRP_fxSounds pushBack [playSound3D [_sample,objNull,false,_pos,1,1,1000,0,true],diag_tickTime+8];
            };
        };
        private _paths=if (isNull _actor) then {[]} else {
            if (_host!=_actor) then {[_host unitTurret _actor]} else {([[-1]] + allTurrets [_host,false]) select {_recorded in (_host weaponsTurret _x)}}
        };
        private _native=false;
        if (_recorded!="" && {count _paths==1} && {_recorded in (_host weaponsTurret (_paths select 0))} && {(_host getVariable ["BR89_firedFrame",-1])!=diag_frameNo}) then {
            private _path=_paths select 0;
            private _state=weaponState [_host,_path];
            private _muzzle=if (count _r>=12) then {_r select 9} else {""};
            if (_muzzle=="" && {_roundClass!=""}) then {
                private _options=getArray (_weaponCfg >> "muzzles");
                {
                    private _name=[_x, _recorded] select (toLower _x=="this");
                    private _loaded=(weaponState [_host,_path,_recorded,_name]) param [3,""];
                    if (getText (configFile >> "CfgMagazines" >> _loaded >> "ammo")==_roundClass) exitWith {_muzzle=_name};
                } forEach _options;
            };
            if (_muzzle=="") then {
                if ((_state param [0,""])==_recorded) then {_muzzle=_state param [1,""]} else {
                    private _weaponCfg=configFile >> "CfgWeapons" >> _recorded;
                    private _available=getArray (_weaponCfg >> "muzzles");
                    if (_available isEqualTo [] || {_available isEqualTo ["this"]}) then {_muzzle=_recorded} else {
                        private _match=_available select {(_r select 8) in getArray (_weaponCfg >> _x >> "modes")};
                        if (count _match==1) then {_muzzle=_match select 0};
                    };
                };
            };
            if (_muzzle!="" && {((_state select [0,3]) isNotEqualTo [_recorded,_muzzle,_r select 8])}) then {
                _host selectWeaponTurret [_recorded,_path,_muzzle,_r select 8];
                _state=weaponState [_host,_path];
            };
            private _loaded=_state param [3,""];
            // Older shots identify the ammo at impact but omit the installed magazine.
            // Use the recorded muzzle mode for the flash. The Fired handler discards its round.
            if (_mag!="" && {_loaded!=_mag} && {_mag in (_host magazinesTurret _path)}) then {
                private _loadKey=[_path,_recorded,_mag];
                if (_loadKey isNotEqualTo (_host getVariable ["BR89_loadRequest",[]])) then {
                    _host loadMagazine [_path,_recorded,_mag]; _host setVariable ["BR89_loadRequest",_loadKey];
                };
                _state=weaponState [_host,_path]; _loaded=_state param [3,""];
            };
            if (_loaded==_mag) then {_host setVariable ["BR89_loadRequest",[]]};
            if (_mag!="" && {_roundClass!=""} && {getText (configFile >> "CfgMagazines" >> _loaded >> "ammo")!=_roundClass}) then {_muzzle=""};
            if ((_state param [0,""])==_recorded && {_muzzle!=""} && {(_r param [10,_state param [3,""]])==(_state param [3,""])} && {(_state param [2,""])==(_r select 8)}) then {
                private _operator=if (_path isEqualTo [-1]) then {driver _host} else {_host turretUnit _path};
                if (!isNull _operator) then {
                    if ((_state param [4,0])<=1 && {_loaded!=""}) then {_host setMagazineTurretAmmo [_loaded,2,_path]};
                    _operator forceWeaponFire [_muzzle,_r select 8];
                    _native=(_host getVariable ["BR89_firedFrame",-1])==diag_frameNo;
                };
            };
        };
        if (_native) exitWith {};
        private _velocity=_r param [6,[]];
        if (BRP_bulletLines && {count _velocity==3} && {count BRP_turretStreaks<128}) then {
            BRP_turretStreaks pushBack [_pos,_velocity,BRP_time,_roundClass];
        };
        private _weapon=_r param [7,""];private _mode=_r param [8,""];
        if (_legacyVehicle) then {
            private _state=weaponState [_actor,[0]];
            _weapon=_state param [0,""];_mode=_state param [2,""];
        };
        private _base=configFile >> "CfgWeapons" >> _weapon;
        private _cfg=_base >> _mode;
        if (!isClass _cfg) then {_cfg=_base};
        if (isClass (_cfg >> "StandardSound")) then {_cfg=_cfg >> "StandardSound"};
        private _sound=[_cfg] call BRP_fnc_soundSample;
        if (_sound!="" && {count BRP_fxSounds<64}) then {
            BRP_fxSounds pushBack [playSound3D [_sound,objNull,false,_pos,1,1,1000,0,true],diag_tickTime+8];
        };
    };
    if ((_r param [7,"",[""]]) in ["Throw","Put"]) exitWith {};
    private _blast=_kind=="blast";
    if (_blast) exitWith {[_r param [6,""],_pos,_actor] call BRP_fnc_nativeExplosion;};
    if (!_blast && {_tryNative} && {[_r] call BRP_fnc_nativeShot}) exitWith {};
    private _cfg=configNull;
    if (!_blast && {count _r<12} && {!isNull _actor} && {[gestureState _actor] call BRP_fnc_gestureIsThrow}) exitWith {};
    if (_blast) then {_cfg=configFile >> "CfgAmmo" >> (_r param [6,"GrenadeHand"]);} else {
        private _o=BRP_actors getOrDefault [_r select 2,objNull];
        if (!isNull _o) then {
            private _weapon=_r param [7,currentWeapon _o];
            private _c=BRP_context get (_r select 2);
            private _v=[(_c select 3) select 0] call BRP_fnc_payload;
            private _mode=_r param [8,_v param [14,"Single"]];
            private _base=configFile >> "CfgWeapons" >> _weapon;
            private _muzzle=_r param [9,_v param [13,_weapon]];
            if (isClass (_base >> _muzzle)) then {_base=_base >> _muzzle};
            _cfg=_base >> _mode;
            if (!isClass _cfg) then {_cfg=_base};
            private _items=if (_weapon==handgunWeapon _o) then {handgunItems _o} else {primaryWeaponItems _o};
            private _silenced=_r param [11,(_items param [0,""])!=""];
            private _sound=_cfg >> (["StandardSound", "SilencedSound"] select (_silenced));
            if (isClass _sound) then {_cfg=_sound;};
        };
    };
    private _sound=[_cfg] call BRP_fnc_soundSample;
    if (_sound!="" && {count BRP_fxSounds<64}) then {
        private _handle=playSound3D [_sound,objNull,false,_pos,1,1,[450, 700] select (_blast),0,true];
        BRP_fxSounds pushBack [_handle,diag_tickTime+8];
    };
};
// CfgAmmo declares tracerColor on Default, but every retail class inherits the
// same [0.7,0.7,0.5,0.04], so that property cannot tell a red round from a
// green one and reading it would draw every tracer alike. What differs is the
// model's material: tracer_red.rvmat carries emmisive {1000,100,10}, green
// {10,100,10}, yellow {100,100,0} and white {100,100,100}, and each value below
// is one of those normalised to its largest component. A script cannot read the
// material: loadFile returns nothing for a binarised rvmat and five bytes for a
// p3d. The model's basename is therefore the only readable handle, and the
// colour word inside it selects the value. The word, not the class:
// shell_tracer_red and tracer_red draw the same red, and tracer_white draws
// white rather than the amber it drew while three names were listed.
BRP_tracerColours=createHashMapFromArray [
    ["red",[1,.1,.01,.9]],
    ["green",[.1,1,.1,.9]],
    ["yellow",[1,1,0,.9]],
    ["white",[1,1,1,.9]]
];
// A model that names no colour word keeps the amber line the viewer has always
// drawn for an unresolved round, and the log says it took that branch.
BRP_tracerFallback=[1,.78,.42,.9];
// One line per class, so a replay of many frames logs each class once.
BRP_fnc_tracerTint={
    params ["_ammo"];
    private _cached=BRP_tracerTints getOrDefault [_ammo,[]];
    if (_cached isNotEqualTo []) exitWith {_cached};
    private _model=if (_ammo=="") then {""} else {toLower getText (configFile >> "CfgAmmo" >> _ammo >> "model")};
    private _base="";
    {_base=_x} forEach (_model splitString "\/");
    // Two classes name the same model with its extension, so the stem is read.
    private _ext=_base find ".p3d";
    if (_ext>=0) then {_base=_base select [0,_ext];};
    private _word="";
    {
        if (_word=="" && {BRP_tracerColours getOrDefault [_x,[]] isNotEqualTo []}) then {_word=_x;};
    } forEach (_base splitString "_.");
    private _tint=BRP_tracerColours getOrDefault [_word,BRP_tracerFallback];
    BRP_tracerTints set [_ammo,_tint];
    diag_log format ["DREWSKI_TRACER|ammo=%1|model=%2|colour=%3|source=%4|color=%5",_ammo,
        [_base,"none"] select (_base==""),[_word,"none"] select (_word==""),
        ["model","default"] select (_word==""),_tint];
    _tint
};
BRP_fnc_drawTurretShots={
    BRP_turretStreaks=BRP_turretStreaks select {
        _x params ["_origin","_vel","_time",["_ammo",""]];
        private _age=(BRP_time-_time)/1000;
        if (_age>=0 && {_age<0.09} && {BRP_playing}) then {
            private _head=_origin vectorAdd (_vel vectorMultiply (_age+0.006));
            private _tail=_origin vectorAdd (_vel vectorMultiply ((_age-0.008) max 0));
            drawLine3D [ASLToAGL _tail,ASLToAGL _head,[_ammo] call BRP_fnc_tracerTint];
            true
        } else {false}
    };
};
BRP_fxQueue=[]; BRP_fxDeferred=0; BRP_fxBudget=2; BRP_fxLogAt=0;
BRP_fnc_queueEffects={
    {BRP_fxQueue pushBack _x;} forEach BRP_pendingEffects;
    BRP_pendingEffects=[];
};
BRP_fnc_effectFrame={
    // Spawning is capped, not reshaped: the deferred effects start on a later frame.
    private _budget=BRP_fxBudget max 1;
    while {BRP_fxQueue isNotEqualTo [] && {_budget>0}} do {
        [BRP_fxQueue deleteAt 0] call BRP_fnc_effectEvent;
        _budget=_budget-1;
    };
    if (BRP_fxQueue isNotEqualTo []) then {
        BRP_fxDeferred=BRP_fxDeferred+(count BRP_fxQueue);
        if (diag_tickTime>=BRP_fxLogAt) then {
            BRP_fxLogAt=diag_tickTime+5;
            diag_log format ["DREWSKI_EFFECT_BUDGET|deferred=%1|queue=%2",BRP_fxDeferred,count BRP_fxQueue];
            BRP_fxDeferred=0;
        };
    };
    call BRP_fnc_nativeBlastFrame;
    call BRP_fnc_missileFrame;
    call BRP_fnc_launcherSmokeFrame;
    call BRP_fnc_whizzFrame;
    call BRP_fnc_dustFrame;
    // A paused multiplayer replay has no engine freeze. Effect models stay
    // deleted until playback resumes; nothing is rebuilt from before the pause.
    if (!BRP_playing && {isMultiplayer}) exitWith {
        if (count BRP_fxObjects>0) then {{deleteVehicle _y;} forEach BRP_fxObjects; BRP_fxObjects=createHashMap;};
    };
    // Object count is bounded independently of source projectile count.
    private _visible=createHashMap;
    {
        private _r=_x;
        if (BRP_time>=(_r select 7) && {BRP_time<(_r select 8)} && {count _visible<128}) then {
            private _points=_r select 6;
            if (count _points>0) then {
                private _lo=0; private _hi=count _points-1;
                while {_lo<_hi} do {private _mid=ceil ((_lo+_hi)/2); if (((_points select _mid) select 0)<=BRP_time) then {_lo=_mid;} else {_hi=_mid-1;};};
                private _a=_points select _lo; private _b=_points select ((_lo+1) min (count _points-1));
                private _dt=(_b select 0)-(_a select 0);
                private _f=if (_dt>0) then {((BRP_time-(_a select 0))/_dt) max 0 min 1} else {0};
                private _pos=(_a select 1) vectorAdd (((_b select 1) vectorDiff (_a select 1)) vectorMultiply _f);
                _pos=[_pos] call BRP_fnc_worldPosition;
                if (_pos distance (getPosASL BRP_camera)<1500) then {
                    private _key=_r select 4; private _o=BRP_fxObjects getOrDefault [_key,objNull];
                    if (isNull _o) then {
                        private _model=getText (configFile >> "CfgAmmo" >> (_r select 5) >> "model");
                        // Invisible projectiles have no visible model.
                        // One format call builds the full name once; no string
                        // grows by concatenation inside this per-frame loop.
                        if (_model!="" && {toLower _model find ".p3d"<0}) then {_model=format ["%1.p3d",_model];};
                        if (_model!="") then {_o=createSimpleObject [_model,_pos,true]; BRP_fxObjects set [_key,_o];};
                    };
                    if (!isNull _o) then {_o setPosWorld _pos; _visible set [_key,true];};
                };
            };
        };
    } forEach BRP_fxPaths;
    {if (isNil {_visible get _x}) then {deleteVehicle (BRP_fxObjects get _x); BRP_fxObjects deleteAt _x;};} forEach keys BRP_fxObjects;
    BRP_fxTransient=BRP_fxTransient select {if (diag_tickTime>=(_x select 1) || {!BRP_playing}) then {deleteVehicle (_x select 0);false} else {true}};
    BRP_fxSounds=BRP_fxSounds select {if (diag_tickTime>=(_x select 1) || {!BRP_playing}) then {stopSound (_x select 0);false} else {true}};
};
