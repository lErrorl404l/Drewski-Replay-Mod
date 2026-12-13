// Use the recorded ammo class's engine explosion, not one sampled echo/tail layer.
// Only runs in the generated, local replay mission. Actors are already invulnerable.
BRP_nativeBlasts=[];
BR89_testedShells=[];
BRP_blastProtected=[];
BRP_fnc_protectBlastArea={
    params ["_pos","_radius",["_seconds",10]];
    private _near=(nearestObjects [ASLToAGL _pos,[],_radius,true])+
        (nearestTerrainObjects [ASLToAGL _pos,[],_radius,false,true]);
    {
        if (!isNull _x) then {
            private _until=_x getVariable ["BRP_blastProtectionUntil",-1];
            if (_until<0) then {BRP_blastProtected pushBack [_x,isDamageAllowed _x]; _x allowDamage false;};
            _x setVariable ["BRP_blastProtectionUntil",_until max (diag_tickTime+_seconds)];
        };
    } forEach _near;
};
BRP_fnc_nativeExplosion={
    params ["_ammo","_pos",["_source",objNull]];
    if (_ammo select [0,4]=="mag:") then {_ammo=getText (configFile >> "CfgMagazines" >> (_ammo select [4]) >> "ammo");};
    private _cfg=configFile >> "CfgAmmo" >> _ammo;
    if (!isClass _cfg) exitWith {diag_log format ["Drewski Replay Mod missing explosion ammo: %1",_ammo];};
    // A stationary RHS cannon bullet can remain alive without ever registering a hit.
    // Render its configured explosion at the recorded contact instead of launching a second bullet.
    if (toLower getText (_cfg >> "simulation")=="shotbullet" && {getText (_cfg >> "explosionEffects")!=""}) exitWith {
        private _rendered=[_ammo,_pos] call BRP_fnc_configExplosion;
        private _sample=[_cfg] call BRP_fnc_soundSample;
        if (_sample!="" && {count BRP_fxSounds<64}) then {
            BRP_fxSounds pushBack [playSound3D [_sample,objNull,false,_pos,1,1,1200,0,true],diag_tickTime+8];
        };
        if !(_ammo in BR89_testedShells) then {BR89_testedShells pushBack _ammo;diag_log format ["Drewski Replay Mod cannon impact: ammo=%1 particles=%2 sound=%3",_ammo,_rendered,_sample]};
    };
    if (count BRP_nativeBlasts>=16) exitWith {};
    // Preserve scenery during repeated seeks/replays. Extend existing protection
    // for overlapping blasts; restore each object's original damage permission.
    private _radius=(200 max (4*getNumber (_cfg >> "indirectHitRange"))) min 1000;
    [_pos,_radius] call BRP_fnc_protectBlastArea;
    private _projectile=createVehicleLocal [_ammo,ASLToAGL _pos,[],0,"CAN_COLLIDE"];
    if (isNull _projectile) exitWith {diag_log format ["Drewski Replay Mod could not instantiate explosion ammo: %1",_ammo];};
    if (!isNull _source) then {
        private _instigator=if (_source isKindOf "CAManBase") then {_source} else {gunner _source};
        _projectile setShotParents [vehicle _source,_instigator];
    };
    _projectile setPosASL _pos;
    _projectile setVelocity [0,0,0];
    private _sim=toLower getText (_cfg >> "simulation");
    // Timers start grenades and pyrotechnics. Impact ammunition uses the engine hit trigger.
    if (_sim in ["shotgrenade","shotsmoke","shotsmokex","shotilluminating","shottimebomb","shotmine"]) then {
        triggerAmmo [_projectile,0];
    } else {
        triggerAmmo _projectile;
    };
    // Every timer round carries its own life in config. The floor keeps a round
    // whose class omits the property, or gives it less, on screen long enough.
    private _lifetime=(getNumber (_cfg >> "timeToLive")) max 10;
    BRP_nativeBlasts pushBack [_projectile,diag_tickTime+_lifetime];
    diag_log format ["Drewski Replay Mod native explosion: ammo=%1 ASL=%2",_ammo,_pos];
};
BRP_fnc_nativeBlastFrame={
    BRP_nativeBlasts=BRP_nativeBlasts select {
        if (isNull (_x select 0)) then {false} else {
            if (diag_tickTime>=(_x select 1) || {!BRP_playing}) then {deleteVehicle (_x select 0); false} else {true}
        }
    };
    BRP_blastProtected=BRP_blastProtected select {
        _x params ["_o","_allowed"];
        if (isNull _o) then {false} else {
            if (diag_tickTime>=(_o getVariable ["BRP_blastProtectionUntil",0])) then {
                _o allowDamage _allowed; _o setVariable ["BRP_blastProtectionUntil",nil]; false
            } else {true}
        }
    };
};
