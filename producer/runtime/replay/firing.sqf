BRP_nativePending=[];
BRP_fnc_nativeShot={
    params ["_r"];
    private _o=BRP_actors getOrDefault [_r select 2,objNull];
    if (isNull _o || {!(_o isKindOf "CAManBase")} || {count BRP_nativePending>=64}) exitWith {false};
    // An engine weapon cannot reliably emit two native shots in one rendered frame.
    // Keep every timestamp's audio if a slow frame collects multiple events.
    if ((_o getVariable ["BRP_shotFrame",-1])==diag_frameNo) exitWith {false};
    [_o] call BRP_fnc_restoreMagazine;
    private _state=weaponState _o;
    _state params ["_weapon","_muzzle","_mode","_mag"];
    if (count _r>=12 && {_weapon!=(_r select 7) || {_mag!=(_r select 10)}}) exitWith {false};
    if (count _r>=12 && {(((_o weaponAccessories _weapon) param [0,""])!="")!=(_r select 11)}) exitWith {false};
    private _ammo=getText (configFile >> "CfgMagazines" >> _mag >> "ammo");
    private _cfg=configFile >> "CfgAmmo" >> _ammo;
    // Identified launcher and underbarrel shots can use the actual muzzle.
    // FiredMan removes its round. The recorded detonation owns the impact effects.
    if (_weapon in ["","Throw","Put"] || {!isClass _cfg}) exitWith {false};
    if (count _r<12 && {toLower getText (_cfg >> "simulation")!="shotbullet" || {getNumber (_cfg >> "indirectHit")>0}}) exitWith {false};
    private _v=[((BRP_context get (_r select 2)) select 3) select 0] call BRP_fnc_payload;
    if (count _r>=12) then {_muzzle=_r select 9;_mode=_r select 8} else {if (count _v>14) then {_muzzle=_v select 13; _mode=_v select 14;}};
    private _gesture=toLower (_v param [24,""]);
    if (_gesture find "reload">=0 || {[_gesture] call BRP_fnc_gestureIsThrow}) exitWith {false};
    private _before=_o getVariable ["BRP_nativeShots",0];
    _o setVariable ["BRP_shotFrame",diag_frameNo];
    _o enableAI "FIREWEAPON";
    _o enableReload false;
    _o setAmmo [_weapon,10000];
    _o setWeaponReloadingTime [_o,_muzzle,0];
    _o forceWeaponFire [_muzzle,_mode];
    if ((_o getVariable ["BRP_nativeShots",0])==_before) then {BRP_nativePending pushBack [_o,_before,diag_tickTime+0.035,_r,_weapon];};
    true
};
BRP_fnc_nativeShotFrame={
    private _keep=[];
    {
        _x params ["_o","_before","_deadline","_r","_weapon"];
        if (!isNull _o && {(_o getVariable ["BRP_nativeShots",0])==_before}) then {
            if (!BRP_playing || {BRP_loading} || {BRP_seekRequest>=0}) then {_o disableAI "FIREWEAPON";} else {
                if (diag_tickTime>=_deadline) then {
                    _o disableAI "FIREWEAPON";
                    [_r,false] call BRP_fnc_effectEvent;
                    BRP_nativeFallbacks=BRP_nativeFallbacks+1;
                } else {_keep pushBack _x;};
            };
        };
    } forEach BRP_nativePending;
    BRP_nativePending=_keep;
};
BRP_nativeFallbacks=0;
