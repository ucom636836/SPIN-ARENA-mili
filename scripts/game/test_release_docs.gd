extends SceneTree

# M8.1: the manual, the changelog, the menu, the packager and the Actions
# workflow must all name the same version, and both documents must ship.

func _initialize():
    call_deferred("run")

func read(path: String) -> String:
    var text := FileAccess.get_file_as_string(path)
    assert(text != "", "cannot read " + path)
    return text

func run():
    var version: String = preload("res://scripts/game/version.gd").VERSION
    assert(RegEx.create_from_string("^\\d+\\.\\d+$").search(version) != null)
    for script in ["arena_menu.gd", "studio.gd"]:   # both show it, nothing else hard-codes one
        var text := read("res://scripts/game/" + script)
        assert(text.contains("preload(\"res://scripts/game/version.gd\").VERSION"), script)
        assert(RegEx.create_from_string("\"[^\"]*M?\\d+\\.\\d+ +組裝工坊|競技場 +/ +\\d").search(text) == null, script)
    var manual := read("res://scripts/game/MANUAL.md")
    assert(manual.begins_with("# SPIN ARENA M%s ｜ Windows x64\n" % version))
    var changelog := read("res://scripts/game/CHANGELOG.md")
    var sections := RegEx.create_from_string("(?m)^## M(\\d+\\.\\d+) ").search_all(changelog)
    assert(sections.size() > 20)
    assert(sections[-1].get_string(1) == version)
    var artifact := "SPIN-ARENA-M%s-Win64" % version
    assert(changelog.contains(artifact))
    assert(manual.contains(artifact))
    var packager := read("res://scripts/game/package_windows.py")
    assert(packager.contains("\"%s\"" % artifact))
    assert(packager.contains("with_name(\"MANUAL.md\"), output / \"README.txt\""))
    assert(packager.contains("with_name(\"CHANGELOG.md\"), output / \"CHANGELOG.txt\""))
    var workflow := read("res://../.github/workflows/windows-m50.yml")
    assert(workflow.contains("SPIN ARENA M%s Windows" % version))
    assert(workflow.count(artifact) == 3)   # M8.2: packaged, installer input, uploaded
    var setup := "SPIN-ARENA-M%s-Setup" % version
    assert(workflow.count(setup) == 2)
    assert(manual.contains(setup + ".exe") and changelog.contains(setup))
    # Every chapter listed in the manual's contents has its heading.
    var chapters := RegEx.create_from_string("(?m)^(\\d+)\\. (.+)$").search_all(manual.get_slice("## 1.", 0))
    assert(chapters.size() == 12)
    for c in chapters:
        assert(manual.contains("\n## %s. %s\n" % [c.get_string(1), c.get_string(2)]), c.get_string(2))
    print("RELEASE DOCS PASS M%s" % version)
    quit()
