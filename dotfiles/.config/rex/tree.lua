-- ファイルツリーのアクション。
-- 引数なしはツリーを出す・隠す。open と send は、ツリーの中でのキー操作から呼ばれる。

local TERMINAL = "com.superlogical.terminal"
local LABEL = "tree"
local COMMAND = os.getenv("HOME") .. "/.config/rex/bin/rex-tree"

local function ok(result, err)
  if err ~= nil then error(err, 0) end
  return result
end

local function locate(block_id)
  for _, win in ipairs(ok(rex.session.view{}).windows) do
    for _, layer in ipairs(win.layers) do
      for _, block in ipairs(layer.blocks) do
        if block.block_id == block_id then return win, layer end
      end
    end
  end
  error("ペインが見つかりません", 0)
end

local function tree_of(win)
  for _, layer in ipairs(win.layers) do
    if layer.kind == "floating" then
      for _, block in ipairs(layer.blocks) do
        if block.label == LABEL then return layer, block.block_id end
      end
    end
  end
end

local function foreground(block_id)
  local proc = rex.block.call(TERMINAL, "process", { block_id = block_id })
  return proc and proc.foreground or {}
end

-- 確認待ちの Claude Code は、届いた文字をキー操作として受け取る。パスの中の数字で、選択肢が選ばれてしまう。
local function blocked(block_id)
  local status = ok(rex.block.call(TERMINAL, "program_status", { block_id = block_id }))
  for _, record in ipairs(status.records) do
    if record.state == "blocked" then return true end
  end
  return false
end

local function shell(label, command, cwd)
  return rex.layout.block{ flavor = TERMINAL .. ".shell", label = label, options = { command = command, cwd = cwd } }
end

local function toggle(ctx)
  local win = locate(ctx.block_id)
  local layer, tree = tree_of(win)
  if layer ~= nil and ctx.block_id == tree and layer.state ~= "minimized" then
    ok(rex.session.set_layer_state{ layer_id = layer.layer_id, state = "minimized" })
    return
  end
  local dir = foreground(ctx.block_id).cwd
  if layer ~= nil then
    if dir == nil or dir == foreground(tree).cwd then
      ok(rex.session.set_layer_state{ layer_id = layer.layer_id, state = "normal", focus = true })
      -- 隠れている間に変わったファイルを反映する。ctrl-r はツリーの再読み込みキー。
      rex.block.call(TERMINAL, "write", { block_id = tree, data = "\18" })
      return
    end
    -- 別のディレクトリのペインから呼ばれたので、そのディレクトリで作り直す。
    ok(rex.session.close_layer{ layer_id = layer.layer_id })
  end
  if dir == nil then error("このペインのディレクトリが分かりません", 0) end
  ok(rex.session.new_layer{
    window_id = win.window_id,
    bounds = { 0.09, 0.05, 0.82, 0.88 },
    focus = true,
    layout = shell(LABEL, { "env", "REX_TREE_FLOAT=1", COMMAND }, dir),
  })
end

local function open(ctx, args)
  local _, layer = locate(ctx.block_id)
  local floating = layer.kind == "floating"
  local opened, err = pcall(function()
    local anchor = ctx.block_id
    if floating then
      -- 隠すと、ツリーを出す前にいたペインへフォーカスが戻る。そこが開く先になる。
      ok(rex.session.set_layer_state{ layer_id = layer.layer_id, state = "minimized" })
      anchor = locate(ctx.block_id).focused_block_id
      if anchor == ctx.block_id then error("開く先のペインがありません", 0) end
    end
    ok(rex.session.new_split{
      anchor_id = anchor,
      direction = "horizontal",
      side = "after",
      ratio = 0.5,
      focus = true,
      -- ./ を付けないと、micro は「+12」のような名前を、開く位置の指定として読む。
      layout = shell(args.open:match("[^/]+$"), { "micro", "./" .. args.open }, args.dir),
    })
  end)
  if not opened then
    -- ツリーを隠したままだと、失敗した理由を読めない。
    if floating then rex.session.set_layer_state{ layer_id = layer.layer_id, state = "normal", focus = true } end
    error(err, 0)
  end
end

local function send(ctx, args)
  for _, layer in ipairs(locate(ctx.block_id).layers) do
    for _, block in ipairs(layer.blocks) do
      local fg = block.creator_name == TERMINAL and foreground(block.block_id) or {}
      if fg.name == "claude" then
        if blocked(block.block_id) then error("Claude Code が確認待ちです", 0) end
        local path = fg.cwd == args.dir and args.send or args.dir .. "/" .. args.send
        -- 改行や esc を含む名前は、Claude Code の入力欄でキー操作として働いてしまう。
        if path:find("%c") then error("制御文字を含むパスは渡せません", 0) end
        ok(rex.block.call(TERMINAL, "write", { block_id = block.block_id, data = "@" .. path .. " " }))
        return
      end
    end
  end
  error("このタブに Claude Code のペインがありません", 0)
end

rex.action{
  name = "tree",
  title = "ファイルツリーを出す・隠す",
  keywords = "tree file ツリー",
  args = { open = "string?", send = "string?", dir = "string?" },
  run = function(ctx, args)
    if args.open ~= nil then return open(ctx, args) end
    if args.send ~= nil then return send(ctx, args) end
    return toggle(ctx)
  end,
}
