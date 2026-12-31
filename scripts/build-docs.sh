#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

newfilename() {
    perl -e '$f=shift; $l=shift; $f =~ s{\.md\.[^.]+$}{.$l.md}; print $f' \
        -- "$1" "$2"
}

for LANG in zh_CN zh_TW ja_JP ko_KR es_ES fr_FR de_DE pt_BR en_US; do
    for FILE in docs/*.lingua; do
        FILENAME="$(basename "$FILE")"
        lingua \
            -v "lang=:$LANG" \
            -o "docs/$(newfilename "$FILENAME" "$LANG")" \
            "$FILE"
    done
done

lingua README.md.lingua
