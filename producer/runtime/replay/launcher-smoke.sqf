// Launcher back-blast. The source is CfgWeapons >> <launcher> >> GunParticles
// >> effectN >> effectName, read with inheritance on so a launcher whose
// effect entry sits on a parent class still resolves. Measured on Arma 3 2.22
// in the engine walk:
// launch_RPG32_F declares RocketBackEffectsRPGNT and launch_NLAW_F declares
// RocketBackEffectsNLAWNT. Those names are effect sets the engine resolves,
// not CfgCloudlets classes, so the family rule here (a name that contains
// "nlaw" picks RocketBacksmokeNLAW, anything else picks RocketBacksmokeRPG)
// is the remaining engine-side mapping step. That gap is why a literal pair
// stays in this file and why both classes stay warmed. Fallback order: with
// no GunParticles entry the ammunition class name decides by the same rule,
// and with nothing resolved the choice is RocketBacksmokeRPG.
// CfgAmmo >> ammo >> muzzleEffect names an SQF function
// ("BIS_fnc_effectFiredRocket" on MissileBase and RocketBase, weapons_f.pbo)
// that reads the live projectile, which replay deletes. The back-blast itself
// is a real cloudlet in data_f.pbo ParticleEffects: RocketBacksmokeRPG/NLAW.
BRP_launcherSmoke=true; BRP_lsActive=[]; BRP_lsWarned=false; BRP_lsNamed=[];
// Returns [cloudlet class, effect set name, source] for a shot row. The launcher
// class comes from the row; its GunParticles sub-classes carry effectName.
// configProperties with inherit on, not configClasses: configClasses lists only
// the sub-classes a class declares itself, so a launcher that inherits its
// effect1 from a parent would read as no entry and fall through unseen.
BRP_fnc_launcherBackblast={
    params ["_weapon","_ammo"];
    private _effect=""; private _source="default";
    if (_weapon!="") then {
        private _holder=configFile >> "CfgWeapons" >> _weapon;
        if (isClass _holder) then {
            {
                if (_effect=="") then {_effect=getText (_x >> "effectName");};
            } forEach configProperties [_holder >> "GunParticles","true",true];
        };
    };
    if (_effect!="") then {_source="gunparticles"};
    if (_effect=="" && {_ammo!=""}) then {_effect=_ammo; _source="ammo";};
    private _family=toLower _effect;
    private _class=["RocketBacksmokeRPG","RocketBacksmokeNLAW"] select (_family find "nlaw">=0);
    [_class,_effect,_source]
};
BRP_fnc_launcherSmoke={
    params ["_r"];
    if (!BRP_launcherSmoke || {isNil "BRP_fnc_missileClass"}) exitWith {};
    if (!((_r select 3) in ["shot","turretShot"])) exitWith {};
    private _ammo=[_r] call BRP_fnc_missileClass;
    if (_ammo=="") exitWith {};
    private _cfg=configFile >> "CfgAmmo" >> _ammo;
    if (!isClass _cfg) exitWith {};
    // A launcher round: its simulation carries the back-blast, or its ammo
    // declares the rocket muzzle function.
    private _sim=toLower getText (_cfg >> "simulation");
    if (!(_sim in ["shotmissile","shotrocket","shotshell"]) && {getText (_cfg >> "muzzleEffect")!="BIS_fnc_effectFiredRocket"}) exitWith {};
    // The cap is 32 live emitters and 32 named classes: one second of back-blast
    // puffs and one line per weapon class. A replay of a single firefight names
    // fewer launcher classes than that, so the cap bounds the particle load and
    // the log without dropping a class the round actually used.
    if (count BRP_lsActive>=32) exitWith {};
    private _weapon=_r param [7,""];
    private _picked=[_weapon,_ammo] call BRP_fnc_launcherBackblast;
    private _class=_picked select 0;
    // One line per weapon class per session, like BRP_lsWarned below:
    // clearLauncherSmoke resets the emitter budget, not the one-shot logs.
    if (!(_weapon in BRP_lsNamed) && {count BRP_lsNamed<32}) then {
        BRP_lsNamed pushBack _weapon;
        diag_log format ["DREWSKI_BACKBLAST|weapon=%1|effect=%2|cloudlet=%3|source=%4",_weapon,_picked select 1,_class,_picked select 2];
    };
    if (!isClass (configFile >> "CfgCloudlets" >> _class)) exitWith {
        if (!BRP_lsWarned) then {BRP_lsWarned=true; diag_log format ["DREWSKI_LAUNCHER_SMOKE|missing=%1",_class];};
    };
    private _pos=[_r select 5] call BRP_fnc_worldPosition;
    private _ps="#particlesource" createVehicleLocal (ASLToAGL _pos);
    if (isNull _ps) exitWith {};
    private _velocity=_r param [6,[]];
    if (count _velocity==3 && {vectorMagnitude _velocity>0.01}) then {
        private _dir=vectorNormalized _velocity;
        _ps setVectorDirAndUp [_dir,[_dir] call BRP_fnc_missileUp];
    };
    _ps setParticleClass _class;
    _ps setParticleFire [0,0,0];
    // The cloudlet lives four seconds; one puff is enough for a back-blast.
    BRP_lsActive pushBack diag_tickTime+1;
    BRP_fxTransient pushBack [_ps,diag_tickTime+1];
};
BRP_fnc_launcherSmokeFrame={
    BRP_lsActive=BRP_lsActive select {_x>diag_tickTime};
};
BRP_fnc_clearLauncherSmoke={
    BRP_lsActive=[];
};
