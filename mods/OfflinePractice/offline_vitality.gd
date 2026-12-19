extends RefCounted

# Session-only option. Read the game's single-player state for the active avatar.
var enabled := [true]
var available := false
var _actor: Node
var _spawn_timer: Timer
var _owns_protection := false

func _local_session(human: Node) -> bool:
    if not is_instance_valid(human) or not human.is_inside_tree() or human.is_queued_for_deletion():
        return false
    var net := human.get_node_or_null("/root/Network")
    if not net:
        return false
    var local_id = net.get("steam_id")
    var members = net.get("lobby_members")
    if local_id == null or human.get("id") != local_id or not members is Array:
        return false
    var mp := human.get_multiplayer()
    return mp != null and (not mp.has_multiplayer_peer() or mp.get_peers().is_empty())

func update(human: Node) -> void:
    available = _local_session(human) and "protected" in human and "blood" in human
    if not available or not enabled[0] or human.get("alive") != true:
        _release()
        return
    if not is_instance_valid(_actor) or _actor != human:
        _release()
        _actor = human
        _spawn_timer = human.get_node_or_null("spawn_protection_timer") as Timer
        if _spawn_timer:
            _spawn_timer.timeout.connect(_after_spawn)
    # The game's timer still runs normally, including its collision mask cleanup.
    if human.get("protected") == false:
        human.set("protected", true)
        _owns_protection = true
    # Bleeding and poison can drain blood independently of a new hit.
    if human.get("blood") < 100.0:
        human.set("blood", 100.0)

func _after_spawn() -> void:
    if is_instance_valid(_actor):
        update(_actor)

func _release() -> void:
    if is_instance_valid(_spawn_timer) and _spawn_timer.timeout.is_connected(_after_spawn):
        _spawn_timer.timeout.disconnect(_after_spawn)
    if _owns_protection and is_instance_valid(_actor):
        _actor.set("protected", false)
    _owns_protection = false
    _actor = null
    _spawn_timer = null

func reset() -> void:
    available = false
    _release()
