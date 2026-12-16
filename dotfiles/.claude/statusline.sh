#!/usr/bin/env python3
"""Braille dots status line for Claude Code"""
import json, sys

data = json.load(sys.stdin)

BRAILLE = ' ⣀⣄⣤⣦⣶⣷⣿'
R = '\033[0m'
DIM = '\033[2m'

def gradient(pct):
    if pct < 50:
        r = int(pct * 5.1)
        return f'\033[38;2;{r};200;80m'
    else:
        g = int(200 - (pct - 50) * 4)
        return f'\033[38;2;255;{max(g, 0)};60m'

def braille_bar(pct, width=5):
    pct = min(max(pct, 0), 100)
    level = pct / 100
    bar = ''
    for i in range(width):
        seg_start = i / width
        seg_end = (i + 1) / width
        if level >= seg_end:
            bar += BRAILLE[7]
        elif level <= seg_start:
            bar += BRAILLE[0]
        else:
            frac = (level - seg_start) / (seg_end - seg_start)
            bar += BRAILLE[min(int(frac * 7), 7)]
    return bar

def fmt(label, pct):
    p = round(pct)
    return f'{DIM}{label}{R} {gradient(pct)}{braille_bar(pct)}{R} {p}%'

model = data.get('model', {}).get('display_name', 'Claude')
parts = [model]

effort = data.get('effort', {}).get('level')
if effort:
    parts.append(f'{DIM}effort{R} {effort}')

style = data.get('output_style', {}).get('name')
if style:
    parts.append(f'{DIM}style{R} {style}')

ctx = data.get('context_window', {}).get('used_percentage')
if ctx is not None:
    parts.append(fmt('ctx', ctx))

week = data.get('rate_limits', {}).get('seven_day', {}).get('used_percentage')
if week is not None:
    parts.append(fmt('7d', week))

worktree = data.get('worktree', {})
wt_name = worktree.get('name')
if wt_name:
    wt_branch = worktree.get('branch')
    suffix = f' {DIM}({wt_branch}){R}' if wt_branch else ''
    parts.append(f'{DIM}wt{R} {wt_name}{suffix}')

print(f' {DIM}│{R} '.join(parts), end='')
