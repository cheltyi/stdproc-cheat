# Standard Procedures

This repository contains OfflinePractice, SharpHUD and the ImGui files used by the menu. The bundled ImGui library targets the 64-bit Windows build of the game, including Steam Proton.

## Installation

1. Close the game and open its installation folder in Steam using **Manage → Browse local files**.
2. Copy the `mods` and `addons` folders from this repository into that folder. Merge existing directories and keep the subfolder names intact.
3. Put [override.cfg](override.cfg) next to `Standard_Procedures.exe`. If you already have a custom configuration, back it up and merge the settings under the matching section headings.
4. Start the game. Press **Insert** in a session to toggle the practice menu. SharpHUD loads automatically.

The game should find `mods/OfflinePractice/practice.gd`, `mods/SharpHUD/clear_hud.gd` and `addons/imgui-godot/scripts/ImGuiConfig.gd` relative to the executable.

[ImGui for Godot license](mods/OfflinePractice/ImGui-LICENSE)
