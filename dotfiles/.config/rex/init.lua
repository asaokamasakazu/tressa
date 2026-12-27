-- Rex の設定。
-- Ghostty の config.ghostty は空だったため、そこから移行したキーバインドはない。

-- Warp の keybindings.yaml から移行。
-- どちらも Rex のデフォルト (左右のペインへのフォーカス移動) を置き換える。
rex.bind("alt+cmd+left", "client.tab.previous")
rex.bind("alt+cmd+right", "client.tab.next")

require("tree")
rex.bind("cmd+e", "tree")

-- タブ名に差分の合計を出す監視は、設定の中では動かし続けられないので、別のプロセスで起こす。
rex.exec.start({ os.getenv("HOME") .. "/.config/rex/bin/rex-tabs" }, { detach = true, stdout = false, stderr = false })
