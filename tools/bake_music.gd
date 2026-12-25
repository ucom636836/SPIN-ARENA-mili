extends SceneTree
# Renders the background music to art/music/*.res for the web build.
#   godot --headless --path . --script res://tools/bake_music.gd
func _initialize() -> void:
    var box = load("res://scripts/game/jukebox.gd").new()
    for track in box.TRACKS:
        print(track, " ", error_string(ResourceSaver.save(box._wav(box.render(track), true), "res://art/music/%s.res" % track, ResourceSaver.FLAG_COMPRESS)))
    box.free()
    quit()
