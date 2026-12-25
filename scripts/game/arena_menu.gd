extends CanvasLayer

signal started(league: bool, level: int)
signal resumed
signal camera_changed(mode: int)
signal saved_highlight_requested
signal display_changed          # M6.9: window, V-Sync or frame cap changed
signal effects_changed(on: bool)
signal perf_changed(on: bool)

const LEVELS := ["入門", "標準", "挑戰"]
const MODES := ["搶四分賽", "經典單局", "即時格鬥"]   # M9.0: the third is shown first
const RULES := [
    "先拿 4 分獲勝。青色軌道可加速，避開紅色缺口。\n停轉、倒地或時間勝 1 分，出界、落袋或爆裂 2 分，衝刺落袋 3 分。",
    "封閉式場地，單局定勝負。沒有加速軌和落袋區。\n讓對手先停轉或倒地。使用自訂零件時，也能以爆裂取勝。",
    "全程操控陀螺：WASD 移動、空白鍵衝刺、1 2 3 技能、R 終極技、Q E 道具。\n先讓對手裝甲歸零或停轉的一方獲勝。60 秒到時，裝甲比例高者勝。"
]
const TOUCH_BRAWL := "全程操控陀螺：左側拖曳移動，右側點按鈕衝刺、放技能、用道具。\n先讓對手裝甲歸零或停轉的一方獲勝。60 秒到時，裝甲比例高者勝。"
const TIPS := ["瞄準誤差較大，轉速較低", "沿用原本的電腦發射設定", "瞄準較集中，轉速較高"]
const BRAWL_TIPS := ["反應慢，傷害較低", "會閃避並靈活使用技能", "反應快，常用技能與閃避，傷害較高"]
var cup := false
var jukebox: Node            # M6.3: interface sounds and volumes; null in tests without audio
var sliders: Array[HSlider] = []
var camera_preferences
var camera_available := false
var camera_choice: OptionButton
var camera_tip: Label
var replay_tip: Label
const GameSettings := preload("res://scripts/game/game_settings.gd")
var game_settings              # M6.9: GameSettings; null in tests without it
var effects_locked := false     # started with -- no_fx
var prefs: VBoxContainer
var prefs_button: Button
var prefs_back: Button
var prefs_note: Label
var screen_choice: OptionButton
var size_choice: OptionButton
var fps_choice: OptionButton
var vsync_check: CheckButton
var effects_check: CheckButton
var perf_check: CheckButton
const CAMERA_TIPS := [
    "震動、拉近與慢動作。",
    "降低震動與拉近幅度，不啟用慢動作。",
    "關閉震動、撞擊拉近與慢動作，仍可切換跟隨鏡頭。"
]
var career := false
var profile := preload("res://scripts/game/career.gd").new()
var local_duel := false
var opponents: Array[Button] = []
var difficulty_label: Label
var difficulty_row: HBoxContainer
var field := 0
var fields: Array[Button] = []
var mode := 0
var level := 1
var settings: VBoxContainer
var shop := VBoxContainer.new()
var balance: Label
var notice: Label
var stock := GridContainer.new()
var tabs: Array[Button] = []
var category := 0
var shop_button: Button
var guide: VBoxContainer
var rules: Label
var tip: Label
var start: Button
var resume: Button
var help: Button
var back: Button
var modes: Array[Button] = []
var levels: Array[Button] = []

func _label(parent: Control, text: String, size: int, color := "e5efff") -> Label:
    var label := Label.new()
    label.text = text
    label.add_theme_font_size_override("font_size", size)
    label.add_theme_color_override("font_color", Color(color))
    parent.add_child(label)
    return label

# The heading of the panel or of one of its pages: centred, the text below stays left.
func _title(parent: Control, text: String, size: int, color := "e5efff") -> Label:
    var label := _label(parent, text, size, color)
    label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    return label

func _style(color: String, border: String) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = Color(color)
    style.set_corner_radius_all(8)
    style.set_border_width_all(2)
    style.border_color = Color(border)
    return style

func _button(parent: Control, title: String, action: Callable, primary := false) -> Button:
    var b := Button.new()
    b.text = title
    b.custom_minimum_size.y = 38
    b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    b.add_theme_font_size_override("font_size", 17)
    b.add_theme_stylebox_override("normal", _style("136470", "4ddbd8") if primary else _style("16263c", "293f59"))
    b.add_theme_stylebox_override("hover", _style("284365", "6da2cc"))
    b.add_theme_stylebox_override("pressed", _style("104e60", "4de8df"))
    b.add_theme_stylebox_override("focus", _style("00000000", "ffcd79"))
    b.add_theme_color_override("font_pressed_color", Color("72fff2"))
    b.pressed.connect(_sound.bind("press"))   # before the action, which may hide the menu
    b.pressed.connect(action)
    b.focus_entered.connect(_sound.bind("move"))
    b.mouse_entered.connect(_sound.bind("move"))
    parent.add_child(b)
    return b

