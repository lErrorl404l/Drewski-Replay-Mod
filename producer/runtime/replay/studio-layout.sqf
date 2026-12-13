BRP_fnc_toggleLighting={params ["_d"]; [_d,["lighting", "players"] select ((_d getVariable ["BRP_panel",""])=="lighting")] call BRP_fnc_panel;
};
BRP_fnc_compactLighting={
    params ["_d"];
    private _old=[safeZoneX+1.4*BRP_gridW,safeZoneY+1.5*BRP_gridH];
    {private _c=_d displayCtrl _x; private _p=ctrlPosition _c;
        _c ctrlSetPosition [safeZoneX+1.0*BRP_gridW+((_p select 0)-(_old select 0)),safeZoneY+2.25*BRP_gridH+((_p select 1)-(_old select 1)),(_p select 2),(_p select 3)];
        // The lighting panel lays out its own rows in lighting.sqf at 0.4 grid
        // units, so its font stays on that tier here. Raising it alone would
        // overlap rows this file does not place.
        _c ctrlSetFontHeight (0.4*BRP_gridH); _c ctrlCommit 0;
    } forEach [900,901,910,911,912,913,914,915,920,921,922,923,924,930,931,932,933,940,941,942,943,944,945,946,947,948];
};
BRP_fnc_uiHit={
    params ["_d","_mx","_my"]; private _hit=false;
    {private _c=_d displayCtrl _x; if (!isNull _c && {ctrlShown _c}) then {private _p=ctrlPosition _c; if (_mx>=(_p select 0) && {_mx<=(_p select 0)+(_p select 2)} && {_my>=(_p select 1)} && {_my<=(_p select 1)+(_p select 3)}) exitWith {_hit=true;};};} forEach [100,108,109,800,850,900,1000,1050,1100,1200,1300];
    _hit
};
// The HUD is drawn from the rectangles BRP_fnc_hudLayout returns, so a region
// moves by editing the table in hud.sqf and nothing here carries a size, a
// font or a position of its own.
// A region is a fraction of the safe zone. A row is [control, column, row,
// columns, rows, font tier] inside its region, in grid units of 40 columns and
// 25 rows, so a row keeps its place in a panel that changes width.
// The tiers are the same in both variants: a narrow window stacks the panels
// instead of shrinking the type. Tier 0 is the clock, 1 body, 2 heading,
// 3 panel, 4 guide.
BRP_fnc_compactTimeline={
    params ["_d","_interactive"];
    _d setVariable ["BRP_interactive",_interactive];
    private _g=BRP_gridH; private _gw=BRP_gridW;
    // getResolution states the screen in pixels first, then the field of view
    // ratio. The pixel pair is the window's shape: a profile with a 4:3 field of
    // view reports 1.3333 there on a 16:9 screen, so that number cannot place
    // the panels.
    private _resolution=getResolution;
    private _aspect=(_resolution select 0)/((_resolution select 1) max 1);
    private _layout=[safeZoneW,safeZoneH,_aspect] call BRP_fnc_hudLayout;
    private _stacked=_layout get "stacked";
    private _font=[BRP_fontTimecode,BRP_fontBody,BRP_fontHeading,BRP_fontPanel,BRP_fontGuide];
    private _place={
        params ["_id","_region","_dc","_dr","_cols","_rows","_tier"];
        private _c=_d displayCtrl _id;
        if (!isNull _c) then {
            _c ctrlSetPosition [
                safeZoneX+(_region select 0)*safeZoneW+_dc*_gw,
                safeZoneY+(_region select 1)*safeZoneH+_dr*_g,
                _cols*_gw,_rows*_g
            ];
            _c ctrlSetFontHeight ((_font select _tier)*_g);
            _c ctrlCommit 0;
        };
    };
    private _status=_layout get "status";
    private _controls=_layout get "controls";
    private _scrubber=_layout get "scrubber";
    if (BRP_statusCollapsed) then {_status=_layout get "statusCollapsed";};
    if (BRP_controlsCollapsed) then {_controls=_layout get "controlsCollapsed";};
    private _bgStatus=_d displayCtrl 100;
    if (!isNull _bgStatus) then {
        _bgStatus ctrlSetPosition [safeZoneX+(_status select 0)*safeZoneW,safeZoneY+(_status select 1)*safeZoneH,(_status select 2)*safeZoneW,(_status select 3)*safeZoneH];
        _bgStatus ctrlSetBackgroundColor [0.018,0.027,0.033,0.92]; _bgStatus ctrlCommit 0;
    };
    // The clean view keeps the controls panel and its transport rows; the
    // buttons and the combos belong to the dialog, so only they are absent.
    private _bgControls=_d displayCtrl 108;
    if (!isNull _bgControls) then {
        _bgControls ctrlSetPosition [safeZoneX+(_controls select 0)*safeZoneW,safeZoneY+(_controls select 1)*safeZoneH,(_controls select 2)*safeZoneW,(_controls select 3)*safeZoneH];
        _bgControls ctrlSetBackgroundColor [0.018,0.027,0.033,0.92]; _bgControls ctrlCommit 0;
    };
    private _bgScrubber=_d displayCtrl 109;
    if (!isNull _bgScrubber) then {
        _bgScrubber ctrlSetPosition [safeZoneX+(_scrubber select 0)*safeZoneW,safeZoneY+(_scrubber select 1)*safeZoneH,(_scrubber select 2)*safeZoneW,(_scrubber select 3)*safeZoneH];
        _bgScrubber ctrlSetBackgroundColor [0.018,0.027,0.033,0.92]; _bgScrubber ctrlCommit 0;
    };
    // A heading is the collapse switch in the dialog and plain text in the
    // clean view, which has no cursor to press it with.
    private _statusHead=_d displayCtrl 106;
    if (!isNull _statusHead) then {
        _statusHead ctrlSetText (if (_interactive) then {["DREWSKI REPLAY MOD  -","DREWSKI REPLAY MOD  +"] select BRP_statusCollapsed} else {"DREWSKI REPLAY MOD"});
    };
    private _controlsHead=_d displayCtrl 107;
    if (!isNull _controlsHead) then {
        _controlsHead ctrlSetText (if (_interactive) then {["CONTROLS  -","CONTROLS  +"] select BRP_controlsCollapsed} else {"CONTROLS"});
    };
    private _statusRows=if (_stacked) then {
        [[106,0.6,0.2,37.2,1.4,2],[101,0.6,1.7,8.0,1.6,0],
         [122,8.8,1.7,6.4,1.6,3],[123,15.4,1.7,6.4,1.6,3],[124,22.0,1.7,6.4,1.6,3],[125,28.6,1.7,9.2,1.6,3],
         [103,0.6,3.6,37.2,3.8,4]]
    } else {
        [[106,0.5,0.2,7.0,1.2,2],[101,0.5,1.6,7.0,1.3,0],
         [122,0.5,3.1,7.0,1.2,3],[123,0.5,4.5,7.0,1.2,3],[124,0.5,5.9,7.0,1.2,3],[125,0.5,7.3,7.0,1.2,3],
         [103,0.5,8.7,7.0,7.0,4]]
    };
    // Transport and camera in one column by side, two by stack, so every row
    // keeps a touch target at the narrowest panel. The clean view has 128 and
    // 129 in the rows the dialog gives 110 and 111: each display creates one
    // pair, so the two never share a row.
    private _controlsRows=if (_stacked) then {
        [[107,0.6,0.2,37.2,1.4,2],
         [110,0.6,1.7,18.0,1.7,3],[111,0.6,3.6,18.0,1.7,3],
         [128,0.6,1.7,18.0,1.7,3],[129,0.6,3.6,18.0,1.7,3],
         [112,0.6,5.5,1.8,1.7,3],[113,2.6,5.5,1.8,1.7,3],[114,4.6,5.5,13.8,1.7,3],
         [117,0.6,7.4,18.0,1.7,3],
         [118,19.4,1.7,9.0,1.7,3],[119,28.6,1.7,1.8,1.7,3],[120,30.6,1.7,1.8,1.7,3],
         [115,19.4,3.6,8.8,1.7,3],[116,28.4,3.6,8.8,1.7,3],
         [127,19.4,5.5,18.0,4.2,4]]
    } else {
        [[107,0.5,0.2,7.0,1.2,2],
         [110,0.5,1.6,7.0,1.5,3],[111,0.5,3.3,7.0,1.5,3],
         [128,0.5,1.6,7.0,1.5,3],[129,0.5,3.3,7.0,1.5,3],
         [112,0.5,5.0,1.4,1.5,3],[113,2.1,5.0,1.4,1.5,3],[114,3.7,5.0,3.8,1.5,3],
         [117,0.5,6.7,7.0,1.5,3],
         [118,0.5,8.4,4.8,1.5,3],[119,5.5,8.4,1.0,1.5,3],[120,6.7,8.4,1.0,1.5,3],
         [115,0.5,10.1,3.4,1.5,3],[116,4.1,10.1,3.4,1.5,3],
         [127,0.5,11.8,7.0,4.0,4]]
    };
    {
        _x params ["_id","_dc","_dr","_cols","_rows","_tier"];
        [_id,_status,_dc,_dr,_cols,_rows,_tier] call _place;
    } forEach _statusRows;
    {
        _x params ["_id","_dc","_dr","_cols","_rows","_tier"];
        [_id,_controls,_dc,_dr,_cols,_rows,_tier] call _place;
    } forEach _controlsRows;
    // The scrubber: the hint row, the bar, then its visible range, stacked in
    // the region's own width so it stretches between the two panels.
    [104,_scrubber,0,0.0,(_scrubber select 2)*BRP_layoutColumns,0.7,4] call _place;
    [102,_scrubber,0,0.8,(_scrubber select 2)*BRP_layoutColumns,1.0,3] call _place;
    [105,_scrubber,0,1.8,(_scrubber select 2)*BRP_layoutColumns,0.6,1] call _place;
    // The pause badge sits in the middle of the player in both variants.
    [121,[0,0,0,0],14.4,10.5,11.2,2.25,3] call _place;
    {private _c=_d displayCtrl _x; if (!isNull _c) then {_c ctrlShow !BRP_statusCollapsed;};} forEach BRP_hudStatusBody;
    {private _c=_d displayCtrl _x; if (!isNull _c) then {_c ctrlShow !BRP_controlsCollapsed;};} forEach BRP_hudControlsBody;
    // One line at open and one per safe zone, so a run without eyes still
    // records where the three regions landed and what each tier measures.
    if ((_d getVariable ["BRP_layoutLog",[]]) isNotEqualTo [safeZoneW,safeZoneH]) then {
        _d setVariable ["BRP_layoutLog",[safeZoneW,safeZoneH]];
        private _px={
            params ["_r"];
            format ["%1,%2 %3x%4",round ((_r select 0)*(_resolution select 0)),round ((_r select 1)*(_resolution select 1)),round ((_r select 2)*(_resolution select 0)),round ((_r select 3)*(_resolution select 1))]
        };
        private _tierPx=[];
        {_tierPx pushBack format ["%1px",round (_x*(_resolution select 1)/BRP_layoutRows)];} forEach _font;
        private _bandPx=[round ((BRP_fontBand select 0)*(_resolution select 1)),round ((BRP_fontBand select 1)*(_resolution select 1))];
        diag_log format ["Drewski Replay Mod hud layout: screen=%1x%2 safeZone=%3x%4 aspect=%5 stacked=%6 status=%7 controls=%8 scrubber=%9 (fractions of the safe zone)",_resolution select 0,_resolution select 1,safeZoneW,safeZoneH,_aspect,_stacked,_layout get "status",_layout get "controls",_layout get "scrubber"];
        diag_log format ["Drewski Replay Mod hud layout: status %1 px, controls %2 px, scrubber %3 px, tiers %4 px, band %5-%6 px",[_layout get "status"] call _px,[_layout get "controls"] call _px,[_layout get "scrubber"] call _px,_tierPx joinString " ",_bandPx select 0,_bandPx select 1];
    };
};
BRP_fnc_togglePanel={
    params ["_d","_key"];
    if (_key=="status") then {BRP_statusCollapsed=!BRP_statusCollapsed;} else {BRP_controlsCollapsed=!BRP_controlsCollapsed;};
    [_d,(_d getVariable ["BRP_interactive",true])] call BRP_fnc_compactTimeline;
};
