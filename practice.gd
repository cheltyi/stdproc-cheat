extends Node

var saved := {}
var marks := {}
var marker_hud := preload("res://mods/OfflinePractice/practice_markers.gd").new()
var vitality := preload("res://mods/OfflinePractice/offline_vitality.gd").new()
var current: Node
var scan_time := 0.0
var host_view := false

var options := {"Center shots": [true], "Hip crosshair": [true], "Infinite ammo": [true], "No spread": [true], "No recoil": [true], "Markers": [true]}
var menu := false
var panel: Window
var mouse_owner: Node
var saved_free_mouse := false
var gui: Object
var mouse_mode := Input.MOUSE_MODE_CAPTURED
var extra: Node3D
var weapon: Node
var user_player: Node

func _ready() -> void:
    var layer := CanvasLayer.new()
    layer.layer = 89
    add_child(layer)
    layer.add_child(marker_hud)
    marker_hud.reset()
    _make_reticle()
    process_priority = 900
    process_physics_priority = -900
    process_mode = Node.PROCESS_MODE_ALWAYS

func _init_gui() -> void:
    if not FileAccess.file_exists("res://addons/imgui-godot/scripts/ImGuiConfig.gd"):
        return
    if not ClassDB.class_exists("ImGuiController"):
        var path := "autoload/ImGuiRoot"
        var previous = ProjectSettings.get_setting(path)
        ProjectSettings.set_setting(path, "*res://addons/imgui-godot/scripts/ImGuiRoot.gd")
        var result := GDExtensionManager.load_extension("res://mods/OfflinePractice/imgui-godot-native.gdextension")
        ProjectSettings.set_setting(path, previous)
        if result != GDExtensionManager.LOAD_STATUS_OK:
            return
    if not Engine.has_singleton("ImGuiController"):
        var root := Node.new()
        root.name = "ImGuiRoot"
        root.add_user_signal("imgui_layout")
        add_child(root)
        root.add_child(ClassDB.instantiate("ImGuiController"))
    if Engine.has_singleton("ImGuiAPI"):
        gui = Engine.get_singleton("ImGuiAPI")
        panel = Window.new()
        panel.title = "Offline Practice"
        panel.visible = false
        panel.force_native = true
        panel.transient = true
        panel.size = Vector2i(320, 244)
        panel.unresizable = true
        panel.initial_position = Window.WINDOW_INITIAL_POSITION_CENTER_MAIN_WINDOW_SCREEN
        panel.close_requested.connect(_close_panel)
        panel.window_input.connect(_panel_key)
        add_child(panel)
        Engine.get_singleton("ImGuiGD").Connect(_draw_panel)

func _panel_key(event: InputEvent) -> void:
    if event is InputEventKey and event.keycode in [KEY_INSERT, KEY_ESCAPE] and event.pressed and not event.echo:
        _close_panel.call_deferred()

func _open_panel() -> void:
    if menu or not is_instance_valid(current):
        return
    if not gui:
        _init_gui()
    if not gui:
        return
    mouse_mode = Input.mouse_mode
    menu = true
    # Player reads this before handling primary fire and selecting its mouse mode.
    mouse_owner = current
    saved_free_mouse = current.get("free_mouse_override") == true
    current.set("free_mouse_override", true)
    _stop_held_fire()
    _release_aim()
    _hide_extra()
    center_layer.hide()
    Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
    panel.title = "Freeplay | Host" if host_view else "Offline Practice"
    panel.size = Vector2i(264, 88) if host_view else Vector2i(320, 244)
    panel.show()
    Engine.get_singleton("ImGuiGD").SetMainViewport(panel)
    panel.grab_focus()

func _stop_held_fire() -> void:
    if not is_instance_valid(user_player):
        return
    for action in ["input_holding_primary_item_action", "input_holding_alt_primary_item_action"]:
        if action in user_player:
            user_player.set(action, false)

func _close_panel() -> void:
    if not menu:
        return
    menu = false
    Engine.get_singleton("ImGuiGD").SetMainViewport(get_tree().root)
    panel.hide()
    if is_instance_valid(mouse_owner):
        mouse_owner.set("free_mouse_override", saved_free_mouse)
    mouse_owner = null
    Input.mouse_mode = mouse_mode

