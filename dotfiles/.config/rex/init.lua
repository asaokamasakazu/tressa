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

local TERMINAL = "com.superlogical.terminal"
local function foreground_name(block_id)
  local proc = rex.block.call(TERMINAL, "process", { block_id = block_id })
  return proc and proc.foreground and proc.foreground.name
end
local function write(block_id, data)
  local _, err = rex.block.call(TERMINAL, "write", { block_id = block_id, data = data })
  if err ~= nil then error(err, 0) end
end
local function ctrl(letter)
  return string.char(letter:byte() - 96)
end

-- zsh と micro の選択は Rex から見えないので、⌘C はいつものコピーに加えて、前面のプログラムにも知らせる。
-- zsh への知らせには空の貼り付けを使う。何も選んでいない zsh や、選択の設定を読む前から開いている zsh では、何も起きない。
local function accepts_paste(block_id)
  -- 貼り付けを受け付けるのは、コマンドを入力している間だけ。read などで待っている間は、文字として入ってしまう。
  local state = rex.block.call(TERMINAL, "modes", { block_id = block_id })
  for _, mode in ipairs(state and state.modes or {}) do
    if mode.name == "bracketed_paste" then return mode.set end
  end
  return false
end
rex.action{
  name = "copy",
  title = "コピー (入力中のコマンドや micro の選択も)",
  run = function(ctx)
    rex.client.queue("pane.copy")
    -- 知らせに失敗しても、いつものコピーは止めない。
    pcall(function()
      local name = foreground_name(ctx.block_id)
      if name == "micro" then
        write(ctx.block_id, ctrl("c"))
      elseif name == "zsh" and accepts_paste(ctx.block_id) then
        write(ctx.block_id, "\27[200~\27[201~")
      end
    end)
  end,
}
rex.bind("cmd+c", "copy")

-- micro は ctrl で操作するので、⌘ のキーを ctrl にして送る。
-- micro が前面のときに限るのは、ほかのプログラムでは ctrl+s が出力を止め、ctrl+z がプログラムを止めるため。
local function micro_key(name, title, key, otherwise)
  rex.action{
    name = name,
    title = title,
    run = function(ctx)
      if foreground_name(ctx.block_id) == "micro" then
        write(ctx.block_id, key)
      elseif otherwise then
        rex.client.queue(otherwise)
      end
    end,
  }
  return name
end
rex.bind("cmd+s", micro_key("save", "保存 (micro)", ctrl("s")))
rex.bind("cmd+z", micro_key("undo", "取り消し (micro)", ctrl("z")))
rex.bind("shift+cmd+z", micro_key("redo", "やり直し (micro)", ctrl("y")))
rex.bind("cmd+x", micro_key("cut", "切り取り (micro)", ctrl("x")))
-- キーを割り当てると、アプリが元から持つ全選択は呼ばれなくなるので、micro 以外では明示して呼ぶ。
rex.bind("cmd+a", micro_key("select_all", "すべてを選択 (micro ではファイル全体)", ctrl("a"), "pane.select_all"))

require("tree")
rex.bind("cmd+e", "tree")

-- タブ名に差分の合計を出す監視は、設定の中では動かし続けられないので、別のプロセスで起こす。
rex.exec.start({ os.getenv("HOME") .. "/.config/rex/bin/rex-tabs" }, { detach = true, stdout = false, stderr = false })
