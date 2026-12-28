# Alias
alias ecommit='git commit --allow-empty -m "empty commit"'
alias bucc='brew upgrade claude-code@latest'

# Local bin: User scripts
export PATH="$HOME/.local/bin:$PATH"

# Kiro: Shell integration
[[ "$TERM_PROGRAM" == "kiro" ]] && . "$(kiro --locate-shell-integration-path zsh)"

# Antigravity: CLI tools
export PATH="$HOME/.antigravity/antigravity/bin:$PATH"

# Homebrew: Auto-update Brewfile after install/uninstall/tap/untap
brew() {
  command brew "$@"
  if [[ "$1" =~ ^(install|uninstall|tap|untap)$ ]]; then
    # --no-npm: npm globals belong to whichever Node mise has active, and an npm entry makes `brew bundle` install Homebrew's node on a Mac without npm
    command brew bundle dump --global --force --no-vscode --no-npm
  fi
}

# ghq: gf + Enter でリポジトリ（+ Claude Code ワークツリー）を fzf 絞り込み → cd
gf() {
  local root selected_dir
  root=$(ghq root)
  selected_dir=$(
    ghq list -p | while IFS= read -r repo; do
      echo "${repo#"$root"/}"
      # Claude Code ネイティブワークツリー（.claude/worktrees/<name>）も候補に含める
      for wt in "$repo"/.claude/worktrees/*(/N); do
        echo "${wt#"$root"/}"
      done
    done | fzf --prompt="ghq> " --height=50% --reverse
  ) || return
  [ -n "$selected_dir" ] && cd "$root/$selected_dir" || return
}

# git: gb + Enter でローカルブランチを fzf 絞り込み → switch（現在のブランチを先頭、以降アルファベット順）
gb() {
  local current selected_branch
  current=$(git branch --show-current)
  selected_branch=$(
    {
      [ -n "$current" ] && echo "$current"
      git branch --sort=refname --format='%(refname:short)' | grep -vxF -- "$current"
    } | fzf --prompt="branch> " --height=50% --reverse
  ) || return
  [ -n "$selected_branch" ] && git switch "$selected_branch"
}

# git: gbd + Enter でローカルブランチを fzf 複数選択（Tab）→ 削除（未マージは確認して -D）
# shellcheck disable=SC2296,SC2162 # zsh 固有構文（${(f)var} / read -q）のため
gbd() {
  local current selected b err
  current=$(git branch --show-current)
  selected=$(
    git branch --sort=refname --format='%(refname:short) %(upstream:track)' \
      | awk -v cur="$current" '$1 != cur' \
      | fzf -m --prompt="delete> " --height=50% --reverse --header="Tab で複数選択" \
      | awk '{print $1}'
  ) || return
  [ -n "$selected" ] || return
  for b in ${(f)selected}; do
    if err=$(git branch -d "$b" 2>&1); then
      echo "$err"
    elif [[ "$err" == *"not fully merged"* ]]; then
      printf "%s は未マージです。強制削除 (-D) しますか？ [y/N] " "$b"
      if read -q; then echo; git branch -D "$b"; else echo; fi
    else
      echo "$err"
    fi
  done
}

# gcloud の認証が切れていたら自動で再ログイン
gcloud() {
  if [[ "$1" != "auth" ]] && ! command gcloud auth print-access-token >/dev/null 2>&1; then
    echo "gcloud session expired. Re-authenticating..." >&2
    command gcloud auth login --update-adc || return $?
  fi
  command gcloud "$@"
}

# 選択: 入力中のコマンドを、⇧←→ で 1 文字ずつ、⌘⇧←→ でカーソルから行頭・行末まで選ぶ。
# ⌘⇧←→ は、Rex が Shift+Home / Shift+End として送ってくる。⌘C は、Rex が空の貼り付けとして知らせてくる。
# 選んでいる間、消す・打ち替える・コピー以外のキーは、選択をやめてから元のキー割り当てに渡し直す。
bindkey -N selecting
_sel_to() {
  (( REGION_ACTIVE )) || zle set-mark-command
  zle "$1"
  # 行末で行末まで選ぶなど、何も選べなかったときは切り替えない。切り替えると、次の Backspace が何も消さない。
  if (( MARK == CURSOR )); then zle deactivate-region; zle -K main; else zle -K selecting; fi
}
_sel_left() { _sel_to backward-char; }
_sel_right() { _sel_to forward-char; }
# beginning-of-line / end-of-line は、行頭・行末にいると隣の行へ移り、複数行の入力で隣の行まで選んでしまう。
_sel_bol() { _sel_to vi-beginning-of-line; }
_sel_eol() { _sel_to vi-end-of-line; }
_sel_delete() { zle kill-region; zle -K main; }
# -- が無いと、打った文字が - のときにオプションの終わりとして読み捨てられ、入力されない。
_sel_replace() { _sel_delete; zle -U -- "$KEYS"; }
_sel_copy() {
  local from=$(( MARK < CURSOR ? MARK : CURSOR )) to=$(( MARK < CURSOR ? CURSOR : MARK ))
  printf '%s' "${BUFFER:$from:$(( to - from ))}" | pbcopy
}
_sel_leave() {
  zle deactivate-region
  zle -K main
  # Esc だけなら、選択をやめて終わる。後ろにキーが続いていれば矢印などの一部なので、渡し直す。
  if [[ $KEYS != $'\e' ]] || (( KEYS_QUEUED_COUNT + PENDING )); then zle -U "$KEYS"; fi
}
zle -N _sel_left
zle -N _sel_right
zle -N _sel_bol
zle -N _sel_eol
zle -N _sel_delete
zle -N _sel_replace
zle -N _sel_copy
zle -N _sel_leave
bindkey '^[[1;2D' _sel_left '^[[1;2C' _sel_right '^[[1;2H' _sel_bol '^[[1;2F' _sel_eol
bindkey -M selecting -R '^@'-'^?' _sel_leave
bindkey -M selecting -R ' '-'~' _sel_replace
bindkey -M selecting -R '\M-^@'-'\M-^?' _sel_replace
bindkey -M selecting '^[[1;2D' _sel_left '^[[1;2C' _sel_right '^[[1;2H' _sel_bol '^[[1;2F' _sel_eol
bindkey -M selecting '^?' _sel_delete '^H' _sel_delete '^[[3~' _sel_delete
# 貼り付けは打ち替えと同じ扱い。中身が空のときだけ、コピーにする。
bindkey -M selecting '^[[200~' _sel_replace '^[[200~^[[201~' _sel_copy

# Atuin: ↑ / Ctrl+R で履歴の一覧を開き、実行したコマンドを記録する
eval "$(atuin init zsh)"
