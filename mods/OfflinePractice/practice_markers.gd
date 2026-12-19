extends Control

# Project each connected body part. Labels stay in HUD pixels independently of depth.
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
# The radius covers the ends of the bones, including the crown and soles.
const RADII := [0.18, 0.18, 0.155, 0.15, 0.165,
    0.115, 0.108, 0.098, 0.135, 0.119, 0.151,
    0.115, 0.108, 0.098, 0.135, 0.119, 0.151]
var faces: Array = []
var refresh := 0.0
var panel := StyleBoxFlat.new()
var font: Font
var text_px := 13
var scale_ui := 1.0
var screen := Rect2()

func _ready() -> void:
    mouse_filter = Control.MOUSE_FILTER_IGNORE
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    font = ThemeDB.fallback_font
    panel.bg_color = Color("0d141ee3")
    panel.set_corner_radius_all(3)

func _body_box(body: Node3D, cam: Camera3D, view: Rect2, right: Vector3) -> Rect2:
    var lo := Vector2(INF, INF)
    var hi := -lo
    for i in BONES.size():
        var bone := body.get(BONES[i]) as Node3D
        if not is_instance_valid(bone) or not bone.is_inside_tree() or bone.get("severed") == true:
            continue
        var p := bone.global_position
        if cam.is_position_behind(p):
            continue
        var xy := cam.unproject_position(p)
        var edge := cam.unproject_position(p + right * float(RADII[i]))
        var radius := absf(edge.x - xy.x)
        if not xy.is_finite() or not is_finite(radius):
            continue
        lo = lo.min(xy - Vector2.ONE * radius)
        hi = hi.max(xy + Vector2.ONE * radius)
    if not lo.is_finite():
        return Rect2()
    var bounds := Rect2(lo, hi - lo)
    if not view.intersects(bounds):
        return Rect2()
    var mid := (bounds.get_center() - view.position) * size / view.size
    var extent := (bounds.size * size / view.size).max(Vector2(15, 22) * scale_ui)
    var pad := maxf(2.0, minf(extent.x, extent.y) * 0.045)
    var box := Rect2(mid - extent * 0.5, extent).grow(pad).intersection(screen)
    if box.size.x < 4.0 or box.size.y < 4.0:
        return Rect2()
    return Rect2(box.position.floor(), box.end.ceil() - box.position.floor())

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

func _measure(text: String) -> float:
    return ceilf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, text_px).x)

func _fit(text: String, width: float) -> String:
    if _measure(text) <= width:
        return text
    var short := text.left(24)
    while not short.is_empty() and _measure(short + "…") > width:
        short = short.left(-1)
    return short + "…"

func _typeset(info: Dictionary) -> void:
    var caption: String = info.title
    if info.dead:
        caption = "Погиб" if caption.is_empty() else caption + "  ·  Погиб"
    var max_width := minf(224.0 * scale_ui, screen.size.x)
    info.caption = _fit(caption, max_width - 12 * scale_ui)
    info.caption_w = _measure(info.caption)
    var width := 0.0
    var rows := []
    for row in info.items:
        var ammo_width := _measure(row[1])
        var gap := 10.0 * scale_ui if ammo_width > 0 else 0.0
        var name_text := _fit(row[0], max_width - 14 * scale_ui - gap - ammo_width)
        var line_w := _measure(name_text) + gap + ammo_width
        width = maxf(width, line_w)
        rows.append([name_text, row[1], line_w, ammo_width])
    info.rows = rows
    info.footer = Vector2(ceilf(width + 14 * scale_ui), ceilf((5 + 18 * rows.size()) * scale_ui))
    info.pct = "%d%%" % roundi(info.blood) if info.blood >= 0 else "—"
    info.pct_w = _measure(info.pct)

func reset() -> void:
    hide()
    faces.clear()
    refresh = 0.0

func update_view(camera: Camera3D, tracked: Dictionary, delta: float) -> void:
    if not is_instance_valid(camera) or not camera.current or tracked.is_empty() or size.x < 100 or size.y < 96:
        reset()
        return
    var view := camera.get_viewport().get_visible_rect()
    if not view.has_area():
        reset()
        return
    var next_screen := Rect2(Vector2.ZERO, size).grow(-4)
    if next_screen != screen:
        refresh = 0.0
        screen = next_screen
        text_px = clampi(roundi(size.y / 70.0), 12, 18)
        scale_ui = text_px / 13.0
    var right := camera.get_camera_transform().basis.x.normalized()
    refresh -= delta
    faces.clear()
    for body in tracked:
        if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():
            continue
        var box := _body_box(body, camera, view, right)
        if not box.has_area():
            continue
        if refresh <= 0.0 or not tracked[body].has("rows"):
            tracked[body] = _stats(body)
            _typeset(tracked[body])
        faces.append({"box": box, "info": tracked[body]})
    if refresh <= 0.0:
        refresh = 0.12
    var taken := []
    for face in faces:
        _layout(face, taken)
    visible = not faces.is_empty()
    queue_redraw()

func _within(origin: Vector2, extent: Vector2) -> Rect2:
    return Rect2(origin.round().clamp(screen.position, screen.end - extent), extent)

# The box stays registered to the model. Only the small labels may move.
func _free_rect(origin: Vector2, extent: Vector2, step: Vector2, taken: Array) -> Rect2:
    var best := Rect2()
    var score := INF
    for i in [0, 1, -1, 2, -2]:
        var test := _within(origin + step * float(i), extent)
        var cost := 0.0
        for other in taken:
            cost += test.intersection(other).get_area()
        if cost < score:
            best = test
            score = cost
            if score == 0.0:
                break
    taken.append(best.grow(2))
    return best