func _sound(kind: String) -> void:
    if jukebox and visible:
        jukebox.play_ui(kind)

func _volume(value: float, bus: String) -> void:
    if jukebox:
        jukebox.set_volume(bus, value / 100.0)
        _sound("slide")

func show_replay_tip(message: String) -> void:
    replay_tip.text = message
    replay_tip.visible = not message.is_empty()


func _choose_camera(index: int) -> void:
    if not camera_available or camera_preferences == null:
        return
    if not camera_preferences.save_mode(index):
        camera_choice.select(camera_preferences.mode)
        camera_tip.text = "無法儲存鏡頭設定，已保留原設定。"
        camera_tip.show()
        return
    camera_tip.hide()
    camera_choice.tooltip_text = "鏡頭效果：" + CAMERA_TIPS[index]
    camera_changed.emit(index)
    _sound("press")


func _row(parent: Control) -> HBoxContainer:
    var row := HBoxContainer.new()
    row.add_theme_constant_override("separation", 10)
    parent.add_child(row)
    return row

func _ready() -> void:
    process_mode = Node.PROCESS_MODE_ALWAYS
    layer = 30
    var shade := ColorRect.new()
    shade.color = Color("050c1ce8")
    add_child(shade)
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.add_child(preload("res://scripts/game/menu_orbit.gd").new())
    var scroll := ScrollContainer.new()
    shade.add_child(scroll)
    scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    scroll.follow_focus = true
    var center := CenterContainer.new()
    center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    center.size_flags_vertical = Control.SIZE_EXPAND_FILL
    scroll.add_child(center)
    var panel := PanelContainer.new()
    var skin := _style("0b1629", "244461")
    skin.content_margin_left = 24
    skin.content_margin_right = 24
    skin.content_margin_top = 16
    skin.content_margin_bottom = 16
    panel.add_theme_stylebox_override("panel", skin)
    skin.shadow_color = Color("020813aa")
    skin.shadow_size = 16
    skin.border_width_top = 3
    center.add_child(panel)
    var box := VBoxContainer.new()
    box.custom_minimum_size.x = 560
    box.add_theme_constant_override("separation", 10)
    panel.add_child(box)
    var banner := _row(box)
    var spacer := Control.new()   # as wide as the version, so the name is centred
    spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    banner.add_child(spacer)
    var brand := _title(banner, "SPIN  ARENA", 32, "55ece5")
    var version := _label(banner, "競技場    /    " + preload("res://scripts/game/version.gd").VERSION, 16, "ffbd80")
    version.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    version.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    var intro := create_tween()
    brand.modulate.a = 0.0
    intro.tween_property(brand, "modulate:a", 1.0, 0.42)
    settings = VBoxContainer.new()
    box.add_child(settings)
    settings.add_theme_constant_override("separation", 6)
    var row := _row(settings)
    profile.restore()
    for title in ["玩家 vs CPU", "同機雙人", "八人錦標賽", "玩家生涯"]:
        var choice := _button(row, title, _opponent.bind(opponents.size() == 1, opponents.size() == 2, opponents.size() == 3))
        choice.toggle_mode = true
        opponents.append(choice)
    row = _row(settings)
    for i in MODES.size():
        var b := _button(row, MODES[i], _mode.bind(i))
        b.toggle_mode = true
        modes.append(b)
    row.move_child(modes[2], 0)
    row = _row(settings)
    for title in ["星環 · 標準", "冰川 · 低摩擦", "熔岩 · 高摩擦"]:
        var choice := _button(row, title, _field.bind(fields.size()))
        choice.toggle_mode = true
        fields.append(choice)
    rules = _label(settings, "", 15)
    rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    rules.custom_minimum_size.y = 64
    difficulty_label = _label(settings, "電腦難度", 15, "a4bed9")
    row = _row(settings)
    difficulty_row = row
    for i in LEVELS.size():
        var b := _button(row, LEVELS[i], _level.bind(i))
        b.toggle_mode = true
        levels.append(b)
    tip = _label(settings, "", 15, "ffcd79")
    row = _row(settings)
    resume = _button(row, "繼續對戰", _resume, true)
    start = _button(row, "開始對戰", _start, true)
    row = _row(settings)
    var saved := _button(row, "精彩回放", func(): saved_highlight_requested.emit())
    saved.tooltip_text = "觀看已儲存的精彩回放（結算時按 J 儲存）"
    shop_button = _button(row, "商店與圖鑑", _open_shop)
    _button(row, "任務與成就", _open_tasks)
    stats_button = _button(row, "生涯戰績", _records.bind(0))
    help = _button(row, "操作教學", _guide.bind(true))
    prefs_button = _button(row, "設定", _prefs.bind(true))
    if not OS.has_feature("web"):   # there, close the tab
        _button(row, "離開遊戲", get_tree().quit)
    replay_tip = _label(settings, "", 14, "a4bed9")
    replay_tip.hide()
    _prefs_page(box)
    box.add_child(records)
    records.hide()
    box.add_child(shop)
    shop.hide()
    balance = _title(shop, "", 19, "ffcf79")
    row = _row(shop)
    for i in 3:
        var tab := _button(row, profile.Parts.LABELS[i], _catalog.bind(i))
        tab.toggle_mode = true
        tabs.append(tab)
    var tasks := _button(row, "任務與成就", _catalog.bind(3))
    tasks.toggle_mode = true
    tabs.append(tasks)
    stock.columns = 2
    shop.add_child(stock)
    notice = _label(shop, "", 15, "75ece4")
    _button(shop, "返回選單", _shop.bind(false))
    guide = VBoxContainer.new()
    box.add_child(guide)
    guide.hide()
    guide.add_theme_constant_override("separation", 7)
    _title(guide, "操作教學", 23)
    for line in ["Q / E     切換雙方陀螺          F / G     開啟各自工坊",
            "雙人 P1    A/D 瞄準，W/S 轉速，空白鍵蓄力",
            "雙人 P2    ←/→ 瞄準，↑/↓ 轉速，Enter 蓄力",
            "放開即鎖定，雙方就緒後同步發射。可輪流蓄力。",
            "單人    方向鍵調整方向及轉速，空白鍵蓄力，放開發射。",
            "R            重打或進入下一局。搶四分賽按 N 重設比分。",
            "M           聲音開關    C 切換鏡頭    Esc    暫停並開啟選單",
            "畫面、音量、鏡頭與特效在「設定」調整並保存。F3 顯示效能。",
            "搶四分賽、經典單局    Z（P1）或 O（P2）預約技能，每局一次。",
            "觸控    碰一下螢幕就會顯示按鈕。拖曳瞄準與移動，按住蓄力鈕、放開發射。",
            "即時格鬥 P1    WASD 移動，空白鍵衝刺，1 2 3 技能，R 終極技，Q E 道具",
            "即時格鬥 P2    方向鍵移動，Enter 衝刺，J K L 技能，I 終極技，U O 道具"]:
        _label(guide, line, 17)
    back = _button(guide, "返回選單", _guide.bind(false), true)
    hide()