func _input(event: InputEvent) -> void:
    if event is InputEventKey and event.pressed and not event.echo and is_instance_valid(current):
        if menu and event.keycode in [KEY_INSERT, KEY_ESCAPE]:
            _close_panel()
        elif event.keycode == KEY_INSERT:
            _open_panel()
        else:
            return
        get_viewport().set_input_as_handled()

func _draw_panel() -> void:
    if menu and is_instance_valid(current):
        gui.SetNextWindowPos(Vector2.ZERO)
        gui.SetNextWindowSize(Vector2(panel.size))
        if gui.Begin("Offline Practice", [], 39):
            gui.Text("FREEPLAY  /  HOST" if host_view else "OFFLINE PRACTICE")
            gui.Separator()
            if vitality.available and gui.Checkbox("God Mode", vitality.enabled):
                vitality.update(current)
            for title in options:
                if host_view and title != "Markers":
                    continue
                if gui.Checkbox(title, options[title]):
                    for item in saved.keys():
                        _restore(item)
                    scan_time = 0.0
            gui.Separator()
            gui.Text("Insert / Esc   Close")
        gui.End()

func _process(delta: float) -> void:
    if not is_instance_valid(current):
        _clear()
        return
    if not host_view:
        _crosshair()
    if menu or not options["Markers"][0] or not is_instance_valid(user_player) or get_tree().paused or get_node("/root/Globals").get("hud_hidden") == true:
        marker_hud.reset()
    else:
        marker_hud.update_view(user_player.get("camera") as Camera3D, marks, delta)

# The emitted round uses the local +Y axis of the shooter's rotation.
# Keep the muzzle and body attached to the game's animation.
var original_angles := {}
var ignored: Array[RID] = []
var last_loadout := []
var center_layer := CanvasLayer.new()

func _make_reticle() -> void:
    center_layer.layer = 90
    center_layer.hide()
    add_child(center_layer)
    var center := Control.new()
    center.mouse_filter = Control.MOUSE_FILTER_IGNORE
    center_layer.add_child(center)
    center.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
    for outline in [true, false]:
        for axis in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
            var line := Line2D.new()
            line.points = PackedVector2Array([axis * (3 if outline else 4), axis * (10 if outline else 9)])
            line.width = 4 if outline else 2
            line.default_color = Color(0, 0, 0, 0.8) if outline else Color.WHITE
            center.add_child(line)

func _release_aim() -> void:
    for item in original_angles:
        if is_instance_valid(item):
            item.set("original_shooter_rotation", original_angles[item])
    original_angles.clear()

func _exclude_body(node: Node) -> void:
    if node is CollisionObject3D:
        ignored.append(node.get_rid())
    for body in node.find_children("*", "CollisionObject3D", true, false):
        ignored.append(body.get_rid())

func _update_aim(held: Array) -> void:
    if held != last_loadout:
        _release_aim()
        last_loadout = held.duplicate()
        ignored.clear()
        _exclude_body(current)
        for gun in held:
            _exclude_body(gun)
    if held.is_empty() or menu or not options["Center shots"][0] or get_tree().paused \
            or user_player.get("input_thirdperson_state") != 0 or current.get("input_holding_freelook") == true \
            or current.get("is_ragdoll") == true or current.get("is_stunned") == true or current.get("alive") == false \
            or current.get("free_mouse_override") == true or user_player.get("input_holding_show_inventory") == true:
        _release_aim()
        return
    var camera := user_player.get("camera") as Camera3D
    if not camera or not camera.current or not camera.is_inside_tree():
        _release_aim()
        return
    var rect := camera.get_viewport().get_visible_rect()
    var pixel := rect.get_center()
    var start := camera.project_ray_origin(pixel)
    var forward := camera.project_ray_normal(pixel).normalized()
    var finish := start + forward * camera.far
    var ray := weapon.get("crosshair_raycast") as RayCast3D
    var mask := ray.collision_mask if ray else 0xffffffff
    var query := PhysicsRayQueryParameters3D.create(start, finish, mask, ignored)
    query.collide_with_areas = ray != null and ray.collide_with_areas
    var result := camera.get_world_3d().direct_space_state.intersect_ray(query)
    var point: Vector3 = result.get("position", finish)
    for gun in held:
        var shooter := gun.get("shooter") as Node3D
        if not shooter or not shooter.is_inside_tree() or not ("original_shooter_rotation" in gun):
            continue
        var mount := shooter.get_parent_node_3d()
        if not mount or shooter.top_level:
            continue
        if not original_angles.has(gun):
            original_angles[gun] = gun.get("original_shooter_rotation")
        # Never turn the shot backwards if the muzzle is past a near obstruction.
        var toward := point - shooter.global_position
        if toward.dot(forward) <= 0.001:
            toward = forward
        var local_dir := (mount.global_basis.inverse() * toward).normalized()
        var basis := Basis.from_euler(original_angles[gun], shooter.rotation_order)
        var aligned := Basis(Quaternion(basis.y, local_dir)) * basis
        gun.set("original_shooter_rotation", aligned.get_euler(shooter.rotation_order))

