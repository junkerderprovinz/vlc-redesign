#!/bin/bash
# Fails if a UI string this fork added since BASE has no translation in one of
# LANGS. The strings VideoLAN added are left to VideoLAN's translators.
#
#   check-translations.sh [OUTDIR]
#
# With OUTDIR, OUTDIR/LANG.po receives each language's missing entries, ready
# to be translated and appended to po/LANG.po. Needs BASE in the history and
# the gettext tools.
set -euo pipefail

BASE=429df92c508f98038ac992772fea1fec1322c9f9
LANGS="de fr es it pt_BR ru pl nl ja zh_CN"

root=$(git rev-parse --show-toplevel)
out=${1:-}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# pot SOURCE OUTPUT extracts the template the way po/Makefile does.
pot() {
	local opts
	opts=$(sed -n 's/^XGETTEXT_OPTIONS = //p' "$1/po/Makevars" | sed 's/--directory=[^ ]*//')
	# shellcheck disable=SC2086
	(cd "$1/po" && xgettext --default-domain=vlc --directory="$1" --add-comments=TRANSLATORS: \
		$opts --files-from=POTFILES.in -o "$2" 2> /dev/null)
}

mkdir "$work/base"
git -C "$root" archive "$BASE" | tar -x -C "$work/base"
pot "$work/base" "$work/base.pot"
pot "$root" "$work/head.pot"
msgcomm --more-than=1 "$work/head.pot" "$work/base.pot" -o "$work/common.pot"
msgcomm --unique "$work/head.pot" "$work/common.pot" -o "$work/new.pot"
echo "strings added since ${BASE:0:7}: $(grep -c '^msgid ' "$work/new.pot")"

status=0
for lang in $LANGS; do
	msgfmt --check -o /dev/null "$root/po/$lang.po"
	# A fuzzy match is only a guess, so it counts as missing.
	msgmerge --quiet --no-fuzzy-matching "$root/po/$lang.po" "$work/new.pot" -o - \
		| msgattrib --no-obsolete --clear-fuzzy --empty \
		| msgattrib --untranslated -o "$work/$lang.po"
	missing=0
	if [ -s "$work/$lang.po" ]; then
		missing=$(msgfmt --statistics -o /dev/null "$work/$lang.po" 2>&1 | grep -o '[0-9]* untranslated' | cut -d' ' -f1)
	fi
	echo "$lang: ${missing:-0} missing"
	if [ "${missing:-0}" != 0 ]; then
		status=1
		[ -z "$out" ] || { mkdir -p "$out"; cp "$work/$lang.po" "$out/$lang.po"; }
	fi
done
exit "$status"
