// Resolve the EFFECT definition from the currently loaded vanilla/mod config.
// No mod files are copied and no ammunition or explosion damage is created.
BRP_cloudletOK=createHashMap;
BRP_impactCache=createHashMap;     // "ammo|surface" -> [effect,key,branch,layers]
BRP_impactBranches=createHashMap;  // branch -> count
BRP_impactModes=createHashMap;     // layer mode -> count
BRP_impactLogged=createHashMap;    // branch -> true once logged
BRP_particleFail=createHashMap;    // refusal reason -> count
BRP_impactResolved=createHashMap;  // branch -> rows that drew a particle
BRP_fnc_standaloneCloudlet={
    params ["_type"];
    private _cached=BRP_cloudletOK get _type;
    if (!isNil "_cached") exitWith {_cached};
    private _cfg=configFile >> "CfgCloudlets" >> _type;
    private _ok=true;
    {
        private _text=toLower (if (isArray _x) then {str getArray _x} else {getText _x});
        if (["intensity","surfnormal","inspeed","indir","outspeed","outdir","dustness","surfcolor","surfacespeed","directionlocal","directionx","directiony","directionz","humidity","disttosurface","hit interpolate"] findIf {_text find _x>=0}>=0) exitWith {_ok=false};
    } forEach configProperties [_cfg,"isArray _x || isText _x",true];
    BRP_cloudletOK set [_type,_ok];_ok
};
// A config name becomes lowercase words, so "hitGroundSoft" is "hit ground soft".
BRP_fnc_nameWords={
    params ["_text"];
    private _out=[];
    {
        private _word=_x;
        if (_word!="") then {
            private _cur=[];
            {
                private _ch=toString [_x];
                if (_ch isEqualTo toUpper _ch && {_ch isNotEqualTo toLower _ch} && {_cur isNotEqualTo []}) then {
                    _out pushBack toLower (_cur joinString "");_cur=[];
                };
                _cur pushBack _ch;
            } forEach (toArray _word);
            if (_cur isNotEqualTo []) then {_out pushBack toLower (_cur joinString "")};
        };
    } forEach (_text splitString " _-/().");
    _out
};
// Case-insensitive test, because a surface may spell hitGroundRed while the
// ammo class spells HitGroundRed. Config reads themselves ignore case.
BRP_fnc_declaresKey={
    params ["_keys","_name"];
    private _found=false;
    {if (toLower _x==toLower _name) exitWith {_found=true};} forEach _keys;
    _found
};
// Which HitEffects key a surface resolves to, and by which branch.
// Every name is read from config: the surface's own impact token, its
// soundHit and character words, and the keys the ammo itself declares.
BRP_fnc_impactKey={
    params ["_surface","_ammo"];
    // A key whose value is empty draws nothing, so it must not win the walk.
    private _keys=(configProperties [configFile >> "CfgAmmo" >> _ammo >> "HitEffects","isText _x",true]) select {getText _x!=""} apply {configName _x};
    if (!isClass (configFile >> "CfgSurfaces" >> _surface)) exitWith {
        if ([_keys,_surface] call BRP_fnc_declaresKey) then {[_surface,"token"]} else {["","none"]}
    };
    private _surf=configFile >> "CfgSurfaces" >> _surface;
    private _own=getText (_surf >> "impact");
    if (_own!="" && {_own!="default_Mat"} && {[_keys,_own] call BRP_fnc_declaresKey}) exitWith {[_own,"own"]};
    private _hard=[getText (_surf >> "soundHit")] call BRP_fnc_nameWords;
    private _soft=[getText (_surf >> "character")] call BRP_fnc_nameWords;
    private _best="";private _bestScore=0;
    {
        private _wordList=[_x] call BRP_fnc_nameWords;
        private _score=0;
        {if (_x in _wordList) then {_score=_score+2};} forEach _hard;
        {if (_x in _wordList) then {_score=_score+1};} forEach _soft;
        if (_score>_bestScore || {_score==_bestScore && {_score>0} && {count _x<count _best}}) then {
            _best=_x;_bestScore=_score;
        };
    } forEach _keys;
    if (_best!="") exitWith {[_best,"derive-word"]};
    if (count _keys==1) exitWith {[(_keys select 0),"derive-single"]};
    if (_own!="") exitWith {[(_keys select 0),"derive-first"]};
    ["","none"]
};
// Cache the layer descriptors once per ammo and surface pair: config reads are
// slow and a replay calls the same pair hundreds of times.
BRP_fnc_impactPlan={
    params ["_ammo","_surface"];
    private _key="";private _branch="";
    private _effect="";
    if (_surface!="") then {
        private _r=[_surface,_ammo] call BRP_fnc_impactKey;
        _key=_r select 0;_branch=_r select 1;
        if (_key!="") then {_effect=getText (configFile >> "CfgAmmo" >> _ammo >> "HitEffects" >> _key);};
    } else {
        _branch="no-surface";
        _effect=getText (configFile >> "CfgAmmo" >> _ammo >> "explosionEffects");
    };
    private _cfg=configFile >> _effect;
    if (_effect=="" || {!isClass _cfg}) then {
        _branch="none";
        if (!(BRP_impactLogged getOrDefault [_branch,false])) then {
            BRP_impactLogged set [_branch,true];
            diag_log format ["DREWSKI_IMPACT|branch=none|ammo=%1|surface=%2|key=%3|effect=%4|fallback=true",_ammo,_surface,_key,_effect];
        };
        BRP_impactBranches set [_branch,(BRP_impactBranches getOrDefault [_branch,0])+1];
        [_effect,_key,_branch,[]]
    } else {
        private _layers=[];
        {
            private _layer=_x;
            if (toLower getText (_layer >> "simulation")=="particles") then {
                private _type=getText (_layer >> "type");
                private _cloud=configFile >> "CfgCloudlets" >> _type;
                if (isClass _cloud) then {
                    private _mode=["params","class"] select ([_type] call BRP_fnc_standaloneCloudlet);
                    _layers pushBack [_mode,_type,_layer,_cloud];
                };
            };
        } forEach (configProperties [_cfg,"isClass _x",true]);
        [_effect,_key,_branch,_layers]
    }
};
// Particle arrays hold simple expressions over a fixed set of event values.
// The engine evaluates them in its own impact path; a scripted emitter must
// supply the numbers itself. Only arithmetic over these names is accepted.
BRP_fnc_evalNumber={
    params ["_text","_vars"];
    if (_text isEqualType 0) exitWith {[true,_text]};
    if (_text=="") exitWith {[true,0]};
    private _src=_text;
    private _edge="abcdefghijklmnopqrstuvwxyz0123456789_";
    {
        private _name=_x;
        private _value=_vars get _name;
        if (!isNil "_value") then {
            private _lower=toLower _name;
            private _at=(toLower _src) find _lower;
            while {_at>=0} do {
                private _before=if (_at>0) then {_src select [_at-1,1]} else {""};
                private _after=_src select [_at+count _name,1];
                if ((_before=="" || {(_edge find toLower _before)<0}) && {_after=="" || {(_edge find toLower _after)<0}}) then {
                    _src=(_src select [0,_at])+(str _value)+(_src select [_at+count _name]);
                } else {
                    _src=(_src select [0,_at+1])+" "+(str _value)+(_src select [_at+1]);
                };
                _at=(toLower _src) find _lower;
            };
        };
    } forEach (keys _vars);
    // The engine's config expressions map a number through a two-key range:
    // "hit interpolate [0,40,0,40]". The engine clamps the input to the first
    // pair and scales it onto the second, so the pair is resolved here from the
    // substituted value and the arithmetic that remains is plain.
    private _words=toLower _src;
    private _at=_words find "interpolate";
    private _resolved=0;
    while {_at>=0 && {_resolved<8}} do {
        _resolved=_resolved+1;
        private _tail=_src select [_at,count _src-_at];
        private _openAt=_tail find "[";
        private _open=if (_openAt>=0) then {_at+_openAt} else {-1};
        private _closeAt=if (_open>=0) then {(_src select [_open,count _src-_open]) find "]"} else {-1};
        private _close=if (_closeAt>=0) then {_open+_closeAt} else {-1};
        private _stop=_at-1;
        while {_stop>=0 && {("0123456789.- " find (_src select [_stop,1]))>=0}} do {_stop=_stop-1};
        private _left=trim (_src select [_stop+1,_at-_stop-1]);
        private _pair=if (_open>=0 && {_close>_open}) then {_src select [_open,_close-_open+1]} else {""};
        private _clean=count _pair>2;
        {
            if ((_clean) && {("0123456789.-, []" find toString [_x])<0}) then {_clean=false};
        } forEach (toArray _pair);
        private _values=[];
        if (_clean) then {_values=((_pair select [1,(count _pair)-2]) splitString ",") apply {parseNumber _x};};
        private _good=_clean && {count _values==4} && {(_values select 0)!=(_values select 1)};
        private _number=parseNumber _left;
        if (_good && {_left!=""} && {_number==_number} && {(_left select [0,1])!="-" || {count _left>1}}) then {
            private _t=((_number-(_values select 0))/((_values select 1)-(_values select 0))) max 0 min 1;
            private _out=(_values select 2)+(_t*((_values select 3)-(_values select 2)));
            _src=(_src select [0,_stop+1])+(str _out)+(_src select [_close+1]);
        } else {
            // The word survives, so the expression is refused below and the
            // caller keeps its fallback.
            _resolved=8;
        };
        _words=toLower _src;
        _at=_words find "interpolate";
    };
    private _legal="0123456789.+-*/() e";
    private _bad=false;
    {
        if ((_legal find toString [_x])<0) exitWith {_bad=true};
    } forEach (toArray _src);
    if (_bad) exitWith {[false,0]};
    [true,call compile _src]
};
BRP_fnc_evalValue={
    params ["_value","_vars"];
    if (_value isEqualType []) exitWith {
        private _ok=true;private _out=[];
        {
            private _r=[_x,_vars] call BRP_fnc_evalValue;
            if (!(_r select 0)) then {_ok=false};
            _out pushBack (_r select 1);
        } forEach _value;
        [_ok,_out]
    };
    [_value,_vars] call BRP_fnc_evalNumber
};
// Read one cloudlet property, preferring the effect layer's own override.
BRP_fnc_layerValue={
    params ["_layer","_cloud","_name"];
    if (isArray (_layer >> _name)) exitWith {getArray (_layer >> _name)};
    if (isNumber (_layer >> _name)) exitWith {getNumber (_layer >> _name)};
    if (isText (_layer >> _name)) exitWith {getText (_layer >> _name)};
    if (isArray (_cloud >> _name)) exitWith {getArray (_cloud >> _name)};
    if (isNumber (_cloud >> _name)) exitWith {getNumber (_cloud >> _name)};
    if (isText (_cloud >> _name)) exitWith {getText (_cloud >> _name)};
    ""
};
// Build one emitter from the cloudlet's static parameters plus the values the
// impact supplies. Defaults keep every element the command expects a number or
// an array, so a missing property cannot change the type of an element.
BRP_fnc_particleSource={
    params ["_pos","_layer","_vars"];
    _layer params ["_mode","_type","_layerCfg","_cloud"];
    private _shape=[_layerCfg,_cloud,"particleShape"] call BRP_fnc_layerValue;
    if (_shape=="") exitWith {BRP_particleFail set ["shape",(BRP_particleFail getOrDefault ["shape",0])+1];objNull};
    private _frames=[
        _shape,
        [_layerCfg,_cloud,"particleFSNtieth"] call BRP_fnc_layerValue,
        [_layerCfg,_cloud,"particleFSIndex"] call BRP_fnc_layerValue,
        [_layerCfg,_cloud,"particleFSFrameCount"] call BRP_fnc_layerValue,
        [_layerCfg,_cloud,"particleFSLoop"] call BRP_fnc_layerValue
    ];
    if ((_frames select 1)<=0) then {_frames=_shape;};
    private _anim=[_layerCfg,_cloud,"animationName"] call BRP_fnc_layerValue;
    private _ptype=[_layerCfg,_cloud,"particleType"] call BRP_fnc_layerValue;
    if (_ptype=="") then {_ptype="Billboard"};
    private _intensity=[_layerCfg,_cloud,"intensity"] call BRP_fnc_layerValue;
    if (_intensity isEqualTo "") then {_intensity=1};
    _vars set ["intensity",_intensity];
    private _onTimer=[_layerCfg,_cloud,"onTimerScript"] call BRP_fnc_layerValue;
    private _before=[_layerCfg,_cloud,"beforeDestroyScript"] call BRP_fnc_layerValue;
    private _fields=[
        ["timerPeriod",1],["lifeTime",1],["position",[0,0,0]],["moveVelocity",[0,0,0]],
        ["rotationVelocity",0],["weight",1],["volume",1],["rubbing",0],["size",[1]],
        ["color",[[1,1,1,1]]],["animationSpeed",[1]],["randomDirectionPeriod",0],
        ["randomDirectionIntensity",0]
    ];
    private _values=[];private _ok=true;
    {
        private _raw=[_layerCfg,_cloud,(_x select 0)] call BRP_fnc_layerValue;
        if (_raw isEqualTo "") then {_raw=_x select 1};
        private _r=[_raw,_vars] call BRP_fnc_evalValue;
        if (!(_r select 0)) then {
            _ok=false;
            private _failKey=format ["eval:%1:%2",_x select 0,_type];
            BRP_particleFail set [_failKey,(BRP_particleFail getOrDefault [_failKey,0])+1];
            if (!(BRP_impactLogged getOrDefault [_failKey,false])) then {
                BRP_impactLogged set [_failKey,true];
                diag_log format ["DREWSKI_IMPACT|reject=%1|type=%2|expr=%3",_x select 0,_type,str _raw];
            };
        };
        _values pushBack (_r select 1);
    } forEach _fields;
    if (!_ok) exitWith {objNull};
    _values params ["_timer","_life","_relPos","_move","_rot","_weight","_volume","_rubbing","_size","_color","_animSpeed","_dirPeriod","_dirIntensity"];
    private _randomSpec=[
        ["lifeTimeVar",0],["positionVar",[0,0,0]],["moveVelocityVar",[0,0,0]],
        ["rotationVelocityVar",0],["sizeVar",0],["colorVar",[0,0,0,0]],
        ["randomDirectionPeriodVar",0],["randomDirectionIntensityVar",0],
        ["angleVar",0],["bounceOnSurface",0]
    ];
    private _random=[];
    {
        private _raw=[_layerCfg,_cloud,(_x select 0)] call BRP_fnc_layerValue;
        if (_raw isEqualTo "") then {_raw=_x select 1};
        private _r=[_raw,_vars] call BRP_fnc_evalValue;
        private _chosen=_x select 1;
        if (_r select 0) then {_chosen=_r select 1};
        _random pushBack _chosen;
    } forEach _randomSpec;
    private _ps="#particlesource" createVehicleLocal (ASLToAGL _pos);
    _ps setPosASL (_pos vectorAdd _relPos);
    _ps setParticleParams [_frames,_anim,_ptype,_timer,_life,_relPos,_move,_rot,_weight,_volume,_rubbing,_size,_color,_animSpeed,_dirPeriod,_dirIntensity,_onTimer,_before,objNull];
    _ps setParticleRandom _random;
    _ps setParticleFire [0,0,0];
    _ps
};
// Event values: the terrain normal is read at the impact point, the dust amount
// from the surface, the speed from the ammo's own declared muzzle speed, and the
// severity from the impact record. The recording carries none of the first three,
// so they are derived; severity is recorded because no query returns it.
BRP_fnc_impactVars={
    params ["_surface","_ammo","_pos",["_hit",-1]];
    private _normal=surfaceNormal (ASLToAGL _pos);
    private _speed=getNumber (configFile >> "CfgAmmo" >> _ammo >> "typicalSpeed");
    if (_speed<=0) then {_speed=getNumber (configFile >> "CfgAmmo" >> _ammo >> "initSpeed")};
    private _dust=getNumber (configFile >> "CfgSurfaces" >> _surface >> "dust");
    private _dir=[-(_normal select 0),-(_normal select 1),-(_normal select 2)];
    private _vars=createHashMapFromArray [
        ["surfNormalX",(_normal select 0)],["surfNormalY",(_normal select 1)],["surfNormalZ",(_normal select 2)],
        ["inDirX",(_dir select 0)],["inDirY",(_dir select 1)],["inDirZ",(_dir select 2)],
        ["outDirX",(_dir select 0)],["outDirY",(_dir select 1)],["outDirZ",(_dir select 2)],
        ["inSpeed",_speed],["outSpeed",_speed],["dustness",_dust]
    ];
    // A capture made before the severity field carries none, and then the word
    // stays in the expression, which refuses the layer and keeps the fallback.
    if (_hit>=0) then {_vars set ["hit",_hit]};
    _vars
};
BRP_fnc_configExplosion={
    params ["_ammo","_pos",["_surface",""],["_hit",-1]];
    private _cacheKey=format ["%1|%2|%3",_ammo,_surface,_hit>=0];
    private _plan=BRP_impactCache get _cacheKey;
    if (isNil "_plan") then {
        _plan=[_ammo,_surface] call BRP_fnc_impactPlan;
        BRP_impactCache set [_cacheKey,_plan];
    };
    _plan params ["_effect","_key","_branch","_layers"];
    if (_layers isEqualTo []) exitWith {false};
    private _vars=[_surface,_ammo,_pos,_hit] call BRP_fnc_impactVars;
    private _made=0;private _mode="";
    {
        _x params ["_layerMode","_type","_cfg","_cloud"];
        if (count BRP_fxTransient<120) then {
            private _ps=objNull;
            if (_layerMode=="class") then {
                _ps="#particlesource" createVehicleLocal (ASLToAGL _pos);
                _ps setPosASL _pos;
                _ps setParticleClass _type;
                _ps setParticleFire [0,0,0];
                _mode=_layerMode;
            } else {
                _ps=[_pos,_x,_vars] call BRP_fnc_particleSource;
                if (!isNull _ps) then {_mode=_layerMode};
            };
            if (!isNull _ps) then {
                private _life=getNumber (_cfg >> "lifeTime");
                BRP_fxTransient pushBack [_ps,diag_tickTime+((_life max 0.06) min 10)];
                _made=_made+1;
            };
        };
    } forEach _layers;
    BRP_impactBranches set [_branch,(BRP_impactBranches getOrDefault [_branch,0])+1];
    if (_made>0) then {
        BRP_impactModes set [_mode,(BRP_impactModes getOrDefault [_mode,0])+1];
        BRP_impactResolved set [_branch,(BRP_impactResolved getOrDefault [_branch,0])+1];
    };
    // An old capture states no severity. A layer that reads it is refused, the
    // neutral dust stays, and the reason is named once per session.
    if (_hit<0 && {_made==0}) then {
        BRP_particleFail set ["no-severity",(BRP_particleFail getOrDefault ["no-severity",0])+1];
        if (!(BRP_impactLogged getOrDefault ["no-severity",false])) then {
            BRP_impactLogged set ["no-severity",true];
            diag_log format ["DREWSKI_IMPACT|branch=%1|ammo=%2|surface=%3|effect=%4|severity=absent|fallback=true",_branch,_ammo,_surface,_effect];
        };
    };
    if (!(BRP_impactLogged getOrDefault [_branch,false])) then {
        BRP_impactLogged set [_branch,true];
        diag_log format ["DREWSKI_IMPACT|branch=%1|ammo=%2|surface=%3|key=%4|effect=%5|layers=%6|made=%7|mode=%8",_branch,_ammo,_surface,_key,_effect,count _layers,_made,_mode];
    };
    _made>0
};
BRP_fnc_impact={
    params ["_pos"];
    // Recorded collision only; material was not captured, so use neutral dust.
    drop [["\A3\Data_F\ParticleEffects\Universal\Universal",16,7,1,0],"","Billboard",0,0.4,_pos,[0,0,0.6],0,1.275,1,0.1,[0.06,0.28,0.4],[[0.45,0.4,0.32,0.6],[0.45,0.4,0.32,0]],[0],0,0,"","",""];
};
