-- Rex の設定。
-- Ghostty の config.ghostty は空だったため、そこから移行したキーバインドはない。

-- Warp の keybindings.yaml から移行。
-- どちらも Rex のデフォルト (左右のペインへのフォーカス移動) を置き換える。
rex.bind("alt+cmd+left", "client.tab.previous")
rex.bind("alt+cmd+right", "client.tab.next")

-- 入力中のコマンドを、カーソルから行頭・行末まで選ぶ。選択は zsh が受け持つので、zsh に分かるキーに変えて送る。
-- Rex のデフォルト (左右への分割) を置き換える。
rex.bind("shift+cmd+left", "pane.send_key", { key = "shift+home" })
rex.bind("shift+cmd+right", "pane.send_key", { key = "shift+end" })

-- zsh の選択は Rex から見えないので、⌘C はいつものコピーに加えて、入力待ちの zsh にも知らせる。
-- 知らせには空の貼り付けを使う。何も選んでいない zsh や、選択の設定を読む前から開いている zsh では、何も起きない。
local TERMINAL = "com.superlogical.terminal"
local function editing_in_zsh(block_id)
  local proc = rex.block.call(TERMINAL, "process", { block_id = block_id })
  if not proc or not proc.foreground or proc.foreground.name ~= "zsh" then return false end
  -- 貼り付けを受け付けるのは、コマンドを入力している間だけ。read などで待っている間は、文字として入ってしまう。
  local state = rex.block.call(TERMINAL, "modes", { block_id = block_id })
  for _, mode in ipairs(state and state.modes or {}) do
    if mode.name == "bracketed_paste" then return mode.set end
  end
  return false
end
rex.action{
  name = "copy",
  title = "コピー (入力中のコマンドの選択も)",
  run = function(ctx)
    rex.client.queue("pane.copy")
    -- 知らせに失敗しても、いつものコピーは止めない。
    local ok, editing = pcall(editing_in_zsh, ctx.block_id)
    if ok and editing then
      pcall(rex.block.call, TERMINAL, "write", { block_id = ctx.block_id, data = "\27[200~\27[201~" })
    end
  end,
}
rex.bind("cmd+c", "copy")

require("tree")
rex.bind("cmd+e", "tree")

-- タブ名に差分の合計を出す監視は、設定の中では動かし続けられないので、別のプロセスで起こす。
rex.exec.start({ os.getenv("HOME") .. "/.config/rex/bin/rex-tabs" }, { detach = true, stdout = false, stderr = false })
