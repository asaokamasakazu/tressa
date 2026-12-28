-- タブ名の先頭に、そのタブで開いているリポジトリの差分の合計を出す。Claude Code の会話に題名があれば、名前の代わりに出す。
-- 設定ファイルはイベントを受け取れないので、設定とは別に動かし続ける。
-- names=ファイル を付けると、元のタブ名をそこに覚えておく。無いと、動かし直したあとに元へ戻せない。
-- clear=true を付けて動かすと、タブ名を元に戻して終わる。監視が動いていると付け直されるので、先に止める。

local TERMINAL = "com.superlogical.terminal"
local TOTAL = os.getenv("HOME") .. "/.config/rex/bin/rex-tree"
local NAMES = rex.args.names
local LIMIT = 128  -- タブ名に付けられる文字数。超えると断られる。
local SETTLE = 5  -- 動きのあったタブを見直すまでの秒数。
local SWEEP = 12  -- SETTLE 何回ごとに全部のタブを見直すか。ターミナルの外での編集は、ここで拾う。
local UNDO = 660  -- 閉じたタブの元の名前を捨てるまでの秒数。取り消しで戻せる時間より長くする。
-- Rex が空白として削る文字。%s に入らないものは、UTF-8 のバイト列で書く。
local SPACES = { "%s", "\194\160", "\225\154\128", "\226\128[\128-\138\168\169\175]", "\226\129\159", "\227\128\128" }

local repos = {}  -- window_id -> そのタブで開いているリポジトリの場所の集合
local dirty = {}  -- 動きのあったペインの block_id の集合
-- window_id -> { name = 元のタブ名, shown = 付けるタブ名, was = 付ける前のタブ名 }。
-- was は付け終わったら外す。元のままのタブは持たない。
local names = {}
local stale = false  -- names に、まだ保存できていない変更があるか
local missing = {}  -- window_id -> 一覧から消えていると気づいた時刻。names にあるタブの分だけ持つ。
local ticks = 0

local function load()
  local file = NAMES and io.open(NAMES)
  if not file then return end
  local saved = rex.json.decode(file:read("*a"))
  file:close()
  if type(saved) == "table" then names = saved end
end

local function save()
  if not stale or not NAMES then return true end
  local tmp = NAMES .. ".tmp"
  local file, err = io.open(tmp, "w")
  local ok = false
  if file then
    local wrote, failed = file:write(rex.json.encode(names))
    local closed, unflushed = file:close()
    ok, err = wrote and closed, failed or unflushed
  end
  -- 書けたときだけ置き換える。途中で止まっても、前の中身が残る。
  if ok then ok, err = os.rename(tmp, NAMES) end
  if ok then
    stale = false
  else
    rex.log("error", "元のタブ名を保存できません: " .. tostring(err))
  end
  return ok
end

-- 付けるタブ名とも、付ける前のタブ名とも違えば、誰かが名前を変えている。それを元のタブ名として扱う。
local function plain(win)
  local known = names[win.window_id]
  if known and (known.shown == win.label or known.was == win.label) then return known.name end
  return win.label:match("^%[%+%d+ %-%d+%] (.+)$") or win.label
end

local function same(a, b)
  if not a or not b then return a == b end
  return a.name == b.name and a.shown == b.shown and a.was == b.was
end

-- Rex は、タブ名の前後の空白を削ってから保存する。同じ形にしておかないと、付けたタブ名と見比べられない。
local function trim(text)
  local before
  repeat
    before = text
    for _, space in ipairs(SPACES) do
      text = text:gsub("^" .. space, ""):gsub(space .. "$", "")
    end
  until text == before
  return text
end