func _opponent(duel: bool, tournament := false, tour := false) -> void:
    career = tour
    opponents[3].set_pressed_no_signal(tour)
    fields[0].get_parent().visible = not tour
    cup = tournament
    opponents[2].set_pressed_no_signal(cup)
    modes[1].disabled = cup or career
    modes[2].disabled = cup or career
    _mode(0 if cup or career else mode)
    local_duel = duel
    opponents[0].set_pressed_no_signal(not duel and not cup and not career)
    opponents[1].set_pressed_no_signal(duel)
    difficulty_label.visible = not duel and not career
    difficulty_row.visible = not duel and not career
    tip.visible = not duel and not career

func _field(index: int) -> void:
    field = index
    for i in fields.size():
        fields[i].set_pressed_no_signal(i == index)

func open(league: bool, difficulty: int, continuing: bool, duel := false, index := 0, tournament := false, tour := false, brawl := false) -> void:
    _field(index)
    _opponent(duel, tournament, tour)
    _mode(2 if brawl and not tournament and not tour else (0 if league else 1))
    _level(difficulty)
    resume.visible = continuing
    start.text = "重開比賽（清除比分）" if continuing else "開始對戰"
    show()
    show_replay_tip("")
    prefs.hide()
    _guide(false)
    if continuing:
        resume.grab_focus()
    else:
        start.grab_focus()

