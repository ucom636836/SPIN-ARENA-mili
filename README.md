# 小米粒陀螺（SPIN ARENA 網頁版）

由 [SPIN-ARENA](https://github.com/ucom636836/SPIN-ARENA) M9.0 改成的瀏覽器測試版。可用鍵盤或觸控操作：碰一下螢幕就會顯示搖桿與按鈕，按實體鍵盤則收起。

## 在本機執行

    python tools/serve.py

用瀏覽器開啟 http://localhost:8060/ 。按 F3 顯示幀率與模擬速度。第一次開啟時瀏覽器要編譯著色器，可能停頓 20 秒以上，之後會快很多。

## 重新匯出

需要 Godot 4.8 stable，並將官方匯出範本中的 `web_dlink_nothreads_release.zip` 和 `web_dlink_nothreads_debug.zip` 放在 `templates/`。

    godot --headless --path . --import
    godot --headless --path . --export-release Web build/index.html

- 遊戲文字有新增時：`python tools/subset_font.py <NotoSansTC[wght].ttf>`（需要 fonttools）
- 音樂有修改時：`godot --headless --path . --script res://tools/bake_music.gd`
- C++ 模組有修改時（Emscripten 6.0.12、godot-cpp 的 `godot-4.5-stable`），在 `native/` 執行：
  `scons platform=web target=template_release threads=no godot_cpp=<godot-cpp 路徑> ccflags="-ffile-prefix-map=<godot-cpp 路徑>=godot-cpp"`（最後一項避免把本機路徑寫進檔案）

## 與 Windows 版的差異

- 陀螺每一步的運算（受力、碰撞）整段在 C++ 模組裡執行，編譯成 WebAssembly。網址加上 `?native_step=off` 可改回原本的 GDScript 流程做比對。浮點函式庫不同，同一種子的對戰過程可能與 Windows 版略有差異。
- 內附 Noto Sans TC 字型子集（SIL OFL 1.1，見 `art/font/OFL.txt`）。
- 音樂改用預先產生的檔案，並移除「離開遊戲」按鈕。
