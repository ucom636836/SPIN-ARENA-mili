extends RefCounted

const Cup := preload("res://scripts/game/tournament.gd")
const Venue := preload("res://scripts/game/venue.gd")
var prefix := "user://spin_career_"
var wins := 0
var games := 0
var xp := 0
var coins := 0
var last_slot := -1
var warning := ""
var blocked := false

# M7.2: one challenge per rival, a star for each one met (bit = rival - 1),
# and rivals that sharpen from the second season on.
const CHALLENGES := ["以出界、落袋或爆裂贏得一局", "在 3 局內拿下比賽", "對手最多得 1 分",
    "施放必殺技並贏下該局", "全場使用防禦型出賽", "以衝刺落袋得分", "完封對手（對手 0 分）"]
const FINISHES := ["out", "pocket", "burst", "dash"]
const STAR_XP := 20
const STAR_COINS := 15
var stars := 0

func season() -> int:
    return 1 + floori(wins / 7.0)

func challenge() -> int:
    return rival() - 1

func star_count() -> int:
    var n := 0
    for i in 7:
        if stars & (1 << i):
            n += 1
    return n

func challenge_text() -> String:
    var i := challenge()
    return "挑戰：%s  %s    星章 %d/7" % [CHALLENGES[i], "★" if stars & (1 << i) else "☆", star_count()]

# log: rounds played, the player's types per round, the reasons of the rounds
# the player won, and how many of those it won after casting its skill.
static func met(i: int, log: Dictionary, score: Vector2i) -> bool:
    if score.x < 4 or score.x <= score.y:
        return false
    var finishes: Array = log.get("finishes", [])
    var types: Array = log.get("types", [])
    match i:
        0:
            return finishes.any(func(reason): return reason in FINISHES)
        1:
            return int(log.get("rounds", 99)) <= 3
        2:
            return score.y <= 1
        3:
            return int(log.get("skill_wins", 0)) > 0
        4:
            return not types.is_empty() and types.all(func(kind): return kind == 1)
        5:
            return "dash" in finishes
        6:
            return score.y == 0
    return false

# Aim error multiplier and spin bonus for this season's rivals.
func season_boost() -> Vector2:
    var extra := mini(season() - 1, 3)
    return Vector2(1.0 - 0.133 * extra, 100.0 * extra)

func level() -> int:
    return 1 + floori(xp / 100.0)

func rival() -> int:
    return wins % 7 + 1

func difficulty() -> int:
    return mini(2, floori(wins / 3.0))

func summary() -> String:
    return "Lv.%d   XP %d/100   金幣 %d   %d 勝 %d 敗" % [level(), xp % 100, coins, wins, games - wins]

func route() -> String:
    return "第 %d 季  %d/7   對手 %s   %s場   %s" % [season(), rival(),
        Cup.NAMES[rival()], Venue.NAMES[wins % 3], ["入門", "標準", "挑戰"][difficulty()]]

func path(slot: int) -> String:
    return prefix + str(slot) + ".json"

func read_slot(slot: int) -> Dictionary:
    var file := FileAccess.open(path(slot), FileAccess.READ)
    if not file or file.get_length() > 4096:
        return {}
    var parser := JSON.new()
    if parser.parse(file.get_as_text()) != OK:
        return {}
    var data = parser.data
    if not data is Dictionary or data.get("version") not in [1.0, 2.0, 3.0, 4.0, 5.0]:
        return {}
    if data.version == 1:
        data.owned = 0.0
        data.revision = data.get("games")
    if data.version < 3:
        for key in TASK_KEYS:
            data[key] = 0.0
    if data.version < 5:
        data.stars = 0.0
    for key in TASK_KEYS + ["games", "wins", "xp", "coins", "revision", "owned", "stars"]:
        var n = data.get(key)
        if not n is float or n < 0 or n > 1000000000 or floor(n) != n:
            return {}
    if data.wins > data.games or data.owned >= 4194304 or data.revision < data.games or data.stars >= 128:
        return {}
    if data.day > 99991231 or data.daily_games > data.games or data.daily_wins > mini(data.wins, data.daily_games) or data.claimed >= 64:
        return {}
    if data.version < 4:
        data.history = []
    if not valid_history(data.get("history"), int(data.games), int(data.wins)):
        return {}
    return data

func restore() -> void:
    var invalid := false
    for slot in 2:
        if not FileAccess.file_exists(path(slot)):
            continue
        var data := read_slot(slot)
        if data.is_empty():
            invalid = true
        elif last_slot < 0 or data.revision > revision:
            revision = int(data.revision)
            history = data.history
            owned = int(data.owned)
            stars = int(data.stars)
            games = int(data.games)
            wins = int(data.wins)
            xp = int(data.xp)
            coins = int(data.coins)
            for key in TASK_KEYS:
                set(key, int(data[key]))
            last_slot = slot
    blocked = invalid and last_slot < 0
    if invalid:
        warning = "無有效存檔，暫停寫入" if blocked else "已從備份恢復"

func save() -> bool:
    if blocked:
        return false
    var slot := 1 if last_slot == 0 else 0
    var file := FileAccess.open(path(slot), FileAccess.WRITE)
    if not file:
        return false
    var snapshot := {"version":5, "stars":stars, "history":history, "revision":maxi(revision+1, games), "owned":owned, "games":games, "wins":wins, "xp":xp, "coins":coins}
    for key in TASK_KEYS:
        snapshot[key] = get(key)
    file.store_string(JSON.stringify(snapshot))
    file.close()
    var data := read_slot(slot)
    if data.is_empty() or data.history != history or data.games != games or data.wins != wins or data.xp != xp or data.coins != coins or data.owned != owned or data.stars != stars or data.revision != maxi(revision+1, games):
        return false
    for key in TASK_KEYS:
        if data[key] != get(key):
            return false
    last_slot = slot
    revision = int(data.revision)
    return true

