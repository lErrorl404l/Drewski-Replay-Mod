// Interface metrics. This display's space is measured in absolute units, whose
// height is safeZoneH: a control at value v draws at v/safeZoneH of the window,
// which is why vanilla fills the screen with h = safeZoneH. A size that is a
// fraction of the safe zone therefore carries the factor: one grid unit is
// safeZoneH/25 in height and safeZoneW/40 in width.
// Measured at safeZoneH 1.176 in a 768-tall window: a 7.2-unit block draws
// 217 px (0.283 of the window, stated 0.288); the same block without the factor
// draws 190 px (0.247), so the factor is required, not a double count.
BRP_layoutColumns = 40;
BRP_layoutRows = 25;
BRP_gridH = safeZoneH/BRP_layoutRows;
BRP_gridW = safeZoneW/BRP_layoutColumns;
// A side panel is a fifth of the window wide, so it carries its own tiers and
// not the full-width band's. A tier is stated in grid rows, so it keeps its
// proportion to the panel at every resolution and interface size: one row is
// 1/25 of the window height, so the body tier is a fortieth of the window and
// the clock is a nineteenth. Every tier sits inside BRP_fontBand, the fraction
// of the window height that reads without taking the view.
BRP_fontTimecode = 0.48;   // status clock: the largest line in a panel
BRP_fontBody = 0.34;       // rate, chunk, actors, revision, seek hint
BRP_fontHeading = 0.4;     // panel headings
BRP_fontPanel = 0.38;      // panel rows, buttons and the pause badge
BRP_fontGuide = 0.34;      // control guide, wrapped in its panel
BRP_fontBand = [0.012,0.02];
// The HUD is a video player: a status panel on the left, a controls panel on
// the right, and a scrubber in the gap between them along the bottom. A region
// is a fraction of the safe zone, so it keeps its proportion to the window at
// every resolution, interface size and monitor scale, and never a pixel size.
//
// The two panels take the same stated fraction of the safe zone width, one on
// each side, and the scrubber takes what is left between them.
// This table is the only place a region is placed. BRP_fnc_hudLayout reads it
// and BRP_fnc_compactTimeline draws from the rectangles it returns.
// Variant 0 is the side-by-side player. Variant 1 is chosen below 1.55, so a
// 4:3 window stacks the two panels and gives them the width instead of
// shrinking the type. 1.55 sits between 4:3 and 16:10, so a 16:10 window keeps
// the side-by-side layout even when the safe zone border trims the ratio. Both
// variants clear the menus bar at the top of the dialog and leave a margin
// under the scrubber.
BRP_layoutStackBelow = 1.55;
// Each side panel takes this fraction of the safe zone width, the same on both
// sides, at every aspect. The controls panel states the same value, so the
// scrubber is the gap that is left.
BRP_layoutSideFraction = 0.2;
// The margin to the safe zone edge, and the gutter between a panel and the
// scrubber, as fractions of the safe zone width.
BRP_layoutMargin = 0.012;
BRP_layoutGutter = 0.008;
// Rows of the safe zone's 25: the height the scrubber keeps at every aspect.
// The layout test weighs it, so any future edit to the table pays it here.
BRP_layoutScrubberMin = 2.0;
BRP_layoutTable = [
    // variant, key, x, y, width, height: fractions of the safe zone
    [0,"status",            0.012, 0.104, 0.2,   0.736],
    [0,"controls",          0.788, 0.104, 0.2,   0.736],
    [0,"scrubber",          0.22,  0.864, 0.56,  0.096],
    [0,"statusCollapsed",   0.012, 0.104, 0.2,   0.088],
    [0,"controlsCollapsed", 0.788, 0.104, 0.2,   0.088],
    [1,"status",            0.02,  0.104, 0.96,  0.312],
    [1,"controls",          0.02,  0.44,  0.96,  0.408],
    [1,"scrubber",          0.02,  0.864, 0.96,  0.096],
    [1,"statusCollapsed",   0.02,  0.104, 0.96,  0.088],
    [1,"controlsCollapsed", 0.02,  0.44,  0.96,  0.088]
];
// The rectangles are fractions of the safe zone, so the caller states the safe
// zone and the window's aspect, and gets the three regions plus the two
// collapsed variants back, one set per variant.
// The safe zone cannot state the aspect: its two numbers are the 4:3 view
// port's units, so a 16:9 window reports them equal (measured 1.17655 by
// 1.17642). The window's aspect is the only number that names the shape, so it
// is the third argument. A caller that cannot state it gets the square case,
// which stacks, because a squeezed player is worse than a tall one.
BRP_fnc_hudLayout = {
    params ["_w","_h",["_aspect",0]];
    if (_aspect<=0) then {_aspect=_w/(_h max 0.001);};
    private _stacked=_aspect<BRP_layoutStackBelow;
    private _variant=[0,1] select _stacked;
    private _rects=createHashMap;
    {
        if ((_x select 0)==_variant) then {
            _rects set [_x select 1,[_x select 2,_x select 3,_x select 4,_x select 5]];
        };
    } forEach BRP_layoutTable;
    _rects set ["stacked",_stacked];
    _rects
};
// The rows a collapsed panel hides. Its heading stays, so the panel opens again
// from either display.
BRP_hudStatusBody=[101,103,122,123,124,125];
BRP_hudControlsBody=[110,111,112,113,114,115,116,117,118,119,120,127,128,129];
// The controls the clean view draws. The dialog carries the full set, so a
// control in this list is the transport a viewer needs while the cursor is up,
// and the layout test refuses one that the layout does not place.
BRP_hudCleanControls=[100,101,102,103,104,105,106,107,108,109,121,122,123,124,125,127,128,129];
// A collapsed panel is a session choice. It is a global, so it survives the
// dialog closing and the layout being rebuilt.
if (isNil "BRP_statusCollapsed") then {BRP_statusCollapsed=false;};
if (isNil "BRP_controlsCollapsed") then {BRP_controlsCollapsed=false;};
// The safe zone the HUD was built from. A window resize, a new interface size
// or a monitor with other scaling moves it, and the layout is rebuilt.
BRP_uiSafeZone=[safeZoneW,safeZoneH];
diag_log format ["Drewski Replay Mod interface: safeZone=%1x%2 grid=%3x%4",safeZoneW,safeZoneH,BRP_gridW,BRP_gridH];
BRP_fnc_uiFollowSafeZone = {
    private _now=[safeZoneW,safeZoneH];
    if (_now isEqualTo BRP_uiSafeZone) exitWith {};
    private _was=BRP_uiSafeZone;
    BRP_uiSafeZone=_now;
    BRP_gridH=safeZoneH/BRP_layoutRows; BRP_gridW=safeZoneW/BRP_layoutColumns;
    // The regions are committed from the table, so they are laid out again in
    // place. The controls dialog creates its panels once, at open time, so it is
    // rebuilt; the selection, the search text and the roster scroll are globals
    // and survive the rebuild.
    private _overlay=uiNamespace getVariable ["BRP_overlay",displayNull];
    if (!isNull _overlay) then {[_overlay,false] call BRP_fnc_compactTimeline;};
    if (BRP_cursor) then {
        closeDialog 0; BRP_cursor=false;
        [] spawn {if (BRP_hud) then {call BRP_fnc_openControls;};};
    };
    diag_log format ["Drewski Replay Mod interface: safeZone %1x%2 -> %3x%4 grid=%5x%6",_was select 0,_was select 1,safeZoneW,safeZoneH,BRP_gridW,BRP_gridH];
};