func _layout(face: Dictionary, taken: Array) -> void:
    var b: Rect2 = face.box
    var info: Dictionary = face.info
    var gap := roundf(5 * scale_ui)
    var bar_w := maxf(5, roundf(6 * scale_ui))
    var bar_x := b.position.x - gap - bar_w
    if bar_x < screen.position.x:
        bar_x = b.position.x + 2
    face.bar = Rect2(bar_x, b.position.y, bar_w, b.size.y)
    var fraction := clampf(info.blood * 0.01, 0, 1)
    face.fill = roundf((b.size.y - 2) * fraction)
    var pct_size := Vector2(info.pct_w + 4, text_px + 4)
    var pct_x: float = bar_x - pct_size.x - 2
    if pct_x < screen.position.x:
        pct_x = bar_x + bar_w + 3
    var pct_y := clampf(b.end.y - face.fill - pct_size.y * 0.5, b.position.y, maxf(b.position.y, b.end.y - pct_size.y))
    face.percent = _within(Vector2(pct_x, pct_y), pct_size)
    taken.append(face.percent)
    var doll_scale := clampf(b.size.y / 105.0, 0.76 * scale_ui, scale_ui)
    var doll_size := (Vector2(36, 60) * doll_scale).ceil()
    var doll_x := b.end.x + gap
    if doll_x + doll_size.x > screen.end.x:
        doll_x = b.end.x - doll_size.x - 3
    var doll_pos := Vector2(doll_x, b.end.y - doll_size.y)
    face.doll = _free_rect(doll_pos, doll_size, Vector2(doll_size.x + gap,0), taken)
    var center := b.get_center().x
    if not info.caption.is_empty():
        var header_size := Vector2(info.caption_w + 12 * scale_ui, 21 * scale_ui).ceil()
        var top := b.position.y - gap - header_size.y
        if top < screen.position.y:
            top = b.position.y + gap
        face.header = _free_rect(Vector2(center - header_size.x * 0.5, top), header_size, Vector2(0, -header_size.y - 2), taken)
    var foot_size: Vector2 = info.footer
    var y := b.end.y + gap
    if y + foot_size.y > screen.end.y:
        y = b.end.y - foot_size.y - 3
    face.footer = _free_rect(Vector2(center - foot_size.x * 0.5, y), foot_size, Vector2(0, foot_size.y + 2), taken)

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

func _outline(b: Rect2, color: Color) -> void:
    # Thin dark keyline keeps the outline legible against bright scenery.
    draw_rect(b, Color("040b11cf"), false, 3.0)
    draw_rect(b, color, false, 1.0)
    var corner := floorf(minf(11 * scale_ui, minf(b.size.x, b.size.y) * 0.22))
    if corner < 3:
        return
    for x in [-1, 1]:
        for y in [-1, 1]:
            var p := Vector2(b.end.x if x == 1 else b.position.x, b.end.y if y == 1 else b.position.y)
            var a := p - Vector2(x, 0) * corner
            var z := p - Vector2(0, y) * corner
            draw_polyline(PackedVector2Array([a,p,z]), color, 2.0)

func _vitals(face: Dictionary) -> void:
    var info: Dictionary = face.info
    var bar: Rect2 = face.bar
    var tone := DEAD if info.dead else _health(info.blood * 0.01)
    draw_rect(bar, INK)
    draw_rect(bar.grow(-1), STRIP)
    if face.fill > 0:
        draw_rect(Rect2(bar.position.x+1, bar.end.y-1-face.fill, bar.size.x-2, face.fill), tone)
    var pct: Rect2 = face.percent
    var origin := (pct.get_center() + Vector2(-info.pct_w * 0.5, text_px * 0.36)).round()
    draw_string_outline(font, origin, info.pct, HORIZONTAL_ALIGNMENT_LEFT, -1, text_px, 4, Color("050b11ec"))
    draw_string(font, origin, info.pct, HORIZONTAL_ALIGNMENT_LEFT, -1, text_px, tone)
    var doll: Rect2 = face.doll
    draw_style_box(panel, doll)
    var unit := doll.size.y / 60.0
    draw_set_transform(doll.get_center() - Vector2(21,32) * unit, 0, Vector2.ONE * unit)
    _doll(info.parts)
    draw_set_transform(Vector2.ZERO)

func _labels(face: Dictionary) -> void:
    var info: Dictionary = face.info
    if face.has("header"):
        var head: Rect2 = face.header
        draw_style_box(panel, head)
        var top := (head.get_center() + Vector2(-info.caption_w * 0.5, text_px * 0.36)).round()
        draw_string(font, top, info.caption, HORIZONTAL_ALIGNMENT_LEFT, -1, text_px, DEAD if info.dead else TEXT)
    var foot: Rect2 = face.footer
    draw_style_box(panel, foot)
    var y: float = foot.get_center().y + text_px * 0.36 - 9 * scale_ui * (info.rows.size()-1)
    for row in info.rows:
        var x := foot.get_center().x - float(row[2]) * 0.5
        draw_string(font, Vector2(x,y).round(), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, text_px, TEXT if row[1] else DIM)
        if row[1]:
            var count_pos := Vector2(x + row[2] - row[3], y).round()
            draw_string(font, count_pos, row[1], HORIZONTAL_ALIGNMENT_LEFT, -1, text_px, WARN)
        y += 18 * scale_ui

func _draw() -> void:
    for face in faces:
        _outline(face.box, DEAD if face.info.dead else TEXT)
    for face in faces:
        _vitals(face)
    for face in faces:
        _labels(face)