const LIMIT := 20
var history: Array = []

# Newest first. Wins before kickoff determine both opponent and venue.
func valid_history(rows, total: int, victories: int) -> bool:
    if not rows is Array or rows.size() > mini(LIMIT, total):
        return false
    for row in rows:
        if not row is Array or row.size() != 4:
            return false
        for i in 4:
            var n = row[i]
            if not n is float or n < 0 or n > [99991231, 1000000000, 6, 6][i] or floor(n) != n:
                return false
            row[i] = int(n)
        if maxi(row[2], row[3]) < 4 or mini(row[2], row[3]) >= 4:
            return false
        if row[2] > row[3]:
            victories -= 1
        total -= 1
        if row[1] != victories or victories > total:
            return false
    return true

func rate(count_won: int, total: int) -> String:
    return "%.1f%%" % (100.0 * count_won / total) if total else "—"

func recent(venue := -1) -> String:
    var count := 0
    var victories := 0
    for row in history:
        if venue == -1 or row[1] % 3 == venue:
            count += 1
            if row[2] > row[3]:
                victories += 1
    return "%d/%d  %s" % [victories, count, rate(victories, count)]

func reward(won: bool, score: Vector2i, log := {}) -> String:
    history.push_front([int(Time.get_date_string_from_system().replace("-", "")), wins, score.x, score.y])
    if history.size() > LIMIT:
        history.pop_back()
    var old := level()
    var finale := won and rival() == 7
    var gain := 10
    var gold := 5
    var starred := won and met(challenge(), log, score)
    if won:
        gain = 40 + 10 * difficulty() + (50 if finale else 0)
        gold = 20 + 5 * difficulty() + (50 if finale else 0)
        if starred:
            gain += STAR_XP
            gold += STAR_COINS
            stars |= 1 << challenge()
        wins += 1
    refresh_day()
    daily_games += 1
    if won:
        daily_wins += 1
    games += 1
    xp += gain
    coins += gold
    warning = "" if save() else "存檔失敗，僅本次有效"
    return "%s%s  +%d XP  +%d 金幣  Lv.%d%s  %s" % [
        "賽季冠軍" if finale else ("晉級" if won else "再接再厲"),
        "  ★ 挑戰達成" if starred else ("  挑戰未達成" if won else ""), gain, gold, level(),
        " 升級！" if level() > old else "", "已存檔" if warning.is_empty() else warning]

const Parts := preload("res://scripts/game/workshop.gd")
const TIERS := ["基本", "精良", "稀有", "史詩"]
const COST := [0, 20, 40, 70]
const RANK := [[0, 1, 0, 2, 0, 2, 0, 3], [0, 1, 0, 0, 0, 3], [1, 0, 1, 2, 0, 0, 3, 0]]
var owned := 0
var revision := 0

func bit(slot: int, item: int) -> int:
    return 1 << ([0, 8, 14][slot] + item)

func unlocked(slot: int, item: int) -> bool:
    return RANK[slot][item] == 0 or (owned & bit(slot, item)) != 0

func allowed(parts: Vector3i) -> bool:
    for slot in 3:
        if not unlocked(slot, parts[slot]):
            return false
    return true

func purchase(slot: int, item: int) -> String:
    if slot < 0 or slot >= 3 or item < 0 or item >= RANK[slot].size():
        return "無效零件"
    if unlocked(slot, item):
        return "已收藏"
    var price: int = COST[RANK[slot][item]]
    if coins < price:
        return "金幣不足"
    coins -= price
    owned |= bit(slot, item)
    if not save():
        coins += price
        owned &= ~bit(slot, item)
        return "無法存檔，未扣款"
    warning = ""
    return "已解鎖 %s，可在生涯工坊套用" % Parts.CATALOG[slot][item]

const TASK_KEYS := ["day", "daily_games", "daily_wins", "claimed"]
const TASKS := ["每日 · 完賽一次", "每日 · 贏得一場", "每日 · 完賽三次",
    "成就 · 生涯首勝", "成就 · 完成十場", "成就 · 首季冠軍"]
const TARGET := [1, 1, 3, 1, 10, 7]
const BONUS := [5, 10, 15, 15, 30, 50]
var day := 0
var daily_games := 0
var daily_wins := 0
var claimed := 0

func refresh_day(today := int(Time.get_date_string_from_system().replace("-", ""))) -> void:
    if today > day:
        day = today
        daily_games = 0
        daily_wins = 0
        claimed &= ~7

func progress(i: int) -> int:
    return [daily_games, daily_wins, daily_games, wins, games, wins][i]

func ready_to_claim(i: int) -> bool:
    return i >= 0 and i < TASKS.size() and not (claimed & (1 << i)) and progress(i) >= TARGET[i]

func claim(i: int) -> String:
    refresh_day()
    if not ready_to_claim(i):
        return "已領取或尚未完成"
    claimed |= 1 << i
    coins += BONUS[i]
    if not save():
        claimed &= ~(1 << i)
        coins -= BONUS[i]
        return "無法存檔，獎勵尚未領取"
    warning = ""
    return "已領取 %d 金幣" % BONUS[i]
