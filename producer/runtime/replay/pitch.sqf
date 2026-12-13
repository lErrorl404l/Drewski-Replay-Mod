// Animation package presence: the addon classes that carry the layer assets.
// Pitch gestures are not driven from here. A recorded state that a loaded
// config declares is captured in the M367 page and played by name, so a pose
// pack adds nothing the recording does not already state, and no shipped build
// carries one.
private _patches = configFile >> "CfgPatches";
private _required = ["BR116Layer","BR117Core"];
_required pushBack "dr365b0";
private _missing = _required select { !(isClass (_patches >> _x)) };
DRM_pitchStatus = "";
if (count _missing == count _required) then {
    DRM_pitchStatus = "  |  pitch off";
} else {
    if (_missing isNotEqualTo []) then { DRM_pitchStatus = "  |  Drewski Replay Mod animation files missing (see RPT)"; };
};
diag_log format ["Drewski Replay Mod animation packages: %1/%2 loaded; missing=%3",count _required - count _missing,count _required,_missing];