local function clip(text)
  local kept = {}
  for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if #kept == LIMIT then break end
    kept[#kept + 1] = char
  end
  return table.concat(kept)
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

-- Claude Code は、会話の題名をターミナルのタイトルにする。題名が付くまでは、自分の名前を出している。
local function session(at, claude)
  if not claude or claude.name ~= "claude" then return end
  local set = rex.block.call(TERMINAL, "title", at)
  -- 前に動いていたプログラムのタイトルが残っていることがある。
  if not set or not set.owner or set.owner.pid ~= claude.pid or set.title == "Claude Code" then return end
  -- ターミナルは、DEL と C1 の制御文字を題名に残す。制御文字を含むタブ名は断られる。
  local title = trim(set.title:gsub("%c", ""):gsub("\194[\128-\159]", ""))
  return title ~= "" and title or nil
end

local function look(tab)
  local dirs, title = {}, nil
  for _, block in ipairs(tab.blocks) do
    if block.creator_name == TERMINAL then
      local at = { session_id = tab.session_id, block_id = block.block_id }
      local proc = rex.block.call(TERMINAL, "process", at)
      local dir = proc and cwd(proc)
      if dir then dirs[#dirs + 1] = dir end
      title = title or proc and session(at, proc.foreground)
    end
  end
  return dirs, title
end

-- paths と同じ順に { add, del, top } を返す。数えられなかったら nil。rex.exec はシェルを通さない。
local function totals(paths)
  if #paths == 0 then return {} end
  local argv = { TOTAL, "--total" }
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
  local paths = {}
  for _, tab in ipairs(targets) do
    tab.dirs, tab.title = look(tab)
    for _, dir in ipairs(tab.dirs) do paths[#paths + 1] = dir end
  end
  local rows = totals(paths)
  if not rows then return end  -- 数えられなかったら、タブ名は今のままにする。
  local k = 0
  for _, tab in ipairs(targets) do
    local add, del, seen = 0, 0, {}
    for _ = 1, #tab.dirs do
      k = k + 1
      local row = rows[k]
      if row.top ~= "" and not seen[row.top] then
        seen[row.top] = true
        add, del = add + row.add, del + row.del
      end
    end
    local id, now = tab.win.window_id, tab.win.label
    repos[id] = seen
    local name = plain(tab.win)
    local text = tab.title or name
    local label = trim(clip(add + del > 0 and ("[+%d -%d] %s"):format(add, del, text) or text))
    local entry
    if label ~= now or label ~= name then
      entry = { name = name, shown = label, was = label ~= now and now or nil }
    end
    if not same(names[id], entry) then
      names[id] = entry
      stale = true
    end
    tab.label = label
  end
  -- 付ける前に保存する。あとで保存する順だと、その間に止まったとき、付けた題名を元のタブ名と取り違える。
  if not save() then return end
  for _, tab in ipairs(targets) do rename(tab, tab.label) end
end

-- 閉じたタブは、取り消しで同じ window_id のまま戻ることがある。戻せなくなるまで待ってから、元の名前を捨てる。
local function prune(open)
  local now = os.time()
  for id in pairs(names) do
    if open[id] then
      missing[id] = nil
    else
      missing[id] = missing[id] or now
      if now - missing[id] >= UNDO then
        names[id], missing[id] = nil, nil
        stale = true
      end
    end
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
  local all, wanted, targets, open = tabs(), {}, {}, {}
  for _, tab in ipairs(all) do
    open[tab.win.window_id] = true
    for _, block in ipairs(tab.blocks) do
      if moved[block.block_id] then wanted[tab.win.window_id] = true end
    end
  end
  for _, tab in ipairs(all) do
    local id = tab.win.window_id
    if sweep or wanted[id] or shares(id, wanted) then targets[#targets + 1] = tab end
  end
  prune(open)
  refresh(targets)
end

local function touch(ctx)
  if ctx.block_id then dirty[ctx.block_id] = true end
end

-- Claude Code は作業のたびに状態を報告する。コマンドの開始と終了は process_changed で分かる。
rex.on("terminal.program_status_changed", touch)
rex.on("terminal.process_changed", touch)
rex.on("terminal.title_changed", touch)

-- ほかのセッションを読めるのは、イベントを聞き始めたあと。そのため最初の回もタイマーから呼ぶ。
load()
if rex.args.clear then
  rex.after(0, function()
    for _, tab in ipairs(tabs()) do rename(tab, plain(tab.win)) end
    if NAMES then os.remove(NAMES) end
    rex.stop(0)
  end)
else
  rex.after(0, tick)
  rex.every(SETTLE, tick)
end