func _mode(i: int) -> void:
    mode = i
    _level(level)   # the tip depends on the rules
    var touch := DisplayServer.is_touchscreen_available()
    rules.text = "單人淘汰賽，每輪搶 4 分。連勝三輪奪冠。\n其他場次由電腦模擬，對戰表" + ("點「進入比賽」繼續。" if touch else "按 R 繼續。") if cup else (TOUCH_BRAWL if touch and i == 2 else RULES[i])
    if career:
        rules.text = profile.summary() + "\n" + profile.route() + "\n" + profile.challenge_text() + "\n" + (profile.warning if profile.warning else "勝利晉級，敗北重挑。每場結算自動存檔。")
    for j in modes.size():
        modes[j].set_pressed_no_signal(i == j)

func _level(i: int) -> void:
    level = i
    tip.text = (BRAWL_TIPS if mode == 2 else TIPS)[i] + "　｜　新比賽生效"
    for j in levels.size():
        levels[j].set_pressed_no_signal(i == j)

func _guide(active: bool) -> void:
    settings.visible = not active
    guide.visible = active
    if active:
        back.grab_focus()
    else:
        help.grab_focus()

func _start() -> void:
    started.emit(mode == 0, level)

func _resume() -> void:
    resumed.emit()

func _input(event: InputEvent) -> void:
    if visible and event.is_action_pressed("ui_cancel"):
        get_viewport().set_input_as_handled()
        if records.visible:
            _close_records()
        elif shop.visible:
            _shop(false)
        elif guide.visible:
            _guide(false)
        elif prefs.visible:
            _prefs(false)
        elif resume.visible:
            _resume()

func _shop(active: bool) -> void:
    shop.visible = active
    settings.visible = not active
    if active:
        _catalog(category)
        tabs[category].grab_focus()
    else:
        _mode(mode)
        shop_button.grab_focus()

func _catalog(slot: int) -> void:
    category = slot
    for i in tabs.size():
        tabs[i].set_pressed_no_signal(i == slot)
    var count := 0
    for i in 3:
        for j in profile.RANK[i].size():
            if profile.unlocked(i, j):
                count += 1
    balance.text = "收藏 %d / 22     金幣 %d" % [count, profile.coins]
    notice.text = "點選價格直接購買，僅生涯需解鎖。稀有度不增加能力。"
    for child in stock.get_children():
        stock.remove_child(child)
        child.queue_free()
    if slot == 3:
        _tasks()
        return
    for j in profile.RANK[slot].size():
        var rank: int = profile.RANK[slot][j]
        var price: int = profile.COST[rank]
        var collected := profile.unlocked(slot, j)
        var info := ""
        match slot:
            0: info = "%d 輻" % profile.Parts.SPOKES[j]
            1: info = "%d mm" % profile.Parts.HEIGHT_MM[j]
            2: info = "摩擦 %.2f" % profile.Parts.MU[j]
        var title := "%s  %s  ·  %s\n%s" % [profile.TIERS[rank], profile.Parts.CATALOG[slot][j], info,
            "已收藏" if collected else "購買  %d 金幣" % price]
        var button := _button(stock, title, _buy.bind(slot, j))
        button.custom_minimum_size.y = 62
        button.icon = profile.Parts.part_art(slot, j)
        button.expand_icon = true
        button.add_theme_constant_override("icon_max_width", 52)
        button.add_theme_constant_override("h_separation", 12)
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.add_theme_color_override("icon_disabled_color", Color(1, 1, 1, 1.0 if collected else 0.5))
        button.disabled = collected or price > profile.coins or profile.blocked
        var tint := Color(["abc3da", "74eadb", "ae99ff", "ffc666"][rank])
        button.add_theme_color_override("font_color", tint)
        button.add_theme_color_override("font_disabled_color", tint)
        button.add_theme_stylebox_override("disabled", _style("0e2036", "253851"))

func _buy(slot: int, item: int) -> void:
    var message := profile.purchase(slot, item)
    _catalog(slot)
    notice.text = message
    tabs[slot].grab_focus()

func _open_tasks() -> void:
    category = 3
    _shop(true)

