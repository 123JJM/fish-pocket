# git

For `git` beyond the everyday commands: what works, what is missing and what to use instead.

`git` is built in, on libgit2. Its output matches real git, so read it as usual.

**Works:** `init clone fetch pull push status add rm mv commit log show diff rev-list shortlog diff-tree branch checkout switch restore reset merge tag stash clean apply remote ls-remote worktree config rev-parse ls-files ls-tree cat-file write-tree check-ignore hash-object merge-base show-ref symbolic-ref check-ref-format whatchanged`

**Not available:**

| Command | Use instead |
|---|---|
| `rebase` | `git merge`, or `git pull --no-rebase` |
| squashing history | `git reset --soft <base>`, then `git commit` |
| `cherry-pick` | `git diff <commit>~1 <commit> \| git apply --index`, then `git commit` |
| `revert` | Undo the change in the files and commit |
| `blame` | `git log -p -- <file>` |
| `git grep` | `rg` |
| `bisect`, `submodule`, `am`, `format-patch`, `reflog`, `describe`, `notes`, `sparse-checkout`, `filter-branch`, `lfs` | Not available |

**Rules:**

- Always pass `-m` or `-F` to `commit` and `tag -a`: there is no editor. `commit --amend` and `--no-edit` reuse the existing message, and concluding a merge reuses `MERGE_MSG`.
- Nothing interactive: no `add -p`, `rebase -i`, or `checkout -p`.
- Remotes are **HTTPS only**. Rewrite `git@github.com:a/b.git` as `https://github.com/a/b.git`. SSH cannot work here.
- Set an identity before the first commit: `git config --global user.name "…"` and `user.email`.
- For private repositories, credentials come from the URL, from `~/.git-credentials` (`https://user:token@host` lines), or from `GH_TOKEN` / `GITHUB_TOKEN` for github.com. Nothing prompts for them.
- `log --graph` draws a single column, and no branch lines. Submodules are not cloned.
- Large clones take a while and print nothing until they finish.
