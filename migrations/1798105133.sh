echo "Remove search.sh and search-by-keyword.sh, which hyprsimple no longer ships"

# The ffile and fany aliases that ran them are gone from the shell files an
# update copies, so nothing calls these copies any more. fzf, bat and ripgrep
# stay installed, since other aliases and your own use may need them.
rm -f "$HOME/.local/bin/search.sh" "$HOME/.local/bin/search-by-keyword.sh" || exit 1
[[ ! -e $HOME/.local/bin/search.sh && ! -e $HOME/.local/bin/search-by-keyword.sh ]]