func _tasks() -> void:
    profile.refresh_day()
    balance.text = "生涯任務   %08d     金幣 %d" % [profile.day, profile.coins]
    notice.text = "每日任務於本機午夜重設，請當日領取。成就限領一次。"
    for i in profile.TASKS.size():
        var ready := profile.ready_to_claim(i)
        var status := "已領取" if profile.claimed & (1 << i) else ("領取" if ready else "進行中")
        var target: int = profile.TARGET[i]
        var caption := "%s  %d/%d\n%s  ·  %d 金幣" % [profile.TASKS[i],
            mini(profile.progress(i), target), target, status, profile.BONUS[i]]
        var b := _button(stock, caption, _claim.bind(i), ready)
        b.disabled = not ready or profile.blocked
        b.custom_minimum_size.y = 62
        b.add_theme_color_override("font_disabled_color", Color("abc3da"))
        b.add_theme_stylebox_override("disabled", _style("0e2036", "253851"))
        b.alignment = HORIZONTAL_ALIGNMENT_LEFT
        for state in ["normal", "hover", "pressed", "disabled"]:
            b.get_theme_stylebox(state).content_margin_left = 14   # no icon: keep the text off the border
    if profile.blocked:
        notice.text = profile.warning

func _claim(i: int) -> void:
    var message := profile.claim(i)
    _catalog(3)
    notice.text = message
    tabs[3].grab_focus()

func _open_shop() -> void:
    category = 0
    _shop(true)

var date_check := 0.0

func _process(delta: float) -> void:
    if not visible or not shop.visible or category != 3:
        return
    date_check += delta
    if date_check >= 1.0:
        date_check = 0.0
        var previous := profile.day
        profile.refresh_day()
        if previous != profile.day:
            _catalog(3)
            tabs[3].grab_focus()

var records := VBoxContainer.new()
var stats_button: Button
const PAGE_SIZE := 5

func _close_records() -> void:
    records.hide()
    settings.show()
    stats_button.grab_focus()

func _records(page: int) -> void:
    settings.hide()
    records.show()
    for child in records.get_children():
        records.remove_child(child)
        child.queue_free()
    _title(records, "生涯累計    %d 場    %d 勝    %d 敗    勝率 %s" % [
        profile.games, profile.wins, profile.games - profile.wins,
        profile.rate(profile.wins, profile.games)], 20, "ffcf79")
    _label(records, "近期勝率（最多 20 場）    " + profile.recent(), 17, "75ece4")
    var venues := _row(records)
    for i in 3:
        var cell := _label(venues, profile.Venue.NAMES[i] + "  " + profile.recent(i), 15, "b6cde8")
        cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    var size := profile.history.size()
    var pages := maxi(1, ceili(float(size) / PAGE_SIZE))
    _label(records, "對戰紀錄    日期  ·  對手  ·  場地  ·  比分（玩家在前）", 16, "ffcf79")
    if size == 0:
        _label(records, "完成一場生涯賽即可查看明細。舊版戰績保留於累計。", 16, "b6cde8")
    for i in range(page * PAGE_SIZE, mini(size, (page + 1) * PAGE_SIZE)):
        var entry: Array = profile.history[i]
        var won: bool = entry[2] > entry[3]
        var date := str(entry[0])
        _label(records, "#%d    %s/%s/%s    %s    %s    %d 比 %d    %s" % [
            profile.games - i, date.left(4), date.substr(4, 2), date.right(2),
            profile.Cup.NAMES[entry[1] % 7 + 1], profile.Venue.NAMES[entry[1] % 3],
            entry[2], entry[3], "勝" if won else "敗"], 17, "75ece4" if won else "ffab99")
    var nav := _row(records)
    var prev := _button(nav, "上一頁", _records.bind(page - 1))
    prev.disabled = page == 0
    _label(nav, "%d / %d" % [page + 1, pages], 16, "b6cde8")
    var next := _button(nav, "下一頁", _records.bind(page + 1))
    next.disabled = page + 1 >= pages
    var back := _button(nav, "返回選單", _close_records)
    back.grab_focus()

# ========================================
# M6.9 settings page
# ========================================

func _choice(row: HBoxContainer, title: String, items: Array, action: Callable) -> OptionButton:
    var name := _label(row, title, 15, "a4bed9")
    name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    var choice := OptionButton.new()
    choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    choice.custom_minimum_size.y = 32
    for item in items:
        choice.add_item(item)
    choice.item_selected.connect(action)
    row.add_child(choice)
    return choice


func _check(row: HBoxContainer, title: String, action: Callable) -> CheckButton:
    var check := CheckButton.new()
    check.text = title
    check.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    check.add_theme_font_size_override("font_size", 15)
    check.toggled.connect(action)
    row.add_child(check)
    return check


