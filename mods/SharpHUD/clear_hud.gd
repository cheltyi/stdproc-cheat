extends Node

# Only the three full-screen image filters live below the HUD. Keep their order.
const WORLD_FILTERS := {
    &"ntsc": ["/root/Overlay/ntsc_shader", "res://assets/shaders/ntsc.gdshader", -3],
    &"sharpening": ["/root/Overlay/sharpening", "res://assets/shaders/sharpness.gdshader", -2],
    &"filter": ["/root/Overlay/CanvasLayer", "res://assets/shaders/dither.gdshader", -1],
}

var _window: Window
var _world_scale := 1.0
var _dolls: Array[TextureRect] = []

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    _window = get_tree().root
    _window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    _window.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR
    if RenderingServer.get_current_rendering_method() != "gl_compatibility" and _window.msaa_2d == Viewport.MSAA_DISABLED:
        _window.msaa_2d = Viewport.MSAA_2X
    _window.size_changed.connect(_resize, CONNECT_DEFERRED)
    _smooth_font(ThemeDB.fallback_font)
    get_tree().node_added.connect(_added)
    for control in _window.find_children("*", "Control", true, false):
        _added(control)
    _resize.call_deferred()

# Keep the 3D scene's original pixel budget when upscaling the canvas.
func _resize() -> void:
    if not is_instance_valid(_window) or not _window.is_inside_tree():
        return
    var factor := _window.get_stretch_transform().get_scale().abs()
    var target := clampf(1.0 / maxf(1.0, minf(factor.x, factor.y)), 0.25, 1.0)
    if is_equal_approx(_window.scaling_3d_scale, _world_scale) or is_equal_approx(_window.scaling_3d_scale, 1.0):
        _world_scale = target
        if not is_equal_approx(_window.scaling_3d_scale, target):
            _window.scaling_3d_scale = target
    set_process(_world_scale < 1.0)
    for image in _dolls:
        _size_doll(image)

func _process(_delta: float) -> void:
    # Applying any in-game settings preset resets the root 3D scale to 1.
    if _world_scale < 1.0 and is_equal_approx(_window.scaling_3d_scale, 1.0):
        _window.scaling_3d_scale = _world_scale

func _smooth_font(face: Font) -> void:
    if face is FontVariation:
        face = face.base_font
    if face is FontFile and face.fixed_size == 0 and not face.multichannel_signed_distance_field:
        if face.antialiasing == TextServer.FONT_ANTIALIASING_NONE:
            face.antialiasing = TextServer.FONT_ANTIALIASING_GRAY

func _added(node: Node) -> void:
    if not node is Control or node.get_viewport() != _window:
        return
    if node is Label or node is RichTextLabel or node is Button or node is LineEdit or node is TextEdit \
            or (node is TextureRect and node.name == &"paperdoll") or (node is ColorRect and WORLD_FILTERS.has(node.name)):
        _setup.call_deferred(node)

func _setup(control: Control) -> void:
    if not is_instance_valid(control) or not control.is_inside_tree() or control.get_viewport() != _window:
        return
    if control is ColorRect:
        var spec: Array = WORLD_FILTERS.get(control.name, [])
        var layer := control.get_parent() as CanvasLayer
        var mat := control.material as ShaderMaterial
        if not spec.is_empty() and layer and layer == get_node_or_null(spec[0]) and mat and mat.shader \
                and mat.shader.resource_path == spec[1]:
            layer.layer = spec[2]
        return
    if control is TextureRect:
        if _dolls.has(control):
            return
        _dolls.append(control)
        control.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
        var refresh := _size_doll.bind(control)
        control.visibility_changed.connect(refresh, CONNECT_DEFERRED)
        control.resized.connect(refresh, CONNECT_DEFERRED)
        control.tree_exiting.connect(_forget.bind(control), CONNECT_ONE_SHOT)
        _size_doll(control)
        return
    control.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
    if control is Label and control.label_settings:
        _smooth_font(control.label_settings.font)
    if control is RichTextLabel:
        for slot in ["normal_font", "bold_font", "italics_font", "bold_italics_font", "mono_font"]:
            _smooth_font(control.get_theme_font(slot))
    else:
        _smooth_font(control.get_theme_font("font"))

func _forget(image: TextureRect) -> void:
    _dolls.erase(image)
    var refresh := _size_doll.bind(image)
    if image.visibility_changed.is_connected(refresh):
        image.visibility_changed.disconnect(refresh)
    if image.resized.is_connected(refresh):
        image.resized.disconnect(refresh)

func _size_doll(image: TextureRect) -> void:
    if not is_instance_valid(image) or not image.is_inside_tree() or not image.is_visible_in_tree():
        return
    var tex := image.texture as ViewportTexture
    if not tex:
        return
    var owner_scene := tex.get_local_scene()
    var vp: SubViewport
    if owner_scene and not tex.viewport_path.is_empty():
        vp = owner_scene.get_node_or_null(tex.viewport_path) as SubViewport
    if not vp:
        vp = image.get_node_or_null("../../../../paperdoll_master/paperdoll_viewport") as SubViewport
    if not vp or vp.name != &"paperdoll_viewport":
        return
    var drawn := image.size * image.get_global_transform_with_canvas().get_scale().abs() * _window.get_stretch_transform().get_scale().abs()
    var side := clampi(ceili(roundf(maxf(drawn.x, drawn.y)) * 1.5 / 16.0) * 16, 192, 1024)
    if vp.size != Vector2i(side, side):
        vp.size = Vector2i(side, side)
    vp.msaa_3d = Viewport.MSAA_4X
