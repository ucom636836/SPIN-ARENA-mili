extends SceneTree
# M7.3 part art: thumbnails in the workshop selectors, the shop catalog and the VS card.
# godot --headless --fixed-fps 60 --script res://scripts/game/test_part_art.gd -- native_contact=off

const Workshop := preload("res://scripts/game/workshop.gd")
const Showcase := preload("res://scripts/game/showcase.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
    if not ok:
        failures += 1
        push_error(label)
        print("FAIL ", label)


func _initialize() -> void:
    run.call_deferred()


func run() -> void:
    # Every part and preset has its picture, at the size the UI expects.
    for slot in 3:
        for item in Workshop.CATALOG[slot].size():
            var art := Workshop.part_art(slot, item)
            check(art != null and art.get_size() == Vector2(256, 256), "part art %d %d" % [slot, item])
    for index in Workshop.PRESETS.size():
        var art := Workshop.preset_art(index)
        check(art != null and art.get_size() == Vector2(320, 320), "preset art %d" % index)

    var game = load("res://scenes/game/battle.tscn").instantiate()
    root.size = Vector2i(960, 540)
    root.add_child(game)
    await process_frame

    # Workshop selectors: one icon per item, matching the catalog order.
    var shop: Workshop = game.workshops[game.player]
    for slot in 3:
        var menu: OptionButton = shop.selectors[slot]
        check(menu.item_count == Workshop.CATALOG[slot].size(), "selector %d count" % slot)
        for item in menu.item_count:
            check(menu.get_item_icon(item) == Workshop.part_art(slot, item)
                and menu.get_item_text(item) == Workshop.CATALOG[slot][item], "selector %d item %d" % [slot, item])

    # Shop catalog: each card carries its part's picture, dimmed until collected.
    var profile = preload("res://scripts/game/career.gd").new()
    profile.prefix = "user://test_part_art_%d_" % Time.get_ticks_usec()
    profile.owned = 0
    game.menu.profile = profile
    game.menu._open_shop()
    for slot in 3:
        game.menu._catalog(slot)
        var cards: Array = game.menu.stock.get_children()
        check(cards.size() == Workshop.CATALOG[slot].size(), "catalog %d count" % slot)
        for item in cards.size():
            var card: Button = cards[item]
            check(card.icon == Workshop.part_art(slot, item) and card.expand_icon, "catalog %d card %d" % [slot, item])
            var alpha: float = card.get_theme_color("icon_disabled_color").a
            check(alpha == (1.0 if profile.unlocked(slot, item) else 0.5), "catalog %d card %d tint" % [slot, item])
    game.menu._shop(false)
    game.menu.hide()

    # VS card: a preset shows its assembly, a custom build its cap.
    game.player_type = 2
    game.cpu_type = 1
    game._new_battle()
    await process_frame
    var cards: Array = game.showcase.filter(func(n): return is_instance_valid(n) and n is Showcase.VsScreen)
    check(cards.size() == 1, "VS card shown")
    if cards.size() == 1:
        check(cards[0].pictures[0] == Workshop.preset_art(2) and cards[0].pictures[1] == Workshop.preset_art(1), "preset pictures")
    shop.apply(game.player, Vector3i(5, 0, 6))
    game._new_battle()
    await process_frame
    cards = game.showcase.filter(func(n): return is_instance_valid(n) and n is Showcase.VsScreen)
    check(cards.size() == 1 and shop.active, "VS card for a custom build")
    if cards.size() == 1:
        check(cards[0].pictures[0] == Workshop.part_art(0, 5) and cards[0].pictures[1] == Workshop.preset_art(1), "custom build shows its cap")

    for slot in 2:
        DirAccess.remove_absolute(ProjectSettings.globalize_path(profile.path(slot)))
    print("Part art failures: %d" % failures)
    if failures == 0:
        print("PART ART PASS")
    quit(1 if failures else 0)
