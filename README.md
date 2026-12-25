# 小米粒陀螺（SPIN ARENA 網頁版）

由 [SPIN-ARENA](https://github.com/ucom636836/SPIN-ARENA) M9.0 改成的瀏覽器測試版。目前只能用鍵盤操作，尚無觸控。

## 在本機執行

    python tools/serve.py

用瀏覽器開啟 http://localhost:8060/ 。按 F3 顯示幀率與模擬速度。第一次開啟時瀏覽器要編譯著色器，可能停頓 20 秒以上，之後會快很多。

## 重新匯出

需要 Godot 4.8 stable，並將官方匯出範本中的 `web_nothreads_release.zip` 和 `web_nothreads_debug.zip` 放在 `templates/`。

    godot --headless --path . --import
    godot --headless --path . --export-release Web build/index.html

- 遊戲文字有新增時：`python tools/subset_font.py <NotoSansTC[wght].ttf>`（需要 fonttools）
- 音樂有修改時：`godot --headless --path . --script res://tools/bake_music.gd`

## 與 Windows 版的差異

- 碰撞計算使用 GDScript 版，C++ 模組尚未編譯成 WebAssembly。
- 內附 Noto Sans TC 字型子集（SIL OFL 1.1，見 `art/font/OFL.txt`）。
- 音樂改用預先產生的檔案，並移除「離開遊戲」按鈕。