func _hide_extra() -> void:
    if is_instance_valid(extra):
        extra.hide()
    extra = null

func _crosshair() -> void:
    center_layer.hide()
    var ads: bool = current.get("input_movement_state") == 2
    if ads:
        extra = null
    else:
        _hide_extra()
    if menu or not is_instance_valid(weapon) or get_tree().paused:
        return
    if get_node("/root/Globals").get("hud_hidden") == true or not is_instance_valid(user_player) or user_player.get("input_holding_show_inventory") == true:
        return
    var sight := weapon.get("crosshair") as Node3D
    if original_angles.has(weapon):
        for gun in original_angles:
            if is_instance_valid(gun):
                var native := gun.get("crosshair") as Node3D
                if native:
                    native.hide()
        center_layer.visible = ads or options["Hip crosshair"][0]
        return
    if ads or not options["Hip crosshair"][0]:
        return
    var ray := weapon.get("crosshair_raycast") as RayCast3D
    var eye := current.get("eyespoint") as Node3D
    if not sight or not ray or not eye:
        return
    if not ray.enabled:
        ray.force_raycast_update()
    var point := ray.get_collision_point() if ray.is_colliding() else ray.to_global(ray.target_position)
    var direction := eye.global_position - point
    if direction.cross(Vector3.UP).length_squared() < 0.000001:
        return
    sight.global_position = point
    sight.look_at(eye.global_position, Vector3.UP, true)
    sight.show()
    extra = sight

func _is_offline(net: Node) -> bool:
    if not net or net.get("is_offline_lobby") != true:
        return false
    return not multiplayer.has_multiplayer_peer() or multiplayer.get_peers().is_empty()

func _host_freeplay(net: Node, world: Node) -> bool:
    if net.get("is_host") != true:
        return false
    var mode = world.get("gamemode")
    if not is_instance_valid(mode) or not mode.is_inside_tree() or mode.is_queued_for_deletion():
        return false
    var script := mode.get_script() as Script
    if not script:
        return false
    return script.get_global_name() == &"GamemodeFreeplay" or script.resource_path.get_basename() == "res://levels/gamemodes/freeplay/gamemode_freeplay"

func _physics_process(delta: float) -> void:
    var net := get_node_or_null("/root/Network")
    var world := get_node_or_null("/root/Globals")
    if not net or not world:
        _clear()
        return
    var offline := true
    var members = net.get("lobby_members")
    var player = world.call("get_player_by_id", net.get("steam_id"))
    if not is_instance_valid(player) or not net.call("is_authority", player):
        _clear()
        return
    var human = player.get("avatar")
    if not is_instance_valid(human) or human.get("authority") != true or not ("armR_manager" in human):
        _clear()
        return
    if not is_instance_valid(current) or current != human or host_view != (not offline):
        _clear()
        current = human
        host_view = not offline
    user_player = player
    vitality.update(human)
    if menu and is_instance_valid(mouse_owner):
        mouse_owner.set("free_mouse_override", true)
        _stop_held_fire()
    scan_time -= delta
    if scan_time <= 0.0:
        scan_time = 0.1
        _scan(world, net)
    if host_view:
        return
    _practice_weapons(human)