func _prefs_page(box: VBoxContainer) -> void:
    prefs = VBoxContainer.new()
    box.add_child(prefs)
    prefs.hide()
    prefs.add_theme_constant_override("separation", 8)
    _title(prefs, "設定", 23)
    _label(prefs, "顯示", 15, "ffbd80")
    var row := _row(prefs)
    screen_choice = _choice(row, "畫面", ["視窗", "全螢幕"], _set_screen)
    var sizes: Array = []
    for size in GameSettings.SIZES:
        sizes.append("%d × %d" % [size.x, size.y])
    size_choice = _choice(row, "視窗大小", sizes, _set_size)
    row = _row(prefs)
    vsync_check = _check(row, "垂直同步", _set_vsync)
    fps_choice = _choice(row, "幀率上限", ["30", "60", "120", "無上限"], _set_fps)
    _label(prefs, "聲音", 15, "ffbd80")
    row = _row(prefs)
    for pair in [["音樂", "Music"], ["音效", "SFX"]]:
        var name := _label(row, pair[0], 15, "a4bed9")
        name.custom_minimum_size.x = 40
        var slider := HSlider.new()
        slider.max_value = 100
        slider.step = 5
        slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
        slider.value = jukebox.volume[pair[1]] * 100.0 if jukebox else 0.0
        slider.editable = jukebox != null
        slider.value_changed.connect(_volume.bind(pair[1]))
        row.add_child(slider)
        sliders.append(slider)
    _label(prefs, "效果", 15, "ffbd80")
    row = _row(prefs)
    camera_choice = _choice(row, "鏡頭", ["完整", "柔和", "關閉"], _choose_camera)
    effects_check = _check(row, "戰鬥特效", _set_effects)
    perf_check = _check(row, "效能顯示（F3）", _set_perf)
    camera_tip = _label(prefs, "", 14, "ffab99")   # shown only when saving fails
    camera_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    camera_tip.hide()
    prefs_note = _label(prefs, "", 14, "a4bed9")
    prefs_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    prefs_back = _button(prefs, "返回選單", _prefs.bind(false), true)
    set_effects_available(camera_available)
    _sync_prefs()


func _sync_prefs() -> void:
    var usable := game_settings != null
    for control in [screen_choice, size_choice, fps_choice, vsync_check, effects_check, perf_check]:
        control.disabled = not usable
    if not usable:
        return
    screen_choice.select(1 if game_settings.fullscreen else 0)
    size_choice.select(game_settings.size_index)
    size_choice.disabled = game_settings.fullscreen
    fps_choice.select(game_settings.fps_index)
    vsync_check.set_pressed_no_signal(game_settings.vsync)
    effects_check.set_pressed_no_signal(game_settings.effects and not effects_locked)
    effects_check.disabled = effects_locked
    effects_check.tooltip_text = "以 -- no_fx 啟動，本次停用。" if effects_locked else "碰撞火花、入場、必殺技演出與鏡頭效果。下一局生效。"
    perf_check.set_pressed_no_signal(game_settings.perf)


# Camera effects need the effects director; it exists only while effects are on.
func set_effects_available(on: bool) -> void:
    camera_available = on
    if camera_choice == null:
        return
    var mode_now: int = camera_preferences.mode if on and camera_preferences != null else 2
    camera_choice.select(mode_now)
    camera_choice.disabled = not on
    camera_choice.tooltip_text = "鏡頭效果：" + (CAMERA_TIPS[mode_now] if on else "戰鬥特效關閉時不使用鏡頭效果。")


func _prefs(active: bool) -> void:
    settings.visible = not active
    prefs.visible = active
    if active:
        _sync_prefs()
        prefs_note.text = ""
        prefs_back.grab_focus()
    else:
        prefs_button.grab_focus()


func _store(note: String) -> void:
    _sound("press")
    prefs_note.text = note if game_settings.save() else "無法儲存設定，本次仍會套用。"


func _set_screen(index: int) -> void:
    game_settings.fullscreen = index == 1
    size_choice.disabled = game_settings.fullscreen
    _store("設定已保存。")
    display_changed.emit()


func _set_size(index: int) -> void:
    game_settings.size_index = index
    _store("設定已保存。")
    display_changed.emit()


func _set_vsync(on: bool) -> void:
    game_settings.vsync = on
    _store("設定已保存。")
    display_changed.emit()


func _set_fps(index: int) -> void:
    game_settings.fps_index = index
    _store("設定已保存。")
    display_changed.emit()


func _set_effects(on: bool) -> void:
    game_settings.effects = on
    _store("戰鬥特效設定已保存，下一局生效。")
    effects_changed.emit(on)


func _set_perf(on: bool) -> void:
    game_settings.perf = on
    _store("設定已保存。")
    perf_changed.emit(on)