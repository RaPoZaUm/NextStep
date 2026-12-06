-- Next Step: hotkeys and advanced options. Edit with a text editor, then restart the game.
-- Everyday options (pause while open, journal extras, recommendations, dump file) are in ..\config.ini
-- and can be changed in game with Mod Settings Menu, if you have it installed.
return {
    -- Key that writes the quest dump file. Any key name from the UE4SS Keybinds list,
    -- e.g. "F8", "F7", "NUM_ZERO". Never use F5 or F9: the game uses them for quicksave/quickload.
    Hotkey = "F8",

    -- Key that opens and closes the planner menu. Never F5 or F9 (quicksave/quickload).
    MenuHotkey = "F6",

    -- Optional controller button that opens and closes the menu, e.g. "Gamepad_Special_Left"
    -- (Xbox View). Off by default: some controllers/launchers never pass that button to the game.
    -- Other names: Gamepad_LeftThumbstick, Gamepad_RightThumbstick, Gamepad_DPad_Down, ...
    MenuGamepadButton = "",

    -- Wait this long after a save loads before the automatic dump (milliseconds).
    AutoDumpDelayMs = 8000,

    -- Developer tools (leave off) --------------------------------------------------------------
    LaunchOverlay = false,
    OverlayPath = "",
    Discovery = false,
    UiDiscovery = false,
}