func _practice_weapons(human: Node) -> void:
    var held := []
    for side in ["armR_manager", "armL_manager"]:
        var arm = human.get(side)
        if is_instance_valid(arm):
            var item = arm.get("attached_item")
            if is_instance_valid(item) and "bullet_spread" in item and "recoil" in item:
                held.append(item)
                _refill(item)
                if "magazine" in item:
                    var mag = item.get("magazine")
                    if typeof(mag) == TYPE_OBJECT and is_instance_valid(mag):
                        _refill(mag)
                if not saved.has(item):
                    saved[item] = {}
                    for key in ["bullet_spread", "recoil"]:
                        if not options["No spread" if key == "bullet_spread" else "No recoil"][0]:
                            continue
                        if key == "bullet_spread" and "bullets_per_shot" in item and item.get("bullets_per_shot") > 1:
                            continue
                        var value = item.get(key)
                        if typeof(value) in [TYPE_FLOAT, TYPE_INT, TYPE_VECTOR2, TYPE_VECTOR3]:
                            saved[item][key] = value
                            item.set(key, value * 0)
    weapon = held.front() if not held.is_empty() else null
    _update_aim(held)
    for item in saved.keys():
        if not is_instance_valid(item) or not held.has(item):
            _restore(item)

func _refill(source: Object) -> void:
    if not options["Infinite ammo"][0]:
        return
    if "max_bullets" in source and "bullets_left" in source:
        var capacity = source.get("max_bullets")
        var count = source.get("bullets_left")
        if not (capacity is int and count is int) or capacity <= 0:
            return
        if "chambers" in source and "barrel" in source and source.has_method("set_chamber_active"):
            var chambers = source.get("chambers")
            if source.get("open") == true or not (chambers is Dictionary) or chambers.size() != capacity:
                return
            # Barrel.CHAMBER_STATE.ACTIVE is 1. Update the shell models too.
            for chamber in chambers.keys():
                if chambers[chamber] != 1:
                    source.call("set_chamber_active", chamber)
            source.set("bullets_left", chambers.values().count(1))
            return
        if count < capacity:
            source.set("bullets_left", capacity)

# Player.avatar is replaced on spawn, death and spectator transitions.
# Avoid scene-wide searches: UI previews can use the same Human scene.
func _scan(world: Node, net: Node) -> void:
    if not options["Markers"][0] or not world.has_method("get_all_players"):
        marks.clear()
        marker_hud.reset()
        return
    var members = net.get("lobby_members")
    var active := {}
    for peer in world.call("get_all_players"):
        if not is_instance_valid(peer) or peer == user_player or peer.is_queued_for_deletion():
            continue
        var id = peer.get("id")
        if not id is int or id == 0 or id == net.get("steam_id"):
            continue
        if host_view and (not members is Array or not members.has(id)):
            continue
        var body = peer.get("avatar")
        if not is_instance_valid(body):
            continue
        if body.get("possessing_human") == true:
            body = body.get("saved_avatar")
        if not is_instance_valid(body) or not body is Node3D or body == current:
            continue
        if not body.is_inside_tree() or body.is_queued_for_deletion() or not ("armR_manager" in body):
            continue
        if body.get("id") != id or body.get_world_3d() != current.get_world_3d():
            continue
        active[body] = marks.get(body, {})
    marks = active

func _restore(item) -> void:
    if is_instance_valid(item):
        for key in saved[item]:
            item.set(key, saved[item][key])
    saved.erase(item)

func _clear() -> void:
    vitality.reset()
    _release_aim()
    center_layer.hide()
    last_loadout.clear()
    ignored.clear()
    _hide_extra()
    weapon = null
    user_player = null
    _close_panel()
    for item in saved.keys():
        _restore(item)
    marks.clear()
    marker_hud.reset()
    current = null
    host_view = false
    scan_time = 0.0

func _exit_tree() -> void:
    _clear()
