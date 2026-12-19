extends Control

# A single HUD surface keeps labels upright even when the doll turns or falls.
const TEXT := Color("f6f7fa")
const DIM := Color("bbc6d2")
const MISSING := Color("576372")
const GOOD := Color("63e3b2")
const WARN := Color("ffc56a")
const LOW := Color("ff756f")
const DEAD := Color("afbac9")
const INK := Color("101820fa")
const STRIP := Color("2f3c47")
const BONES := [
    "head", "shoulders", "midsection", "tummy", "hips",
    "upper_arm_R", "forearm_R", "hand_R", "thigh_R", "shin_R", "foot_R",
    "upper_arm_L", "forearm_L", "hand_L", "thigh_L", "shin_L", "foot_L"
]
var faces: Array = []
var refresh := 0.0
var panel := StyleBoxFlat.new()
var font: Font

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    font = ThemeDB.fallback_font
    panel.bg_color = INK
    panel.set_corner_radius_all(5)
    panel.set_border_width_all(1)
    panel.border_color = Color("465663")

func _anchor(body: Node3D) -> Vector3:
    for key in ["midsection", "tummy", "shoulders", "hips", "head"]:
        var part := body.get(key) as Node3D
        if is_instance_valid(part) and part.is_inside_tree() and part.get("severed") != true:
            return part.global_position
    return body.global_position

func _health(value: float) -> Color:
    if value < 0:
        return MISSING
    if value < 0.5:
        return LOW.lerp(WARN, value * 2.0)
    return WARN.lerp(GOOD, value * 2.0 - 1.0)

func _part_color(part: Object) -> Color:
    if not is_instance_valid(part):
        return MISSING
    if part.get("severed") == true:
        return Color("343a44")
    if part.get("broken") == true:
        return Color("da4152")
    var hp = part.get("total_health")
    return _health(clampf(float(hp), 0.0, 1.0)) if hp != null else MISSING

func _ammo(item: Node) -> String:
    var mag = item.call("find_attachment", "magazine") if item.has_method("find_attachment") else null
    if not is_instance_valid(mag):
        mag = item.get("magazine")
    var count = item.get("bullets_left")
    var capacity = item.get("max_bullets")
    var chambers = item.get("chambers")
    if chambers is Dictionary and not chambers.is_empty():
        return "%d/%d" % [chambers.values().count(1), chambers.size()]
    if is_instance_valid(mag) and mag != item and mag.get("bullets_left") is int:
        var loaded := str(mag.get("bullets_left"))
        if mag.get("max_bullets") is int and mag.get("max_bullets") > 0:
            loaded += "/%d" % mag.get("max_bullets")
        if count is int and count > 0 and item.get("is_chambered_shell_active") != false:
            loaded += " +%d" % count
        return loaded
    if not count is int:
        return "—"
    if capacity is int and capacity > 0:
        return "%d/%d" % [count, capacity]
    return str(count)

func _equipment(body: Node3D) -> Array:
    var rows := []
    var seen := []
    for side in ["armR_manager", "armL_manager"]:
        var arm = body.get(side)
        if not is_instance_valid(arm):
            continue
        var item = arm.get("attached_item")
        if not is_instance_valid(item) or seen.has(item) or not ("bullet_spread" in item or "bullets_per_shot" in item):
            continue
        seen.append(item)
        var title = item.get("inventory_name")
        if not title or title == "Item":
            title = item.get("id")
            title = str(title).trim_prefix("weapon_").replace("_", " ").to_upper() if title else "Оружие"
        rows.append([str(title).replace("\n", " ").strip_edges(), _ammo(item)])
    if rows.is_empty():
        rows.append(["Без оружия", ""])
    return rows

func _stats(body: Node3D) -> Dictionary:
    var colors := PackedColorArray()
    var dead: bool = body.get("alive") == false
    for part in BONES:
        var tint := _part_color(body.get(part))
        colors.append(tint.lerp(DEAD, 0.72) if dead else tint)
    var blood = body.get("blood")
    var amount := clampf(float(blood), 0.0, 100.0) if blood != null else -1.0
    var title := str(body.get("displayname")).strip_edges() if body.get("displayname") else ""
    title = title.replace("\n", " ").replace("\r", " ").left(32)
    return {"title": title, "parts": colors, "blood": amount, "dead": dead, "items": _equipment(body)}

func reset() -> void:
    hide()
    faces.clear()
    refresh = 0.0

func update_view(camera: Camera3D, tracked: Dictionary, delta: float) -> void:
    if not is_instance_valid(camera) or not camera.current or tracked.is_empty() or size.x < 10 or size.y < 10:
        reset()
        return
    var bounds := camera.get_viewport().get_visible_rect()
    var unit := clampf(size.y / 900.0, 0.75, 1.4)
    var area := size / unit
    var occupied := [Rect2(area * 0.5 - Vector2(15,15), Vector2(30,30))]
    refresh -= delta
    faces.clear()
    for body in tracked:
        if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():
            continue
        var world := _anchor(body)
        if camera.is_position_behind(world):
            continue
        var point := camera.unproject_position(world)
        if not bounds.has_point(point):
            continue
        point = (point - bounds.position) / bounds.size * area
        if refresh <= 0.0 or tracked[body].is_empty():
            tracked[body] = _stats(body)
        var stats: Dictionary = tracked[body]
        var named := 18 if not stats.title.is_empty() else 0
        var extent := Vector2(182, 64 + named + 18 * (stats.items.size() - 1))
        var rect := _place(point, extent, area, occupied)
        occupied.append(rect.grow(3))
        faces.append([point, rect, stats, unit])
    if refresh <= 0.0:
        refresh = 0.12
    visible = not faces.is_empty()
    queue_redraw()