BRP_fnc_clock = {
    params ["_ms"];
    private _s=floor (_ms/1000); private _m=floor (_s/60); private _h=floor (_m/60);
    private _pad={params ["_n"]; if (_n<10) then {"0"+str _n} else {str _n}};
    format ["%1:%2:%3",[_h] call _pad,[_m mod 60] call _pad,[_s mod 60] call _pad]
};
BRP_fnc_visibility = {
    showHUD [BRP_hud,false,false,false,false,false,false,false,false,false,BRP_hud];
    cameraEffectEnableHUD BRP_hud;
    private _overlay=uiNamespace getVariable ["BRP_overlay",displayNull];
    if (!isNull _overlay) then {{if (ctrlIDC _x!=121) then {_x ctrlShow (BRP_hud && {!BRP_cursor});};} forEach allControls _overlay;};
    // The HUD switch and the collapse switch are independent, so a collapsed
    // panel stays folded when the HUD comes back, and the panel that was
    // collapsed while the dialog was open folds here on the way out.
    if (!isNull _overlay && {BRP_hud && {!BRP_cursor}}) then {[_overlay,false] call BRP_fnc_compactTimeline;};
    call BRP_fnc_pausedState;
};
BRP_fnc_zoomTimeline = {
    params ["_factor"];
    private _width=(((BRP_window select 1)-(BRP_window select 0))*_factor) max 1000 min (BRP_duration max 1000);
    private _left=((call BRP_fnc_cursorTime)-_width/2) max 0 min ((BRP_duration-_width) max 0);
    BRP_window=[_left,(_left+_width) min (BRP_duration max 1)];
};
BRP_fnc_hintText = {"Tab menus | Space play | Arrows seek 15 s | M free camera | V night vision | H clean"};
// One line of feedback in the clean view's hint row, restored after two seconds.
// The controls dialog has its own readout, so a change made there needs no hint.
BRP_fnc_uiHint = {
    params ["_text"];
    private _d=uiNamespace getVariable ["BRP_overlay",displayNull];
    if (isNull _d) exitWith {};
    private _c=_d displayCtrl 104;
    if (isNull _c) exitWith {};
    _c ctrlSetStructuredText parseText format ["<t color='#E6C280'>%1</t>",_text];
    [_c] spawn {
        params ["_c"];
        sleep 2;
        if (!isNull _c) then {_c ctrlSetStructuredText parseText format ["<t color='#E6C280'>%1</t>",call BRP_fnc_hintText];};
    };
};
BRP_fnc_buildHud = {
    params ["_display","_interactive"];
    // Every position and font belongs to BRP_fnc_compactTimeline, which draws
    // from the rectangles BRP_fnc_hudLayout returns, so this function creates
    // the controls and sets their text and colour only.
    private _bg=_display ctrlCreate ["RscText",100]; _bg ctrlSetBackgroundColor [0.015,0.025,0.032,0.9];
    private _bgControls=_display ctrlCreate ["RscText",108]; _bgControls ctrlSetBackgroundColor [0.015,0.025,0.032,0.9];
    private _bgScrubber=_display ctrlCreate ["RscText",109]; _bgScrubber ctrlSetBackgroundColor [0.015,0.025,0.032,0.9];
    // Each heading is its panel's collapse switch, so the panel is opened and
    // closed from the same row that names it. The clean view has no mouse, so
    // there the heading is plain text.
    private _statusHead=_display ctrlCreate [["RscText","RscButton"] select _interactive,106];
    _statusHead ctrlSetText "DREWSKI REPLAY MOD  -"; _statusHead ctrlSetTextColor [0.7,0.88,0.89,1];
    private _controlsHead=_display ctrlCreate [["RscText","RscButton"] select _interactive,107];
    _controlsHead ctrlSetText "CONTROLS  -"; _controlsHead ctrlSetTextColor [0.7,0.88,0.89,1];
    if (_interactive) then {
        _statusHead ctrlSetTooltip "Collapse or expand the status panel. The state lasts for this replay.";
        _statusHead ctrlAddEventHandler ["ButtonClick",{[ctrlParent (_this select 0),"status"] call BRP_fnc_togglePanel;}];
        _controlsHead ctrlSetTooltip "Collapse or expand the controls panel. The state lasts for this replay.";
        _controlsHead ctrlAddEventHandler ["ButtonClick",{[ctrlParent (_this select 0),"controls"] call BRP_fnc_togglePanel;}];
    };
    private _title=_display ctrlCreate ["RscText",101]; _title ctrlSetTextColor [0.7,0.88,0.89,1];
    private _rate=_display ctrlCreate ["RscText",122]; _rate ctrlSetTextColor [0.7,0.88,0.89,1];
    private _chunk=_display ctrlCreate ["RscText",123]; _chunk ctrlSetTextColor [0.7,0.88,0.89,1];
    private _actors=_display ctrlCreate ["RscText",124]; _actors ctrlSetTextColor [0.7,0.88,0.89,1];
    private _revision=_display ctrlCreate ["RscText",125]; _revision ctrlSetTextColor [0.5,0.65,0.68,1];
    private _camera=_display ctrlCreate ["RscStructuredText",127];
    private _bar=_display ctrlCreate [["RscProgress", "RscXSliderH"] select (_interactive),102];
    if (_interactive) then {
        _bar ctrlAddEventHandler ["SliderPosChanged",{if (!(missionNamespace getVariable ["BRP_syncSlider",false])) then {[_this select 1] call BRP_fnc_seek;};}];
        _bar ctrlAddEventHandler ["MouseZChanged",{[[2, 0.5] select ((_this select 1)>0)] call BRP_fnc_zoomTimeline; true}];
    };
    private _range=_display ctrlCreate ["RscText",105]; _range ctrlSetTextColor [0.5,0.65,0.68,1];
    _bar ctrlSetTooltip "Drag to move through the replay. The mouse wheel zooms the timeline around the playhead.";
    // The guide is a paragraph in the panel, so it wraps. A single line of text
    // in a narrow panel would run past the edge.
    private _help=_display ctrlCreate ["RscStructuredText",103];
    _help ctrlSetStructuredText parseText "<t color='#A6B8C2'>Tab menus | H opens the controls guide.</t>";
    private _paused=_display ctrlCreate ["RscStructuredText",121]; _paused ctrlSetBackgroundColor [0.015,0.025,0.032,0.75]; _paused ctrlSetStructuredText parseText "<t align='center' shadow='2' size='2.6' color='#FFFFFF'>PAUSED</t>"; _paused ctrlCommit 0;
    if (_interactive) then {
        {
            _x params ["_label","_action"];
            private _rateMenu=_forEachIndex==1;
            private _button=_display ctrlCreate [["RscButton", "RscCombo"] select (_rateMenu),110+_forEachIndex];
            _button ctrlSetText _label;
            if (_rateMenu) then {
                {_button lbAdd _x;} forEach ["Speed 10%","Speed 25%","Speed 50%","Speed 1x","Speed 2x","Speed 4x"];
                _button lbSetCurSel (BRP_rates find BRP_rate);
                _button ctrlAddEventHandler ["LBSelChanged",{private _i=_this select 1; if (_i>=0 && {_i<count BRP_rates}) then {BRP_rate=BRP_rates select _i;};}];
            } else {_button ctrlAddEventHandler ["ButtonClick",_action];};
        } forEach [
            ["Play / pause",{[!BRP_playing] call BRP_fnc_pause;}],
            ["Playback rate",{}],
            ["+",{[0.5] call BRP_fnc_zoomTimeline;}],
            ["-",{[2] call BRP_fnc_zoomTimeline;}],
            ["Fit",{BRP_window=[0,BRP_duration max 1];}],
            ["Close",{closeDialog 0;}],
            ["Hide [H]",{BRP_hud=false; closeDialog 0; call BRP_fnc_visibility;}]
        ];
    } else {
        private _hint=_display ctrlCreate ["RscStructuredText",104];
        _hint ctrlSetStructuredText parseText format ["<t color='#E6C280'>%1</t>",call BRP_fnc_hintText];
        // The clean view has no cursor, so the transport rows show the state
        // and the key instead of a button. The dialog keeps the full set.
        private _cleanPlay=_display ctrlCreate ["RscText",128];
        _cleanPlay ctrlSetText "Play  (Space)";
        _cleanPlay ctrlSetTextColor [0.7,0.88,0.89,1];
        private _cleanSeek=_display ctrlCreate ["RscText",129];
        _cleanSeek ctrlSetText "Seek 15 s  (arrow keys)";
        _cleanSeek ctrlSetTextColor [0.5,0.65,0.68,1];
    };
    if (_interactive) then {
        private _smoothing=_display ctrlCreate ["RscCombo",117];
        {_smoothing lbAdd _x;} forEach ["Vehicle: Exact","Vehicle: Light 0.2 s","Vehicle: Medium 0.5 s","Vehicle: Heavy 1 s"];
        _smoothing lbSetCurSel BRP_vehicleFilterMode;
        _smoothing ctrlAddEventHandler ["LBSelChanged",{BRP_vehicleFilterMode=(_this select 1) max 0 min 3;}];
        _smoothing ctrlSetTooltip "Vehicle motion only. Higher smoothing adds lag and rounds turns. Shots and events keep their original times. Exact is the most faithful.";
        // Mouse sensitivity, in the row the clean view uses for its hint. It
        // scales the look and the orbit pan and tilt together.
        private _sensLabel=_display ctrlCreate ["RscText",118];
        private _sensDown=_display ctrlCreate ["RscButton",119]; _sensDown ctrlSetText "-";
        private _sensUp=_display ctrlCreate ["RscButton",120]; _sensUp ctrlSetText "+";
        _sensLabel ctrlSetText (call BRP_fnc_sensitivityText);
        _sensLabel ctrlSetTextColor [0.7,0.88,0.89,1];
        _sensLabel ctrlSetTooltip "Scales the mouse look and the orbit pan and tilt together, so their proportion does not change. [ and ] change it with the dialog closed.";
        _sensDown ctrlSetTooltip "Less sensitive";
        _sensUp ctrlSetTooltip "More sensitive";
        _sensDown ctrlAddEventHandler ["ButtonClick",{[-0.1] call BRP_fnc_adjustSensitivity;}];
        _sensUp ctrlAddEventHandler ["ButtonClick",{[0.1] call BRP_fnc_adjustSensitivity;}];
    };
    [_display,_interactive] call BRP_fnc_compactTimeline;
};
BRP_fnc_openControls = {
    if (!BRP_hud || {BRP_cursor}) exitWith {};
    createDialog "BRP_Controls"; BRP_cursor=true; BRP_keys=createHashMap; BRP_anchor=[];
    private _display=uiNamespace getVariable ["BRP_controls",displayNull];
    [_display,true] call BRP_fnc_buildHud;
    [_display] call BRP_fnc_navigationUI;
    // Lighting is a closed-by-default popover.
    _display displayAddEventHandler ["KeyDown",{_this call BRP_fnc_keyDown}];
    _display displayAddEventHandler ["KeyUp",{_this call BRP_fnc_keyUp}];
    _display displayAddEventHandler ["MouseButtonDown",{
        if ((_this select 1)==0 && {!([_this select 0,_this select 2,_this select 3] call BRP_fnc_uiHit)}) then {[[(_this select 2),(_this select 3)]] call BRP_fnc_pick;};
        false
    }];
    call BRP_fnc_visibility;
};
BRP_fnc_hudFrame = {
    if (!BRP_hud) exitWith {};
    private _d=if (BRP_cursor) then {uiNamespace getVariable ["BRP_controls",displayNull]} else {uiNamespace getVariable ["BRP_overlay",displayNull]};
    if (isNull _d) exitWith {};
    if (diag_tickTime<(_d getVariable ["BRP_hudNext",0])) exitWith {};
    _d setVariable ["BRP_hudNext",diag_tickTime+0.05];
    if (BRP_cursor) then {
        switch (_d getVariable ["BRP_panel",""]) do {
            case "lighting": {[_d] call BRP_fnc_lightUIFrame;};
            case "subjects": {[_d] call DRL_fnc_panelFrame;};
        };
        [_d] call BRP_fnc_navigationFrame;
    };
    private _cursor=call BRP_fnc_cursorTime;
    if (_cursor<(BRP_window select 0) || {_cursor>(BRP_window select 1)}) then {[1] call BRP_fnc_zoomTimeline;};
    private _mode=["Speed","FOV","Acceleration","Look smoothing"] select (BRP_wheelMode-1);
    private _setting=[BRP_speed,BRP_fov,BRP_acceleration,BRP_smoothing] select (BRP_wheelMode-1);
    private _cameraLabel=if (BRD_on) then {"DIRECTOR  |  "+(if (count BRD_shot>0) then {BRD_shot get "name"} else {"Scouting..."})} else {format ["%1  |  %2 %3",["FREE CAMERA", "FOLLOW"] select (BRP_follow>=0),_mode,_setting toFixed 2]};
    if (BRS_on) then {_cameraLabel="STUDIO  |  "+BRS_shotName;};
    if (DRC_mode=="vehicle") then {_cameraLabel=DRC_label};
    if (DRC_mode in ["walk","gun"]) then {private _value=[([DRC_gunSpeed,DRC_walkSpeed] select (DRC_mode=="walk")),BRP_fovTarget,BRP_acceleration,BRP_smoothing] select (BRP_wheelMode-1);_cameraLabel=format ["%1  |  Wheel %2: %3 %4",DRC_label,BRP_wheelMode,_mode,_value toFixed 2];if (DRC_mode=="walk") then {_cameraLabel=_cameraLabel+format ["  |  %1 m",DRC_height toFixed 2]}};
    if (DRC_mode=="helmet") then {_cameraLabel=format ["%1  |  FOV %2",DRC_label,BRP_fovTarget toFixed 2]};
    // A seek started while paused stays pending until playback moves the frame
    // loop, and the drawn cursor follows the pending target, so the title states
    // both: a window that moves is named as a seek, not read as playback.
    private _state=if (BRP_seekTarget>=0) then {
        private _seek=["SEEKING", "PREVIEW"] select (diag_tickTime<BRP_seekDeadline);
        if (!BRP_loading && {!BRP_playing}) then {"PAUSED + " + _seek} else {_seek}
    } else {if (BRP_loading) then {"LOADING"} else {["PAUSED", "PLAY"] select (BRP_playing)}};
    private _text={params ["_id","_value"]; private _c=_d displayCtrl _id; if (!isNull _c) then {_c ctrlSetText _value;};};
    private _rich={params ["_id","_value","_colour"]; private _c=_d displayCtrl _id; if (!isNull _c) then {_c ctrlSetStructuredText parseText format ["<t color='%1'>%2</t>",_colour,_value];};};
    [101,format ["%1 / %2   %3",[_cursor] call BRP_fnc_clock,[BRP_duration] call BRP_fnc_clock,_state]] call _text;
    [122,format ["RATE %1x",BRP_rate]] call _text;
    [123,format ["CHUNK %1",BRP_chunk max 0]] call _text;
    [124,format ["ACTORS %1",count BRP_context]] call _text;
    // The revision the replay states. It is element 12 of the manifest, the one
    // the exporter and the packer both read. version.sqf is read from disk by
    // the exporter and packed into the mission, but no file compiles it, so a
    // global from it is nil at run time and a label over it would print "any".
    private _revision=(BRP_manifest param [11,""]);
    private _revisionText=if (_revision isEqualType "" && {_revision!=""}) then {format ["REV %1",_revision]} else {""};
    [125,_revisionText] call _text;
    // The camera line and the guide wrap in the panel, and both are parsed only
    // when their text changes, because the frame runs twenty times a second.
    private _camera=_cameraLabel + (missionNamespace getVariable ["DRM_pitchStatus",""]);
    if ((_d getVariable ["BRP_cameraText",""])!=_camera) then {
        _d setVariable ["BRP_cameraText",_camera];
        [127,_camera,"#B3E0E3"] call _rich;
    };
    private _guide=("F9 bullets | F10 grenades | " + (if (BRD_on || BRS_on) then {"N next shot | B hold or release | M free | H clean | Tab menus"} else {switch DRC_mode do {case "walk":{"WASD walk | Shift run | Q up Z down | C helmet | M free"}; case "helmet":{"C helmet | K shoulder | G gun | J vehicle | M free"}; case "free":{"WASD move | Q Z up down | G gun J vehicle K shoulder C helmet | RMB orbit"}; case "gun":{"WASD Q Z offset | Wheel 1 speed 2 FOV 3 move 4 look | G next | K shoulder | M free"}; default {"WASD Q Z offset | Mouse aim | Wheel lens | J next | G gun K shoulder C helmet | M free"}}}));
    if ((_d getVariable ["BRP_guideText",""])!=_guide) then {
        _d setVariable ["BRP_guideText",_guide];
        [103,_guide,"#A6B8C2"] call _rich;
    };
    [105,format ["VISIBLE RANGE   %1  -  %2",[BRP_window select 0] call BRP_fnc_clock,[BRP_window select 1] call BRP_fnc_clock]] call _text;
    // The clean view shows the transport as text, so the play state and the
    // seek keys are on screen while the cursor is up.
    [128,["Play  (Space)","Pause  (Space)"] select BRP_playing] call _text;
    if (BRP_cursor) then {
        [110,["Play (Space)", "Pause (Space)"] select (BRP_playing)] call _text;
    };
    private _bar=_d displayCtrl 102;
    if (BRP_cursor) then {BRP_syncSlider=true; _bar sliderSetRange BRP_window; _bar sliderSetPosition _cursor; BRP_syncSlider=false;} else {
        _bar progressSetPosition ((_cursor-(BRP_window select 0))/(((BRP_window select 1)-(BRP_window select 0)) max 1));
    };
};
BRP_fnc_pick = {
    params ["_mouse"];
    private _best=0.045; private _selected=-1;
    {
        _x params ["_id","_p"];
        private _d=_mouse distance2D _p;
        if (_d<_best) then {_best=_d;_selected=_id;};
    } forEach (missionNamespace getVariable ["BR102_pickRows",[]]);
    if (_selected<0) exitWith {};
    BRP_selected=_selected;
    BRP_navSelected=_selected;
};
BRP_fnc_labels = {
    private _near=missionNamespace getVariable ["BR90_labels",[]];
    private _radius=3000 min BR102_range;
    private _origin=getPosASL BRP_camera;
    if (diag_tickTime >= (missionNamespace getVariable ["BR90_labelsDue",-1]) || {BRP_chunk!=(missionNamespace getVariable ["BR90_labelChunk",-1])} || {_radius!=(missionNamespace getVariable ["BR102_labelRadius",-1])} || {(_origin distanceSqr (missionNamespace getVariable ["BR90_labelOrigin",[0,0,0]]))>2500}) then {
        _near=[];
        {
            _x params ["_kind","_id","_o"];
            if (isNull _o) then {continue};
            private _visual=_o getVariable ["BRV43_visual",objNull];
            if (isObjectHidden _o && {isNull _visual}) then {continue};
            private _parent=objectParent _o;
            if (_kind==0 && {((crew _o) findIf {(_x getVariable ["BRP_id",-1])>=0})>=0}) then {continue};
            private _anchor=if (!isNull _visual) then {_visual} else {[_parent, _o] select (isNull _parent)};
            private _d2=(getPosASLVisual _anchor) distanceSqr _origin;
            if (_d2>_radius*_radius) then {continue};
            private _context=BRP_context getOrDefault [_id,[]];
            if (count _context!=6) then {continue};
            private _def=_context select 1;
            if (!isNull _parent && {!(_def param [7,false])}) then {continue};
            _near pushBack [_d2,_id,_o,_anchor,0];
        } forEach BR102_near;
        _near sort true;
        _near resize ((count _near) min 200);
        private _groups=createHashMap;
        {
            _x params ["","_id","_o","_anchor"];
            if (_anchor!=_o && {_anchor!=(_o getVariable ["BRV43_visual",objNull])}) then {
                private _key=_anchor getVariable ["BRP_id",-1];
                private _rows=_groups getOrDefault [_key,[]];
                _rows pushBack [_id,_forEachIndex];_groups set [_key,_rows];
            };
        } forEach _near;
        {
            _y sort true;
            {(_near select (_x select 1)) set [4,-0.032*_forEachIndex];} forEach _y;
        } forEach _groups;
        BR90_labels=_near; BR90_labelsDue=diag_tickTime+0.15; BR90_labelChunk=BRP_chunk; BR90_labelOrigin=_origin; BR102_labelRadius=_radius;
    };
    BR102_pickRows=[];
    {
        _x params ["","_id","_o","_anchor","_offset"];
        if (isNull _o) then {continue};
        private _visual=_o getVariable ["BRV43_visual",objNull];
        if (!isNull _visual) then {_anchor=_visual} else {if (isObjectHidden _o) then {continue}; _anchor=objectParent _o; if (isNull _anchor) then {_anchor=_o};};
        private _pos=ASLToAGL ((getPosASLVisual _anchor) vectorAdd [0,0,[0.8, 2] select (isNull _visual)]);
        private _screen=worldToScreen _pos;
        if (count _screen!=2) then {continue};
        private _c=BRP_context get _id; if (isNil "_c") then {continue}; private _def=_c select 1;
        private _expired=(_o getVariable ["BRP_dead",false]) && {BRP_time-(_c select 4)>30000};
        if (count _def>0 && {!_expired}) then {
            private _color=[[0.4,0.85,1,0.9],[1,0.5,0.38,0.9],[0.58,0.85,0.53,0.9],[0.85,0.8,0.66,0.9]] select (((_def select 6)-1) max 0 min 3);
            if (_id==BRP_selected) then {_color=[1,0.85,0.3,1];};
            // A label is rebuilt for every tracking row on every frame, so the
            // pieces are collected and joined once instead of appended in turn.
            private _pieces=[_def select 4];
            private _v=[(_c select 3) select 0] call BRP_fnc_payload;
            if ((_pieces select 0)!="") then {
                if (_o getVariable ["BRP_dead",false]) then {_pieces pushBack " [DEAD]";} else {
                    if (count _v>=23) then {
                        if ((_v select 5)||{(_v select 2)=="INCAPACITATED"}) then {_pieces pushBack " [DOWN]";};
                        // Field 6 is ACE handcuffs in older recordings and false in new ones.
                        // Fields 7 and 8 carry the engine captive flag, which covers surrender and escort.
                        if ((_v select 6) || {(_v select 7) || {(_v select 8)}}) then {_pieces pushBack " [RESTRAINED]";};
                    };
                };
            };
            drawIcon3D ["",_color,_pos,0,0,0,(_pieces joinString ""),1,0.025,"RobotoCondensed","center",false,0,_offset];
            BR102_pickRows pushBack [_id,[_screen select 0,(_screen select 1)+_offset]];
        };
    } forEach _near;
};
("BRP_HUD" call BIS_fnc_rscLayer) cutRsc ["BRP_Overlay","PLAIN"];
waitUntil {sleep 0.001; !isNull (uiNamespace getVariable ["BRP_overlay",displayNull])};
[(uiNamespace getVariable ["BRP_overlay",displayNull]),false] call BRP_fnc_buildHud;
call BRP_fnc_visibility;
