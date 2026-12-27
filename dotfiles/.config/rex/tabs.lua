-- タブ名の先頭に、そのタブで開いているリポジトリの差分の合計を出す。
-- 設定ファイルはイベントを受け取れないので、設定とは別に動かし続ける。
-- clear=true を付けて動かすと、足した数字を外して終わる。監視が動いていると数字が戻るので、先に止める。

local TERMINAL = "com.superlogical.terminal"
local TOTAL = os.getenv("HOME") .. "/.config/rex/bin/rex-tree"
-- 数えると、リポジトリの .git/config に書かれたコマンドが動く。clone では運ばれないので、ghq の下だけを数える。
local TRUSTED = os.getenv("HOME") .. "/Desktop/ghq"
local SETTLE = 5  -- 動きのあったタブを見直すまでの秒数。
local SWEEP = 12  -- SETTLE 何回ごとに全部のタブを見直すか。ターミナルの外での編集は、ここで拾う。

local repos = {}  -- window_id -> そのタブで開いているリポジトリの場所の集合
local dirty = {}  -- 動きのあったペインの block_id の集合
local ticks = 0

local function name(label)
  return label:match("^%[%+%d+ %-%d+%] (.+)$") or label
end

local function tabs()
  local found = {}
  local listed = rex.call("session.list")
  for _, session in ipairs(listed and listed.sessions or {}) do
    local view = rex.session.view{ session_id = session.session_id }
    for _, win in ipairs(view and view.windows or {}) do
      local blocks = {}
      for _, layer in ipairs(win.layers) do
        for _, block in ipairs(layer.blocks) do blocks[#blocks + 1] = block end
      end
      found[#found + 1] = { session_id = session.session_id, win = win, blocks = blocks }
    end
  end
  return found
end

-- root で動くコマンド (sudo や top) の場所は読めない。そのときは、親をたどって最初に読めた場所を使う。
local function cwd(proc)
  if proc.foreground and proc.foreground.cwd then return proc.foreground.cwd end
  for _, parent in ipairs(proc.ancestors or {}) do
    if parent.cwd then return parent.cwd end
  end
end

local function dirs(tab)
  local found = {}
  for _, block in ipairs(tab.blocks) do
    if block.creator_name == TERMINAL then
      local proc = rex.block.call(TERMINAL, "process", { session_id = tab.session_id, block_id = block.block_id })
      local dir = proc and cwd(proc)
      if dir then found[#found + 1] = dir end
    end
  end
  return found
end

-- paths と同じ順に { add, del, top } を返す。数えられなかったら nil。rex.exec はシェルを通さない。
local function totals(paths)
  if #paths == 0 then return {} end
  local argv = { TOTAL, "--total", TRUSTED }
  for _, path in ipairs(paths) do argv[#argv + 1] = path end
  local done = rex.exec(argv, { timeout = 60, stderr = false })
  local rows = {}
  for add, del, top in (done and done.ok and done.stdout or ""):gmatch("(%d+)\t(%d+)\t([^\n]*)\n") do
    rows[#rows + 1] = { add = tonumber(add), del = tonumber(del), top = top }
  end
  return #rows == #paths and rows or nil
end

local function rename(tab, label)
  if label ~= tab.win.label then
    rex.session.set_window_label{ session_id = tab.session_id, window_id = tab.win.window_id, label = label }
  end
end

local function refresh(targets)
  local paths, first = {}, {}
  for i, tab in ipairs(targets) do
    first[i] = #paths + 1
    for _, dir in ipairs(dirs(tab)) do paths[#paths + 1] = dir end
  end
  first[#targets + 1] = #paths + 1
  local rows = totals(paths)
  if not rows then return end  -- 数えられなかったら、タブ名は今のままにする。
  for i, tab in ipairs(targets) do
    local add, del, seen = 0, 0, {}
    for k = first[i], first[i + 1] - 1 do
      local row = rows[k]
      if row.top ~= "" and not seen[row.top] then
        seen[row.top] = true
        add, del = add + row.add, del + row.del
      end
    end
    repos[tab.win.window_id] = seen
    local plain = name(tab.win.label)
    rename(tab, add + del > 0 and ("[+%d -%d] %s"):format(add, del, plain) or plain)
  end
end

-- 同じリポジトリを開いているタブは同じ数字になるので、動きのあったタブと一緒に見直す。
local function shares(window_id, wanted)
  for top in pairs(repos[window_id] or {}) do
    for other in pairs(wanted) do
      if (repos[other] or {})[top] then return true end
    end
  end
  return false
end

local function tick()
  -- アプリが繋がっていない間は、タブ名を見る人がいないので数えない。繋がったら全部を見直す。
  local apps = rex.call("client.list", { kinds = { "app" } })
  if #(apps and apps.clients or {}) == 0 then
    ticks = 0
    return
  end
  ticks = ticks + 1
  local moved = dirty
  dirty = {}
  local sweep = ticks % SWEEP == 1
  if not sweep and next(moved) == nil then return end
  local all, wanted, targets = tabs(), {}, {}
  for _, tab in ipairs(all) do
    for _, block in ipairs(tab.blocks) do
      if moved[block.block_id] then wanted[tab.win.window_id] = true end
    end
  end
  for _, tab in ipairs(all) do
    local id = tab.win.window_id
    if sweep or wanted[id] or shares(id, wanted) then targets[#targets + 1] = tab end
  end
  refresh(targets)
end

local function touch(ctx)
  if ctx.block_id then dirty[ctx.block_id] = true end
end

-- Claude Code は作業のたびに状態を報告する。コマンドの開始と終了は process_changed で分かる。
rex.on("terminal.program_status_changed", touch)
rex.on("terminal.process_changed", touch)

-- ほかのセッションを読めるのは、イベントを聞き始めたあと。そのため最初の回もタイマーから呼ぶ。
if rex.args.clear then
  rex.after(0, function()
    for _, tab in ipairs(tabs()) do rename(tab, name(tab.win.label)) end
    rex.stop(0)
  end)
else
  rex.after(0, tick)
  rex.every(SETTLE, tick)
end