func _place(point: Vector2, extent: Vector2, area: Vector2, occupied: Array) -> Rect2:
    var offsets := [
        Vector2(24, -extent.y - 14), Vector2(-extent.x - 24, -extent.y - 14),
        Vector2(24, 14), Vector2(-extent.x - 24, 14),
        Vector2(-extent.x * 0.5, -extent.y * 2 - 20), Vector2(-extent.x * 0.5, extent.y + 20)
    ]
    var best := Rect2()
    var score := INF
    for offset in offsets:
        var top := (point + Vector2(offset)).clamp(Vector2(4,4), area - extent - Vector2(4,4)).round()
        var rect := Rect2(top, extent)
        var cost := 50000.0 if rect.grow(6).has_point(point) else 0.0
        for other in occupied:
            cost += rect.intersection(other).get_area()
        if cost < score:
            best = rect
            score = cost
            if score == 0:
                break
    return best

func _doll(c: PackedColorArray) -> void:
    draw_circle(Vector2(21, 12), 4, c[0], true, -1, true)
    draw_rect(Rect2(15, 17, 12, 4), c[1])
    draw_rect(Rect2(16, 22, 10, 4), c[2])
    draw_rect(Rect2(17, 27, 8, 4), c[3])
    draw_rect(Rect2(16, 32, 10, 4), c[4])
    for side in [-1, 1]:
        var i := 5 if side == -1 else 11
        draw_line(Vector2(21+8*side,18), Vector2(21+10*side,25), c[i], 3.5, true)
        draw_line(Vector2(21+10*side,26), Vector2(21+12*side,33), c[i+1], 3, true)
        draw_circle(Vector2(21+12*side,36), 2, c[i+2], true, -1, true)
        draw_line(Vector2(21+3*side,37), Vector2(21+4*side,44), c[i+3], 4, true)
        draw_line(Vector2(21+4*side,45), Vector2(21+5*side,53), c[i+4], 3.5, true)
        draw_line(Vector2(21+4*side,55), Vector2(21+8*side,55), c[i+5], 3, true)

func _fit(text: String, width: float) -> String:
    if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x <= width:
        return text
    var short := text.left(18)
    while not short.is_empty() and font.get_string_size(short + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x > width:
        short = short.left(-1)
    return short + "…"

func _draw() -> void:
    if faces.is_empty():
        return
    var zoom := Vector2.ONE * float(faces[0][3])
    draw_set_transform(Vector2.ZERO, 0, zoom)
    for face in faces:
        var p: Vector2 = face[0]
        var r: Rect2 = face[1]
        var link := p.clamp(r.position + Vector2(4,4), r.end - Vector2(4,4))
        var tone := DEAD if face[2].dead else WARN
        draw_line(p, link, INK, 3.0, true)
        draw_line(p, link, tone, 1.4, true)
        draw_circle(p, 4.5, INK, true, -1, true)
        draw_circle(p, 2.8, tone, true, -1, true)
    for face in faces:
        var box: Rect2 = face[1]
        var info: Dictionary = face[2]
        var level: float = info.blood
        var color := DEAD if info.dead else _health(level * 0.01)
        draw_set_transform((box.position * zoom).round(), 0, zoom)
        draw_style_box(panel, Rect2(Vector2.ZERO, box.size))
        if not info.title.is_empty():
            draw_string(font, Vector2(10,17), _fit(info.title, 162), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, TEXT)
            draw_set_transform(((box.position + Vector2(0,18)) * zoom).round(), 0, zoom)
        _doll(info.parts)
        draw_string(font, Vector2(43,21), "Погиб" if info.dead else "Кровь", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, DIM)
        var amount := "%d%%" % roundi(level) if level >= 0 else "—"
        if info.dead:
            amount = "Кровь " + amount
        draw_string(font, Vector2(43,21), amount, HORIZONTAL_ALIGNMENT_RIGHT, 129, 12 if info.dead else 15, color)
        draw_rect(Rect2(43,27,129,4), STRIP)
        if level > 0:
            draw_rect(Rect2(43,27,129 * level * 0.01,4), color)
        var y := 51
        for row in info.items:
            var count: String = row[1]
            var space := 129.0 - font.get_string_size(count, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
            draw_string(font, Vector2(43,y), _fit(row[0],space-6), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, TEXT)
            draw_string(font, Vector2(43,y), count, HORIZONTAL_ALIGNMENT_RIGHT, 129, 13, WARN)
            y += 18
